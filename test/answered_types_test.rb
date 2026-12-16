# frozen_string_literal: true

require "test_helper"
require "sigfactory/contracts"

# A name a library answers in method_missing has no def to ask about, so
# a contract's type of it is declared in the skeleton of its owner where
# the checked code runs the statement that makes the library answer it,
# in a file that requires what the contract names. The contract here is
# invented over the shop's own TestCase and models.
class AnsweredTypesTest < Minitest::Test
  C = Sigfactory::Contracts
  F = Sigfactory::Facts

  OWNER = "ActiveSupport::TestCase"
  PATH = "lib/active_record/test_fixtures.rb"
  PREMISE = C::Premise.new(gem: "activerecord", path: PATH, key: "ActiveRecord::TestFixtures#method_missing@0", bodies: %w[aa])
  ANSWER = C::Answered.new(owner: OWNER, name: "%{accessor}", type: "(%{names}) -> ::%{model}", answered_by: "ActiveRecord::TestFixtures#method_missing",
                           reads: nil, forwards_to: nil, on_include: nil, enabled_by: "fixtures :all", required: "rails/test_help", expands: "fixture_sets", by: ["ActiveRecord::TestFixtures#method_missing"],
                           untyped: nil, overridden_by: ["set_fixture_class"])
  READERS = C::Contract.new(name: "activerecord/fixture_readers", premises: [PREMISE], typed: [], guards: [], assumed: [], answered: [ANSWER])
  SETS = { "fixture_sets" => [{ "accessor" => "customers", "model" => "Customer", "names" => ':aki | "aki"' }] }.freeze
  TYPED = "  def customers: (:aki | \"aki\") -> ::Customer\n"
  HELPER = "require \"rails/test_help\"\n\nmodule ActiveSupport\n  class TestCase\n    fixtures :all\n  end\nend\n"

  def facts(digest: "aa", expansions: SETS)
    body = F::Body.new(gem: "activerecord", version: "8.1.0", path: PATH, key: PREMISE.key, digest:, state: "active", detail: nil)
    Shop.facts.with(bodies: [body], expansions:)
  end

  def outlines(text = HELPER) = Shop.outlines + Sigfactory::Outline.of(text)

  # The lines of the reader alone, so a failure prints no whole skeleton.
  def text(facts, outlines, written: {}) = Sigfactory::Signatures.of(facts, Shop.declarations, outlines, [READERS], written:).values.join.lines.grep(/def customers:/).join

  def reasons(facts, outlines, written: {})
    Sigfactory::Signatures.untyped(facts, Shop.declarations, outlines, [READERS], written:).filter_map { |owner, entry| entry.reason if owner == OWNER && entry.subject == "method customers" }
  end

  def test_the_reader_is_declared_where_the_statement_runs
    assert_includes text(facts, outlines), TYPED
    assert_empty reasons(facts, outlines)
  end

  def test_no_statement_declares_nothing
    refute_includes text(facts, Shop.outlines), "def customers:"
    refute_includes text(facts, outlines(HELPER.sub("fixtures :all", "fixtures :customers"))), "def customers:"
  end

  def test_no_set_declares_nothing
    refute_includes text(facts(expansions: nil), outlines), "def customers:"
  end

  def test_each_reason_leaves_the_reader_untyped_and_says_why
    untyped = "  def customers: (*untyped, **untyped) ?{ (untyped) -> untyped } -> untyped\n"
    changed = facts(digest: "bb")
    assert_includes text(changed, outlines), untyped
    assert_equal 1, reasons(changed, outlines).size
    # The shop's own test helper requires it too, so it is left out here.
    unrequired = Shop.outlines.reject { _1.name == OWNER } + Sigfactory::Outline.of(HELPER.sub("require \"rails/test_help\"\n", ""))
    assert_includes text(facts, unrequired), untyped
    assert_match(/does not require "rails\/test_help"/, reasons(facts, unrequired).first)
    called = { "set_fixture_class" => "test/test_helper.rb" }
    assert_includes text(facts, outlines, written: called), untyped
    assert_match(/calls set_fixture_class \(test\/test_helper.rb\)/, reasons(facts, outlines, written: called).first)
    nowhere = { "fixture_sets" => [{ "accessor" => "customers", "model" => "Nowhere", "names" => ":aki" }] }
    assert_match(/names Nowhere/, reasons(facts(expansions: nowhere), outlines).first)
  end
  def test_with_no_statement_every_instance_answers
    # As FactoryBot's definition proxy answers each name it does not
    # define: the name needs no statement, and no require is asked for.
    anywhere = READERS.with(answered: [ANSWER.with(enabled_by: nil)])
    lines = Sigfactory::Signatures.of(facts, Shop.declarations, Shop.outlines, [anywhere]).values.join.lines.grep(/def customers:/).join
    assert_includes lines, TYPED
    unrequired = Shop.outlines.reject { _1.name == OWNER } + Sigfactory::Outline.of(HELPER.sub("require \"rails/test_help\"\n", ""))
    assert_includes Sigfactory::Signatures.of(facts, Shop.declarations, unrequired, [anywhere]).values.join, TYPED
  end
end
