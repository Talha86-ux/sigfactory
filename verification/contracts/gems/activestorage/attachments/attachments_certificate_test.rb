# frozen_string_literal: true

# Holds the certificate of the attachments contract to what it is for:
# Lean accepts the observation the macros gave, and refuses a nil
# reader, a filled attach that stayed empty, and a written reader that
# still admits nil. Each case runs `certify` and Lean on a made-up
# output folder, so it needs `lean` and no application.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "attachments"

class AttachmentsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SEEN = Contracts::Attachments::SEEN.transform_keys(&:to_s)
  ROWS = [{ "owner" => "Portrait", "name" => "avatar", "kind" => "one" }].freeze
  SIGNATURES = <<~RBS
    class ::ActiveStorage::Attached::One
      def attached?: () -> bool
    end
    class ::ActiveStorage::Attached::Many
      def attached?: () -> bool
    end
    class ::Portrait
      def avatar: () -> ::ActiveStorage::Attached::One
    end
  RBS

  def accepted(seen: SEEN, rows: ROWS, signatures: SIGNATURES)
    certified("attachments", report: { rows:, observations: seen }, signatures:)
  end

  def test_what_rails_gives_is_accepted_and_each_change_is_refused
    assert_certificate(
      "a reader the conformance saw as nil" => { seen: SEEN.merge("one_missing" => true) },
      "an attach after which attached? stayed false" => { seen: SEEN.merge("filled_one" => false) },
      "a written reader that still admits nil" => {
        signatures: SIGNATURES.sub("() -> ::ActiveStorage::Attached::One", "() -> ::ActiveStorage::Attached::One?")
      },
      "attached? written as a String" => {
        signatures: SIGNATURES.sub("def attached?: () -> bool", "def attached?: () -> ::String")
      }
    ) { |**change| accepted(**change) }
  end
end
