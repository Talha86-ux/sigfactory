# frozen_string_literal: true

# Distinguish unconditional guards and direct returns from lookalikes.
require "minitest/autorun"
require_relative "query_bodies"
require_relative "query_contracts"
require_relative "query_certificates"

class QueryBodiesTest < Minitest::Test
  SOURCE = <<~RUBY
    def sort(*args)
      check_if_method_has_arguments!(__callee__, args)
      spawn.sort!(*args)
    end
    def sort!(*args)
      self
    end
  RUBY

  def analyze(source)
    defs = QueryBodies.definitions(source)
    QueryBodies.extract(defs.fetch("sort").first, defs)
  end

  def test_direct_guard
    assert_equal :sort!, analyze(SOURCE).fetch(:bang)
    assert_nil analyze(SOURCE.sub("args)", "values)"))
    assert_nil analyze(SOURCE.sub("check_if", "return if done?\n  check_if"))
    assert_nil analyze(SOURCE.sub("spawn", "another"))
    assert_nil analyze(SOURCE.sub("self", "nil"))
    assert_nil analyze(SOURCE.sub("self", "return nil if empty?\n  self"))
    assert_nil analyze(SOURCE + "def sort!(*args) = self\n")
  end

  def test_receiver_and_result
    rows = %w[scope all].map do |via|
      { "via" => via, "key" => ["order"], "empty" => "must contain arguments",
        "samples" => %w[id total].map { { "symbol" => _1, "records" => 1 } } }
    end
    text = QueryContracts.render(rows)
    assert_equal 2, QueryCertificates.render(text, rows).scan("theorem").size
    assert_raises(RuntimeError) { QueryCertificates.render(text.sub("self.", ""), rows) }
    assert_raises(RuntimeError) { QueryCertificates.render(text.sub("::ActiveRecord::Relation", "::Order"), rows) }
    assert_raises(RuntimeError) { QueryCertificates.render(text.sub(":id | :total", ":id"), rows) }
    assert_raises(RuntimeError) { QueryCertificates.render(text.sub(":id | :total", "untyped"), rows) }
    assert_raises(RuntimeError) { QueryCertificates.render(text.sub("(:id", "(?:id"), rows) }
  end
end
