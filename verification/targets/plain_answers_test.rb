# frozen_string_literal: true

# Each verdict on an invented gem, so a decision that is wrong, or wider
# than the hand's, can never print as the same type.
require "minitest/autorun"
require "tmpdir"
require "json"
require "fileutils"
require "stringio"
require_relative "plain_answers"

class PlainAnswersTest < Minitest::Test
  HAND = <<~RBS
    module Crate
      class Parcel
        @weight: Integer?
        @label: String
        @kind: :box | :bag
        attr_reader tag: Symbol
        def initialize: (Integer weight, label: String) -> void
        def weight: () -> Integer?
        def label: () -> String
        def kind: () -> (:box | :bag)
        def heavy?: () -> bool
        def pair: () -> [String, Integer]
        def node: () -> Crate::Parcel?
        def self.build: () -> instance
        private def scale: (Integer factor) -> Integer
      end
    end
  RBS

  LIB = <<~RUBY
    module Crate
      Slot = Struct.new(:row, :column)
      Label = Data.define(:text, :color)
      Loose = Struct.new(*%i[a b])

      class Parcel
        def place
          Slot.new(1, 2)
          Slot.new(3)
          Label.new(text: "a", color: "b")
          Label.new(text: "c", color: "d")
        end
      end
    end
  RUBY

  def method_row(name, type, reason: nil, singleton: false)
    { "owner" => "::Crate::Parcel", "name" => name, "singleton" => singleton, "type" => type, "reason" => reason }
  end

  def variable_row(name, type, reason: nil)
    { "owner" => "::Crate::Parcel", "name" => name, "type" => type, "reason" => reason }
  end

  def results
    {
      "methods" => [
        method_row("weight", "::Integer | nil"), # same: an optional and a union with nil
        method_row("label", "untyped"),          # wider: untyped
        method_row("kind", "::Symbol"),          # wider: a class holds its literals
        method_row("heavy?", nil, reason: "the value its body ends with (`x.y`) is untyped (the def at lib/crate/parcel.rb:3), so sigfactory leaves its result untyped"),
        method_row("pair", "::Array[::String | ::Integer]"), # wider: an array holds a tuple of its members
        method_row("node", "::Crate::Parcel"),   # narrower: the hand's nil is gone
        method_row("tag", "::String"),           # different
        method_row("build", "::Crate::Parcel", singleton: true), # same: instance is the owner
        method_row("initialize", "untyped"),     # void
        method_row("gone", "::Integer")          # no key
      ],
      "variables" => [
        variable_row("@weight", "::Integer"),    # narrower
        variable_row("@label", nil, reason: "the value written at lib/crate/parcel.rb:9 is untyped, so sigfactory leaves it untyped"),
        variable_row("@tag", "::Symbol"),        # same: attr_reader's variable
        variable_row("@kind", "::Prism::node")   # alias
      ],
      "parameters" => [
        { "owner" => "::Crate::Parcel", "method" => "scale", "parameter" => "factor", "type" => "::Integer", "reason" => nil },
        { "owner" => "::Crate::Parcel", "method" => "initialize", "parameter" => "label", "type" => nil,
          "reason" => ":initialize at lib/crate/parcel.rb:2 names it, and something may call it by that name, so sigfactory leaves its parameters untyped" }
      ]
    }
  end

  def run_on(results)
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "sig"))
      FileUtils.mkdir_p(File.join(dir, "lib", "crate"))
      File.write(File.join(dir, "sig", "crate.rbs"), HAND)
      File.write(File.join(dir, "lib", "crate", "parcel.rb"), LIB)
      path = File.join(dir, "results.json")
      File.write(path, JSON.generate(results))
      out = StringIO.new
      texts = Dir.glob(File.join(dir, "lib", "**", "*.rb")).map { File.read(_1) }
      PlainAnswers.report(PlainAnswers.compare(JSON.parse(File.read(path)), PlainAnswers.hand([File.join(dir, "sig")])), PlainAnswers.records(texts), out)
      out.string
    end
  end

  def test_every_verdict_and_the_records
    assert_equal <<~OUT, run_on(results)
      methods: 10 decided; same 2, wider 3, untyped 1, narrower 1, alias 0, different 1, hand_untyped 0, void 1, no_key 1
        narrower ::Crate::Parcel#node: sigfactory ::Crate::Parcel / hand ::Crate::Parcel?
        different ::Crate::Parcel#tag: sigfactory ::String / hand ::Symbol
      variables: 4 decided; same 1, wider 0, untyped 1, narrower 1, alias 1, different 0, hand_untyped 0, void 0, no_key 0
        narrower ::Crate::Parcel @weight: sigfactory ::Integer / hand ::Integer?
      parameters: 2 decided; same 1, wider 0, untyped 1, narrower 0, alias 0, different 0, hand_untyped 0, void 0, no_key 0
      untyped reasons (3):
        1 :initialize at … names it, and something may call it by that name, so sigfactory leaves its parameters untyped
        1 the value its body ends with (`…`) is untyped (the def at …), so sigfactory leaves its result untyped
        1 the value written at … is untyped, so sigfactory leaves it untyped
      records: 2, fields 4, with a call of new 4, filled by every call 3
    OUT
  end

  # A type always holds itself and is held by untyped, whatever its shape.
  def test_a_type_holds_itself_and_untyped_holds_it
    ["::Integer", "::Array[::String]", "[::String, ::Integer]", "::Hash[::Symbol, ::String | nil]", ":box", "bool"].each do |text|
      type = RBS::Parser.parse_type(text)
      assert PlainAnswers.holds?(type, type), text
      assert PlainAnswers.holds?(RBS::Parser.parse_type("untyped"), type), text
      assert_equal :same, PlainAnswers.verdict(text, text, "::Crate::Parcel"), text
      assert_equal :wider, PlainAnswers.verdict("untyped | #{text}", text, "::Crate::Parcel"), text unless text == "untyped"
    end
  end
end
