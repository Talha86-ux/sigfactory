# frozen_string_literal: true

# Lean holds what the conformance saw of Action View's render to the
# model: every form ran the partial with the view that rendered it, and
# a bare name was looked for in the prefixes the model gives. Each
# change below takes one answer away, and Lean refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "partial_renders"

class PartialRendersCertificateTest < Minitest::Test
  include Contracts::ContractCase

  CONTRACT = Contracts::PartialRenders
  SEEN = CONTRACT::SEEN

  def report(**changed)
    { "observations" => SEEN.merge(changed.transform_keys(&:to_s)) }
  end

  def certify(**changed) = certified("partial_renders", report: report(**changed), signatures: "")

  def test_lean_holds_the_renders_to_the_model_and_each_change_is_refused
    assert_certificate(
      "a collection item that ran in another view" => { view: SEEN["view"].merge("collection" => false) },
      "a controller render that ran outside its view context" => { controller: SEEN["controller"].merge("object" => false) },
      "a template that read something else than the controller wrote" => { assigned: false },
      "a bare name looked for in application first" => { prefixes: %w[application boards] }
    ) { |**changed| certify(**changed) }
  end

  def test_a_form_the_conformance_did_not_render_stops_the_certificate
    assert_raises(KeyError) { certify(view: SEEN["view"].except("bare")) }
  end
end
