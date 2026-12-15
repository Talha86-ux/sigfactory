# frozen_string_literal: true

# Lean holds the sums that the conformance saw to the codec's model: a
# sum over rows decodes, a sum over no rows is a Money of 0, a none
# relation sums to the Integer 0, and an extreme over no rows is nil.
# The writer stops when the conformance saw another kind of value, and
# when a reader is not the Money it noted.

require "minitest/autorun"
require_relative "../../../contract_case"

class MoneyCertificateTest < Minitest::Test
  include Contracts::ContractCase

  def observations(**changed)
    money = ->(cents) { { "kind" => "money", "cents" => cents } }
    nothing = { "kind" => "nil" }
    { "read" => money.(19), "addition" => money.(42), "sum" => money.(42), "empty_sql_sum" => money.(0),
      "contradiction_sum" => money.(0), "null_relation_sum" => { "kind" => "integer", "value" => 0 },
      "null_relation_maximum" => nothing, "maximum" => money.(23), "minimum" => money.(19),
      "empty_sql_minimum" => nothing, "missing_value" => nothing, "codec" => "digest" }.merge(changed.transform_keys(&:to_s))
  end

  def report(fields = [%w[Ticket fare]], **changed)
    { "fields" => fields.map { |owner, field| { "owner" => owner, "field" => field } }, "observations" => observations(**changed) }
  end

  def signatures(fields = [%w[Ticket fare]])
    text = +"class ::Money\n  def cents: () -> ::Integer\nend\n"
    fields.each { |owner, field| text << "class ::#{owner}\n  def #{field}: () -> ::Money?\nend\n" }
    text
  end

  def test_lean_holds_the_sums_to_what_the_conformance_saw
    held, printed = certified("money", report: report, signatures: signatures)
    assert held, printed
  end

  def test_many_money_columns_certify
    fields = (1..MANY).map { ["Ticket", "fare_#{_1}"] }
    held, printed = certified("money", report: report(fields), signatures: signatures(fields))
    assert held, printed
  end

  def test_an_empty_sum_of_another_amount_is_not_held
    zero = { "kind" => "money", "cents" => 1 }
    held, = certified("money", report: report(empty_sql_sum: zero, contradiction_sum: zero), signatures: signatures)
    refute held
  end

  def test_another_kind_of_value_stops_the_writer
    assert_raises(RuntimeError) { certified("money", report: report("null_relation_sum" => { "kind" => "money", "cents" => 0 }), signatures: signatures) }
    assert_raises(RuntimeError) { certified("money", report: report, signatures: signatures.sub("-> ::Money?", "-> ::Integer?")) }
  end
end
