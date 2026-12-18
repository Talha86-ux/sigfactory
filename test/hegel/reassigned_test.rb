# frozen_string_literal: true

# Reassigned names a def exactly when a local it reads is written more than
# once and one of those writes sits where the checker does not follow it.

require "test_helper"
require "hegel"
require "sigfactory/reassigned"

class ReassignedPropertyTest < Minitest::Test
  include Hegel::Syntax::Methods

  # Each statement writes or reads one of two locals, plainly or inside a
  # construct the checker does not follow.
  WRAPS = {
    "plain" => ->(code) { code },
    "if" => ->(code) { "if flag; #{code}; end" },
    "block" => ->(code) { "items.each { |item| #{code} }" },
    "while" => ->(code) { "while flag; #{code}; end" },
    "rescue" => ->(code) { "begin; risky; rescue; #{code}; end" }
  }.freeze

  def test_a_def_is_named_exactly_when_a_read_local_is_rewritten_where_the_checker_does_not_follow
    Hegel.test(test_cases: 100, seed: 41) do |tc|
      writes = Hash.new { |hash, key| hash[key] = [] }
      reads = Set.new
      lines = %w[a b].map { "#{_1} = nil" }
      %w[a b].each { writes[_1] << false }
      tc.draw(arrays(tuples(sampled_from(%w[a b]), sampled_from(%w[write read]), sampled_from(WRAPS.keys)), max_size: 6)).each do |name, action, wrap|
        if action == "write"
          writes[name] << !%w[plain if].include?(wrap)
          lines << WRAPS.fetch(wrap).call("#{name} = 1")
        else
          reads << name
          lines << WRAPS.fetch(wrap).call("puts #{name}")
        end
      end
      expected = writes.any? { |name, kinds| kinds.size > 1 && kinds.any? && reads.include?(name) }
      text = ["def probe(items, flag)", *lines, "end"].join("\n")
      assert_equal expected ? [1] : [], Sigfactory::Reassigned.defs(text), text
    end
  end
end
