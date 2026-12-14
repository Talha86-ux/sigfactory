# frozen_string_literal: true

# Holds the certificate of the contract to what it is for: Lean accepts
# the registration of the application's root, and the certificate refuses
# signatures where the member is not the one the contract writes. Each
# case runs `certify` and Lean on a made-up output folder, so it needs
# `lean` and no application.

require "minitest/autorun"
require_relative "../../../contract_case"

class PrimaryAbstractClassCertificateTest < Minitest::Test
  include Contracts::ContractCase

  def certified_for(member) = certified("primary_abstract_class", report: {}, signatures: "class ::ActiveRecord::Base\n#{member}end\n")

  def test_the_member_that_gives_its_receiver_is_accepted
    assert_equal [true, ""], certified_for("  def self.primary_abstract_class: () -> self\n")
  end

  def test_a_member_that_gives_another_type_is_refused
    error = assert_raises(RuntimeError) { certified_for("  def self.primary_abstract_class: () -> untyped\n") }
    assert_match(/written as/, error.message)
  end

  def test_no_member_is_refused
    assert_raises(RuntimeError) { certified_for("") }
  end
end
