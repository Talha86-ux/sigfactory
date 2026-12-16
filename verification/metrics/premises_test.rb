# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require "json"
require_relative "premises"

class PremisesTest < Minitest::Test
  def test_each_alternative_counts_its_own_caller_and_callees
    source = <<~TEXT
      stands_on "shop", "lib/cart.rb" => [
        [["Cart#total: price"], ["Cart#total: sum", "Cart#sum: items.sum"]]
      ]
    TEXT
    rows = Premises.of("cart.rb", source)
    assert_equal [0, 1, 1], rows.map(&:branch)
    assert_equal [["Cart#total: price"], ["Cart#total: sum", "Cart#sum: items.sum"]], rows.first.alternatives
    assert_equal [["Cart#total: price"], ["Cart#total: sum"], ["Cart#sum: items.sum"]], rows.map(&:values)
  end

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
      assert Premises.check(dir, ratchet, {}).first
      File.write(ratchet, JSON.generate(marker: 4))
      refute Premises.check(dir, ratchet, {}).first
      File.write(ratchet, JSON.generate(marker: 6))
      refute Premises.check(dir, ratchet, {}).first
    end
  end

  def test_a_marker_that_a_reviewed_method_holds_is_counted_as_a_method
    source = <<~RUBY
      module Contract
        MARKERS = { "gem" => {
          "lib/x/a.rb" => ["X::A#a: halves = size / 2", "attr_reader :size", ["one line", "X::A#b: or another"]],
          "lib/x/b.rb" => ["X::A#a: halves = size / 2"]
        } }.freeze
        LIST_MARKERS = ["X::A#a: halves = size / 2"].freeze
      end
    RUBY
    reviewed = { "markers" => ["X::A#a: halves = size / 2"], "reviewed" => { "a" * 64 => "gem-1.0.0" } }
    lock = {
      "gem lib/x/a.rb X::A#a@0" => reviewed.merge("claim" => "a halves the size."),
      "gem lib/x/a.rb X::A#b@0" => reviewed.merge("markers" => ["X::A#b: or another"]),
      # A method with only a refused body holds nothing.
      "gem lib/x/a.rb X::A#c@0" => { "markers" => ["attr_reader :size"], "reviewed" => {}, "refused" => { "b" * 64 => "It is the wrong method." } }
    }
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "contract.rb"), source)
      # The marker under lib/x/b.rb is held by no method of that file; the
      # one in the list with no path is held by the method of any file.
      assert_equal({ "derived" => 0, "digest" => 0, "method" => 3, "marker" => 2 }, Premises.counts(dir, lock))
      assert_equal({ "listed" => 3, "unclaimed" => 2 }, Premises.methods(lock))
      ratchet = File.join(dir, "ratchet.json")
      File.write(ratchet, JSON.generate(marker: 2, unclaimed: 2))
      assert_equal [true, "2 marker, 2 unclaimed, as the ratchet holds"], Premises.check(dir, ratchet, lock)
      File.write(ratchet, JSON.generate(marker: 2, unclaimed: 1))
      ok, message = Premises.check(dir, ratchet, lock)
      refute ok
      assert_match(/unclaimed rose from 1 to 2: give each new method a claim/, message)
      File.write(ratchet, JSON.generate(marker: 1, unclaimed: 2))
      assert_match(/marker rose from 1 to 2: write the marker as/, Premises.check(dir, ratchet, lock).last)
      File.write(ratchet, JSON.generate(marker: 2, unclaimed: 3))
      assert_match(/unclaimed fell from 3 to 2: lower ratchet.json to 2/, Premises.check(dir, ratchet, lock).last)
    end
  end

  def test_a_contract_names_the_conformances_that_observe_it
    folded = <<~RUBY
      module Folded
        OBSERVED_BY = %w[fold_conformance crease_conformance].freeze
        MARKERS = { "paper" => { "lib/paper/sheet.rb" => ["Paper::Sheet#fold: halves = size / 2", ["one line", "or another"]] } }.freeze
        PINNED = "#{'c' * 64}"
      end
    RUBY
    torn = <<~RUBY
      module Torn
        LIST_MARKERS = ["Paper::Sheet#tear: rip", "or another"].freeze
      end
    RUBY
    premises = Premises.of("paper/folded.rb", folded) + Premises.of("paper/torn.rb", torn)
    assert_equal [%w[fold_conformance crease_conformance]] * 3 + [nil, nil], premises.map(&:observers)
    fold = ["Paper::Sheet#fold: halves = size / 2"]
    assert_equal({ "paper/folded.rb" => %w[fold_conformance crease_conformance] }, Premises.observers(premises, "lib/paper/sheet.rb", fold))
    # The same text under another file's key is another premise.
    assert_nil Premises.observers(premises, "lib/paper/pad.rb", fold)
    # One contract that holds the text names no conformance, so a reader is needed.
    assert_nil Premises.observers(premises, "lib/paper/sheet.rb", ["or another"])
    assert_nil Premises.observers(premises, "lib/paper/sheet.rb", ["Paper::Sheet#tear: rip"])
    assert_nil Premises.observers(premises, "lib/paper/sheet.rb", ["no contract holds this"])

    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "folded.rb"), folded)
      File.write(File.join(dir, "torn.rb"), torn)
      assert_equal ["torn.rb"], Premises.unobserved(dir)
      ratchet = File.join(dir, "ratchet.json")
      File.write(ratchet, JSON.generate(unobserved: 1))
      assert Premises.check(dir, ratchet, {}).first
      File.write(ratchet, JSON.generate(unobserved: 0))
      assert_match(/unobserved rose from 0 to 1: give each new contract an OBSERVED_BY/, Premises.check(dir, ratchet, {}).last)
    end
  end

  # A contract class says a derived premise in its head.
  def test_a_contract_class_names_a_derived_premise_with_a_word
    source = <<~RUBY
      module Contracts
        class StampKinds < Contract
          stands_on "parcel_post", "lib/parcel_post/stamp.rb" => ["ParcelPost::Stamp#kind: KINDS.fetch(code)"]
          derives "the kinds of a stamp, read from the locked ParcelPost::Stamp", "the default kind"
        end
      end
    RUBY
    assert_equal [["marker", ["ParcelPost::Stamp#kind: KINDS.fetch(code)"]], ["derived", ["the kinds of a stamp, read from the locked ParcelPost::Stamp"]],
      ["derived", ["the default kind"]]], Premises.of("contracts/stamp_kinds.rb", source).map { [_1.kind, _1.values] }
  end

  def test_a_contract_class_says_which_lines_it_looks_up_as_parts
    source = <<~RUBY
      module Contracts
        class StampInk < Contract
          stands_on "parcel_post", { "lib/parcel_post/stamp.rb" => ["press(ink,"] }, partial: true
          stands_on "parcel_post", "lib/parcel_post/seal.rb" => ["def wax"]
        end
      end
    RUBY
    assert_equal [["press(ink,", true], ["def wax", nil]], Premises.of("contracts/stamp_ink.rb", source).map { [_1.values.first, _1.partial] }
  end

def test_a_conformance_on_the_target_still_observes_the_contract
  source = <<~RUBY
    module Contracts
      class StampKinds < Contract
        stands_on "parcel_post", "lib/parcel_post/stamp.rb" => ["ParcelPost::Stamp#kind: KINDS.fetch(code)"]
        observed_by "stamp_kinds_conformance", on: :target
      end
    end
  RUBY
  assert_equal [%w[stamp_kinds_conformance]], Premises.of("contracts/stamp_kinds.rb", source).map(&:observers)
end

  def test_a_contract_names_what_its_methods_read_at_run_time
    contract = <<~RUBY
      module Contract
        MARKERS = { "gem" => { "lib/x/a.rb" => ["X::A#a: TABLE.fetch(key)"] } }.freeze
        RUN_TIME_VALUES = {
          "X::A::TABLE" => "argument",
          "X.strict" => "guarded: true, the default; the contract stops when the app's facts say false",
          "X.locale" => "assumed: :en, which no check reads from the app",
          "X.logger" => "free: the logger changes no value that the method returns"
        }.freeze
      end
    RUBY
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "contract.rb"), contract)
      File.write(File.join(dir, "bare.rb"), 'module Bare; MARKERS = { "gem" => { "lib/x/b.rb" => ["def b"] } }.freeze; end')
      File.write(File.join(dir, "none.rb"), 'module None; MARKERS = { "gem" => { "lib/x/c.rb" => ["def c"] } }.freeze; RUN_TIME_VALUES = {}.freeze; end')
      File.write(File.join(dir, "plain.rb"), "module Plain; end")
      assert_equal({ "held" => { "argument" => 1, "guarded" => 1, "assumed" => 1, "free" => 1 }, "undeclared" => ["bare.rb"], "malformed" => [] },
                   Premises.run_time(dir))
      ratchet = File.join(dir, "ratchet.json")
      File.write(ratchet, JSON.generate(undeclared: 1))
      assert Premises.check(dir, ratchet, {}).first
      File.write(ratchet, JSON.generate(undeclared: 0))
      assert_match(/undeclared rose from 0 to 1: give each new contract a RUN_TIME_VALUES/, Premises.check(dir, ratchet, {}).last)

      File.write(File.join(dir, "bare.rb"), 'module Bare; MARKERS = { "gem" => { "lib/x/b.rb" => ["def b"] } }.freeze; RUN_TIME_VALUES = { "X.mode" => "fine" }.freeze; end')
      ok, message = Premises.check(dir, ratchet, {})
      refute ok
      assert_match(/RUN_TIME_VALUES entries that are not .*: bare.rb: X.mode/, message)
    end
  end

# The Prism contract parses a few Ruby texts to watch its readers work.
# They are no lines of a library, and four digests are its only premises.
def test_parsed_examples_are_not_markers
  file = File.expand_path("../dependencies/dependency_prism_nodes.rb", __dir__)
  assert_equal [["digest", 1]] * 4, Premises.of(file, File.read(file)).map { [_1.kind, _1.values.size] }
end

  def test_the_committed_ratchet_holds
    ok, message = Premises.check
    assert ok, message
  end
end
