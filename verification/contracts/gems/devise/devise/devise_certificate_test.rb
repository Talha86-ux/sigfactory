# frozen_string_literal: true

# Holds the certificate of the Devise contract to what it is for: Lean
# accepts the returns that the written RBS gives the helpers, and refuses
# a helper whose return the RBS changed to another kind of the model.
# Each case runs `certify` and Lean on a made-up output folder, so it
# needs `lean` and no application.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "devise_case"

class DeviseCertificateTest < Minitest::Test
  include Contracts::ContractCase

  def accepted(signatures: DeviseCase::WRITTEN, mappings: [DeviseCase::MAPPING]) =
    certified("devise", report: { mappings: }, signatures:)

  # `current_user` is the mapping's class or nil; a signature that said
  # bool would be one the model does not give it.
  def test_the_written_returns_are_accepted_and_each_change_is_refused
    assert_certificate(
      "a return changed in the rbs" => { signatures: DeviseCase::WRITTEN.sub("def current_user: () -> ::User?", "def current_user: () -> bool") },
      "a signed in helper turned untyped" => { signatures: DeviseCase::WRITTEN.sub("def user_signed_in?: () -> bool", "def user_signed_in?: () -> untyped") },
      "a current helper turned untyped" => { signatures: DeviseCase::WRITTEN.sub("def current_user: () -> ::User?", "def current_user: () -> untyped") }
    ) { |**change| accepted(**change) }
  end

  # Another class or nil is no kind of the model: the mapping names one.
  def test_a_return_that_no_kind_names_is_not_certified
    assert_raises(KeyError, RuntimeError) { accepted(signatures: DeviseCase::WRITTEN.sub("def current_user: () -> ::User?", "def current_user: () -> ::Admin?")) }
  end

  def test_a_helper_that_the_rbs_lost_is_not_certified
    assert_raises(RuntimeError) { accepted(signatures: DeviseCase::WRITTEN.sub("def user_session: () -> untyped\n", "")) }
  end


  # As many mappings as MANY, each with its four helpers.
  NAMES = (1..MANY).map { "member#{_1}" }.freeze
  HELPERS = "def current_user: () -> ::User?\ndef user_signed_in?: () -> bool\n" \
    "def authenticate_user!: (?untyped) -> untyped\ndef user_session: () -> untyped\n"

  def wide(last = HELPERS)
    helpers = NAMES.map { |name| (name == NAMES.last ? last : HELPERS).gsub("user", name) }.join
    accepted(signatures: DeviseCase::WRITTEN.sub(HELPERS, helpers),
      mappings: NAMES.map { DeviseCase::MAPPING.merge("name" => _1, "resource" => "#{_1}s") })
  end

  def test_many_mappings_are_accepted_and_a_return_changed_among_them_is_refused
    assert_certificate(
      "a return changed among many mappings" => [HELPERS.sub("def user_signed_in?: () -> bool", "def user_signed_in?: () -> untyped")]
    ) { |last = HELPERS| wide(last) }
  end
end
