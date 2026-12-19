# frozen_string_literal: true

# Lean holds what the conformance saw to the tables the contract types,
# and the type a group named in a folder of another type. Each change
# below takes one answer away, and Lean refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "spec_groups"

class SpecGroupsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SEEN = Contracts::SpecGroups::SEEN

  def certify(**changes)
    certified("spec_groups", report: { "observations" => SEEN.merge(changes.transform_keys(&:to_s)) }, signatures: "")
  end

  def test_lean_holds_the_tables_and_each_change_is_refused
    assert_certificate(
      "no shared matchers" => { shared: [] },
      "a type with another module" => { groups: SEEN.fetch("groups").merge("model" => "RSpec::Rails::RequestExampleGroup") },
      "a folder the conformance did not see" => { folders: SEEN.fetch("folders").except("api") },
      "a folder of another type" => { folders: SEEN.fetch("folders").merge("routing" => "request") },
      "a named type the folder replaced" => { explicit: "request" }
    ) { |**changed| certify(**changed) }
  end
end
