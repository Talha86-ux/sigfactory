# frozen_string_literal: true

# Check which shop exits can supply a result without running an app.
require "minitest/autorun"
require "hegel"
require "tmpdir"
require_relative "own_results"
require_relative "rescue_exits"

class RescueExitsTest < Minitest::Test
  include Hegel::Syntax::Methods
  def test_diagnostics_preserve_all_records_of_a_path
    a = { "code" => "Ruby::NoMethod", "start" => { "line" => 3, "column" => 7 }, "header" => "a" }
    b = a.merge("header" => "b")
    counts = lambda do |*groups|
      files = groups.map { |rows| { "path" => "a.rb", "diagnostics" => rows } }
      OwnResults::RescueExits.new(".", { "files" => files }).diagnostics
    end
    refute_equal counts[[a], [b]], counts[[b], [b]]
    assert_equal counts[[a], [b]], counts[[b], [a]]
    assert_equal counts[[a, b]], counts[[b, a]]
    refute_equal counts[[a, a, b]], counts[[a, b, b]]
  end


  def proof(body, other: "::String", kind: "typed", shift: 0)
    root = Prism.parse("def price\n#{body}\nend")
    assert_empty root.errors
    method = root.value.statements.body.first
    calls = []
    visit = lambda do |node|
      if node.is_a?(Prism::CallNode)
        name = node.name.to_s
        at = node.location
        result = { "book" => "::String", "total" => "::Integer", "raise" => "bot" }[name]
        calls << { "kind" => kind, "method_name" => name, "return_type" => result,
                   "method_decls" => [name == "raise" ? "::Kernel#raise" : "::Cart##{name}"],
                   "start" => { "line" => at.start_line, "column" => at.start_character_column },
                   "end" => { "line" => at.end_line, "column" => at.end_character_column + shift } }
      end
      node.compact_child_nodes.each { visit.call(_1) }
    end
    visit.call(method)
    file = { "path" => "app/cart.rb", "status" => "typed", "calls" => calls }
    Dir.mktmpdir do |app|
      FileUtils.mkdir_p("#{app}/sig/sigfactory")
      File.write("#{app}/sig/sigfactory/cart.rbs", <<~RBS)
        class ::Cart
          def book: () -> ::String
                  | (Integer) -> #{other}
          def total: () -> ::Integer
        end
      RBS
      OwnResults::RescueExits.new(app, { "files" => [file] }).proof(file["path"], method.body)&.last
    end
  end

  def test_else_replaces_only_the_normal_tail
    assert_equal "::String", proof("total; rescue; raise; else; book")
    assert_equal "(::String | ::Integer)", proof("book; rescue KeyError; raise; rescue; total")
    assert_equal "::String", proof("book; rescue; book")
  end

  def test_an_incomplete_or_displaced_answer_stays_open
    text = "book; rescue; raise"
    assert_nil proof(text, other: "::Integer")
    assert_nil proof(text, kind: "untyped")
    assert_nil proof(text, shift: 1)
    assert_nil proof("book; rescue; retry")
    assert_nil proof("book; rescue; unknown")
    assert_nil proof("book; rescue; raise; ensure; return total")
    assert_nil proof("return total if ready; book; rescue; raise")
    assert_nil proof("raise; rescue; raise")
    assert_nil proof("book; rescue; cart&.book")
  end

  def test_an_unknown_rescue_anywhere_prevents_a_result
    Hegel.test(test_cases: 20, seed: 6) do |tc|
      count = tc.draw(integers(min_value: 1, max_value: 5))
      arms = Array.new(count) { |i| "rescue Error#{i}; book" }
      arms[tc.draw(integers(min_value: 0, max_value: count - 1))] = "rescue Fault; unknown"
      assert_nil proof(["book", *arms].join("; "))
    end
  end
end
