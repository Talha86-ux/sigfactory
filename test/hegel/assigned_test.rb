# frozen_string_literal: true

require "test_helper"
require "hegel"
require "sigfactory/assigned"

# Methods of a made-up crate class drawn from a few statements that write,
# read, branch, loop, raise, and call a private helper: taking a write
# away never settles a variable that was not settled, and a read added at
# the start of a public method always unsettles it.
class AssignedPropertyTest < Minitest::Test
  include Hegel::Syntax::Methods

  SETTINGS = { test_cases: 200, seed: 17 }.freeze

  WRITE = "@lid = 1"

  STATEMENTS = [
    WRITE, "@lid.close", "seal", "if open?\n#{WRITE}\nend", "if open?\n#{WRITE}\nelse\nraise \"shut\"\nend",
    "[1].each { #{WRITE} }", "open? && (#{WRITE})", "raise \"shut\" unless open?"
  ].freeze

  def text(publics, helper)
    defs = publics.each_with_index.map { |body, index| "def pack#{index}\n#{body.join("\n")}\nend\n" }
    "class Crate\n#{defs.join}\nprivate\n\ndef seal\n#{helper.join("\n")}\nend\nend\n"
  end

  def settled?(publics, helper)
    found = Sigfactory::Assigned.variables({ "app/models/crate.rb" => text(publics, helper) }, []).find { _1.name == "@lid" }
    !found.nil? && found.settled?
  end

  def body(tc) = tc.draw(arrays(sampled_from(STATEMENTS), max_size: 4))

  def test_taking_a_write_away_never_settles_a_variable
    Hegel.test(**SETTINGS) do |tc|
      publics = Array.new(tc.draw(integers(min_value: 1, max_value: 3))) { body(tc) }
      helper = body(tc)
      places = publics.each_with_index.flat_map { |statements, at| statements.each_index.select { statements[_1] == WRITE }.map { [at, _1] } }
      places += helper.each_index.select { helper[_1] == WRITE }.map { [:helper, _1] }
      next if places.empty?

      at, index = tc.draw(sampled_from(places))
      fewer = at == :helper ? [publics, helper.reject.with_index { _2 == index }] : [publics.each_with_index.map { |statements, number| number == at ? statements.reject.with_index { _2 == index } : statements }, helper]
      assert settled?(publics, helper), fewer.inspect if settled?(*fewer)
    end
  end

  def test_a_read_at_the_start_of_a_public_method_unsettles_the_variable
    Hegel.test(**SETTINGS) do |tc|
      publics = Array.new(tc.draw(integers(min_value: 1, max_value: 3))) { body(tc) }
      at = tc.draw(integers(min_value: 0, max_value: publics.size - 1))
      publics[at] = [tc.draw(sampled_from(["@lid.close", "@lid ||= 1"])), *publics[at], WRITE]
      refute settled?(publics, body(tc)), publics.inspect
    end
  end
end
