# frozen_string_literal: true

# Lean holds the members a run wrote on each relation to the model of a
# relation's dispatch. Each change below takes one answer away, and Lean
# refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "relation_class_methods"

class RelationClassMethodsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  RESERVED = %w[where first find_each to_a].freeze

  def certify(class_method: true, reserved: RESERVED, methods: %w[recent cheap])
    report = { "observations" => { "class_method" => class_method, "reserved_relation_methods" => reserved },
               "models" => [{ "name" => "Parcel", "methods" => methods }] }
    certified("relation_class_methods", report:, signatures: "")
  end

  def test_lean_holds_the_members_to_the_model_and_each_change_is_refused
    assert_certificate(
      "a member over a name the relation answers itself" => { methods: %w[recent first] },
      "a member named new" => { methods: %w[new] },
      "a class method that did not run scoped" => { class_method: false }
    ) { |**changed| certify(**changed) }
  end
end
