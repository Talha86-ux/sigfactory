# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require "json"
require_relative "premises"

class PremisesTest < Minitest::Test
  SOURCE = <<~'RUBY'
    module Contract
      FILE = "lib/x/y.rb"
      MARKERS = { "gem" => {
        "lib/x/a.rb" => ["def a", ["def b(x)", "def b(x, y)"]],
        FILE => ["#{"a" * 64}", "#{"b" * 64}"]
      } }.freeze
      LIST_MARKERS = ["one", "two"].freeze
      DERIVED_PREMISES = ["the keywords of process"].freeze
      def self.inline
        markers = ["three"]
        { "app/probe.rb" => "class Probe; end" }
      end
      PINNED = "#{"c" * 64}"
    end
  RUBY

  def test_each_kind_is_counted_where_the_contract_declares_it
    source = SOURCE.gsub('#{"a" * 64}', "a" * 64).gsub('#{"b" * 64}', "b" * 64).gsub('#{"c" * 64}', "c" * 64)
    premises = Premises.of("x/contract.rb", source)
    kinds = premises.map { [_1.kind, _1.values.size] }
    assert_equal [["marker", 1], ["marker", 2], ["digest", 2], ["marker", 1], ["marker", 1], ["derived", 1], ["marker", 1], ["digest", 1]], kinds
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "contract.rb"), source)
      ratchet = File.join(dir, "ratchet.json")
      File.write(ratchet, JSON.generate(marker: 5))
      assert Premises.check(dir, ratchet).first
      File.write(ratchet, JSON.generate(marker: 4))
      refute Premises.check(dir, ratchet).first
      File.write(ratchet, JSON.generate(marker: 6))
      refute Premises.check(dir, ratchet).first
    end
  end
end
