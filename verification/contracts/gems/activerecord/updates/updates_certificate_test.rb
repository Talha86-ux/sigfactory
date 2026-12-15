# frozen_string_literal: true

# Holds the certificate of the update contract to what it is for: Lean
# accepts the status of each update and update! the contract writes, and
# refuses a status that leaves out a result of the save or admits one too
# many, also for many keyword sets of one model. Each case runs `certify`
# and Lean on a made-up output folder, so it needs `lean` and no
# application.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "updates"

class UpdatesCertificateTest < Minitest::Test
  include Contracts::ContractCase

  def signatures(sets, update: "bool?", bang: "true?")
    arms = ->(status) { sets.map { "(#{_1}: ::String) -> #{status}" }.join("\n    | ") }
    "class ::Parcel\n  def update: #{arms.(update)}\n  def update!: #{arms.(bang)}\nend\n"
  end

  def certify(sets, text)
    rows = sets.flat_map { |key| %w[update update!].map { { owner: "Parcel", name: _1, args: ["#{key}: ::String"] } } }
    certified("updates", report: { signatures: rows }, signatures: text)
  end

  def test_the_written_statuses_are_accepted_and_each_change_is_refused
    assert_certificate(
      "a status of update with a result too few: never false" => { update: "true?" },
      "a status of update with a result too few: never nil" => { update: "bool" },
      "a status of update! with a result too many: false" => { bang: "bool?" },
      "a status of update! with a result too few: never nil" => { bang: "true" },
      "a status of update! with another result: a record" => { bang: "::Parcel" }
    ) { |**changed| certify(%w[label], signatures(%w[label], **changed)) }
  end

  def test_many_keyword_sets_are_decided
    keys = (1..MANY).map { "column_#{_1}" }
    assert_certificate(
      "a status with a result too many among many" => [signatures(keys).sub("(column_#{MANY}: ::String) -> true?", "(column_#{MANY}: ::String) -> bool?")]
    ) { |text = signatures(keys)| certify(keys, text) }
  end
end
