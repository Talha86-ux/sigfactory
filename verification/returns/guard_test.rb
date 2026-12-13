# frozen_string_literal: true

# Exercise ambiguous branches and incompatible boot observations without
# evaluating the guard expression in the scanner.
require "minitest/autorun"
require_relative "guarded"
require_relative "guard_selection"
require "json"

class GuardTest < Minitest::Test
  def scan(code)
    tree = Prism.parse(code)
    assert tree.success?
    rows = Guarded.find(tree.value, "lib/example.rb", code)
    JSON.parse(JSON.generate(rows)).map { _1.merge("gem" => "example") }
  end

  def test_lexical_branches_are_distinct
    rows = scan(<<~RUBY)
      module Demo
        class << self
          if unknown?
            def pick(x, y) = x
          elsif alternate?
            def pick(x, y) = y
          else
            def pick(x, y) = nil
          end
        end
      end
    RUBY
    assert_equal 3, rows.size
    assert rows.all? { _1["singleton"] && _1["owner"] == "Demo" }
    assert_equal [0, 1, nil], rows.map { _1.dig("evidence", "projection") }
    assert_equal %w[else then], rows[1]["guards"].map { _1["arm"] }
    live = rows[1].merge("active" => true)
    audit = GuardSelection.audit([{ "name" => "example", "guarded" => rows }], [], [live])
    assert_equal 1, audit[:summary][:active]
    assert_equal ["different definition line", nil, "different definition line"], audit[:rows].map { _1["rejection"] }
  end

  def test_do_not_infer_from_a_same_line_alternative
    rows = scan("class C; if flag; def x = 1; else; def x = false; end; end")
    assert_equal 2, rows.size
    live = rows.first.merge("active" => true)
    rows.each { assert_equal "ambiguous source location", GuardSelection.reason(_1, [live], false) }
  end

  def test_nested_method_and_dynamic_block_are_not_class_body_evidence
    rows = scan(<<~RUBY)
      unless defined?(Other)
        class A::B
          def host
            def nested = 3
          end
          self.class_eval { def dynamic = 0 }
          case option
          when :x then def self.x = true
          else def self.x = false
          end
        end
      end
    RUBY
    assert_equal %w[host x x], rows.map { _1["name"] }
    assert rows.all? { _1["owner"] == "A::B" }
    assert_equal %w[true false], rows.last(2).map { _1.dig("evidence", "type") }
  end

  def test_rejects_stale_or_ambiguous_provenance
    row = scan("module M; def value = :yes if predicate; end").fetch(0)
    live = row.merge("active" => true)
    assert_nil GuardSelection.reason(row, [live], false)
    assert GuardSelection.reason(row, [live], true)
    assert GuardSelection.reason(row, [live, live], false)
    assert GuardSelection.reason(row, [], false)
    [{ "active" => false }, { "source_sha256" => "stale" }, { "parameters" => [["req", "x"]] }].each do |delta|
      assert GuardSelection.reason(row, [live.merge(delta)], false)
    end
  end
end
