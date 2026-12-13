# frozen_string_literal: true

# Scope inference must reject dynamic calls and unrelated attributes.
require "minitest/autorun"
require_relative "scope_rules"
require_relative "scope_certificates"

class ScopeTest < Minitest::Test
  def infer(body, option = 'class_name: "Article"')
    result = Prism.parse("has_one :latest, -> { #{body} }, #{option}")
    assert result.success?
    binding = { "target" => "Article", "association" => "latest", "columns" => %w[title published],
                "macro" => "has_one", "extensions" => [] }
    ScopeRules.infer(result.value.statements.body.first, binding)
  end

  def test_uses_reflected_target_and_literal_sort
    shape = infer("order(published: :asc)")
    assert_includes shape[:command], "::ActiveRecord::Relation & ::Article::_ByPlacement"
    assert_includes shape[:order], "published: :asc"
    assert_includes infer("order(:title)")[:order], "(:title)"
  end

  def test_unknown_shapes_and_target_mismatches
    ["order(:name)", "order(title: :other)", "order(:title, :published)", "order(**options)",
     "owner.order(:title)", "order(column)", "order(:title); nil", "where(:title)"].each do |expr|
      assert_raises(RuntimeError) { infer(expr) }
    end
    assert_raises(RuntimeError) { infer("order(:title)", 'class_name: "Other"') }
    assert_raises(RuntimeError) { infer("order(:title)", "extend: Unexpected") }
  end

  def test_callback_bridge_checks_receiver_and_truthiness
    command = infer("order(:title)")[:command]
    parse = lambda do |source|
      proc_type = RBS::Parser.parse_method_type(source).type.required_positionals.last.type
      ScopeCertificates.tags(proc_type, "Article")
    end
    assert_equal %w[.relation .nilValue .falseValue], parse.call(command)
    assert_raises(RuntimeError) { parse.call(command.sub("false", "true")) }
    assert_raises(RuntimeError) { parse.call(command.sub("::Article", "::Other")) }
    assert_raises(RuntimeError) { parse.call(command.sub("^()", "^(String)")) }
  end
end
