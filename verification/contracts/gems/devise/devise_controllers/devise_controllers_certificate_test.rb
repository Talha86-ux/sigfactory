# frozen_string_literal: true

# Holds the certificate of the Devise controller contract to what it is
# for: Lean accepts the superclasses that Devise's source names, and
# refuses another parent, a callbacks controller that skips
# DeviseController, and a class the RBS lost. Each case runs `certify` and
# Lean on a made-up output folder, so it needs `lean` and no application.

require "minitest/autorun"
require_relative "../../../contract_case"

class DeviseControllersCertificateTest < Minitest::Test
  include Contracts::ContractCase

  def certified_with(devise: "::ParcelController", callbacks: "::DeviseController", omit: false)
    signatures = +"class ::ParcelController\nend\nclass ::DeviseController < #{devise}\nend\n"
    signatures << "module ::Devise\nend\nclass ::Devise::OmniauthCallbacksController < #{callbacks}\nend\n" unless omit
    certified("devise_controllers", report: { observations: { parent: "ParcelController" } }, signatures:)
  end

  def test_the_superclasses_of_the_source_are_accepted_and_each_change_is_refused
    assert_certificate(
      "another parent" => { devise: "::Object" },
      "a callbacks controller that skips DeviseController" => { callbacks: "::ParcelController" },
      "a lost callbacks controller" => { omit: true }
    ) { |**change| certified_with(**change) }
  end
end
