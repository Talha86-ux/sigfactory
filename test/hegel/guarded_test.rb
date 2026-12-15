# frozen_string_literal: true

require "test_helper"
require "hegel"
require "sigfactory/guarded"

# A def drawn as a row of statements that guard, write, read, or test the
# variable, or call a method that writes it. A def gets a note exactly when
# it reads the variable at least once where it needs a value and each such
# read comes after a guard with nothing since that can write it: a write,
# a call on self that reaches a writer in the class or in a module of the
# app, the writer attr_writer makes, instance_variable_set, a send of a
# name the text does not give, yield, or super. A call of a library's
# method or on another receiver writes nothing. The note holds for the
# whole def, so one unguarded read must keep nil.
class GuardedPropertyTest < Minitest::Test
  include Hegel::Syntax::Methods

  SETTINGS = { test_cases: 300, seed: 11 }.freeze

  # Each statement with what it does to the guard: :guard, :clear, :read,
  # or nil for nothing.
  STATEMENTS = {
    "return unless @box" => :guard,
    "return if @box.nil?" => :guard,
    "raise ArgumentError if @box.blank?" => :guard,
    "@box or return" => :guard,
    "return unless (@box = find_box)" => :guard,
    "(@box = find_box) or raise" => :guard,
    "return if !(@box = take_box)" => :guard,
    "return if !@box = find_box" => :guard,
    "@box = find_box" => :clear,
    "empty_box" => :clear,
    "send(:empty_box)" => :clear,
    "send(next_name)" => :clear,
    "instance_variable_set(:@box, nil)" => :clear,
    "self.box = nil" => :clear,
    "unpack_box" => :clear,
    "yield" => :clear,
    "super" => :clear,
    "send(:polish)" => nil,
    "courier.box = nil" => nil,
    "polish" => nil,
    "@box.size" => :read,
    "weigh(@box)" => :read,
    "@box.nil?" => nil,
    "@box&.size" => nil,
    "count += 1" => nil
  }.freeze

  def test_a_chain_keeps_a_guard_only_on_paths_that_reach_it
    Hegel.test(test_cases: 100, seed: 14) do |tc|
      n = tc.draw(integers(min_value: 1, max_value: 6))
      prefix = tc.draw(sampled_from(["@box", "(@box && ready?)", "!@box.nil?", "(ready? || @box)"]))
      middle = tc.draw(sampled_from(["ready?", "clear", "((@box = nil) || ready?)", "yield"]))
      parts = [prefix, *Array.new(n, middle), "@box.full?"]
      body = "if #{parts.join(' && ')}\n      @box.size\n    end"
      expected = prefix != "(ready? || @box)" && middle == "ready?"
      text = "class Shelf\n  def count\n    #{body}\n  end\n  def clear = @box = nil\nend\n"
      notes = Sigfactory::Guarded.notes({ "shelf.rb" => text }, [], [["::Shelf", "@box", "::Box | nil"]])
      assert_equal expected, notes.any? { _1.line == 2 }, text
    end
  end

  def expected(rows)
    guarded = false
    reads = [] #: Array[bool]
    rows.each do |row|
      case STATEMENTS.fetch(row)
      when :guard then guarded = true
      when :clear then guarded = false
      when :read then reads << guarded
      end
    end
    !reads.empty? && reads.all?
  end

  def test_a_def_is_noted_exactly_when_each_read_is_guarded
    Hegel.test(**SETTINGS) do |tc|
      rows = tc.draw(arrays(sampled_from(STATEMENTS.keys), max_size: 6))
      body = rows.map { "    #{_1}\n" }.join
      text = "class Shelf\n  def look\n#{body}  end\n\n  private\n\n  def empty_box\n    @box = nil\n  end\nend\n"
      packing = "module Packing\n  def unpack_box\n    @box = nil\n  end\nend\n"
      notes = Sigfactory::Guarded.notes({ "shelf.rb" => text, "packing.rb" => packing }, [], [["::Shelf", "@box", "::Box | nil"]])
      assert_equal expected(rows), notes.any? { _1.line == 2 }, text
      assert(notes.all? { _1.type == "::Box" })
    end
  end
end
