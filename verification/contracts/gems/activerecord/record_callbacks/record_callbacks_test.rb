# frozen_string_literal: true

# Check where self changes in a shop model. Keep replacements and
# registrations whose block shape is unknown out of the contract.

require "minitest/autorun"
require "hegel"
require_relative "../../../contract_case"
require_relative "../../../../pipeline/chain"
require_relative "record_callbacks"

class RecordCallbacksTest < Minitest::Test
  include Contracts::ContractCase
  include Hegel::Syntax::Methods

  SOURCE = <<~RUBY
    class Parcel
      after_create { label }
      after_destroy { label && missing_tag }
      label
    end
  RUBY
  BASE = "class ::Parcel\n  def label: () -> ::String\nend\n"
  FILES = { "app/models/parcel.rb" => SOURCE }.freeze

  def shop
    written("record_callbacks", text: BASE, files: FILES, checked: FILES, sources: {},
      report: { models: [{ owner: "Parcel" }] }, seen: { after_create: true, after_destroy: true })
  end

  def test_only_the_callback_body_reads_the_record
    text, report = shop
    errors = Pipeline::Chain.measure(FILES, text).fetch(:diagnostics).sort_by { _1[:line] }
    assert_equal [3, 4], errors.map { _1[:line] }
    assert_equal "Type `::Parcel` does not have method `missing_tag`", errors.first[:message]
    assert_equal "Type `singleton(::Parcel)` does not have method `label`", errors.last[:message]
    assert_equal 2, Contracts::RecordCallbacks.probe(text, report)
  end

  def test_only_direct_plain_blocks
    Hegel.test(test_cases: 40, seed: 82) do |tc|
      hook = tc.draw(sampled_from(%w[after_create after_destroy]))
      other = tc.draw(sampled_from(["", "self.#{hook} {}", "#{hook} :pack", "#{hook} { |p| p }",
        "def self.#{hook} = nil", "#{hook}(&:pack)", "#{hook} if: :ready? do end"]))
      body = Prism.parse("#{hook} { label }\n#{other}").value.statements.body
      assert_equal other.empty?, Contracts::RecordCallbacks.hooks(body).include?(hook.to_sym)
    end
  end

  def test_each_hook_needs_its_own_observation
    text, report = shop
    assert_certificate(
      wrong_receiver: [text.sub("[self: instance]", "[self: singleton(::Parcel)]"), report],
      missing_destroy: [text, report.merge(observations: { after_create: true, after_destroy: false })]
    ) { |signature = text, evidence = report| certified("record_callbacks", report: evidence, signatures: signature) }
  end
end
