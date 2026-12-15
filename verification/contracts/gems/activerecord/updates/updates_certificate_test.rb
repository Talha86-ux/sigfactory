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

  def test_the_written_statuses_are_accepted
    assert_equal [true, ""], certify(%w[label], signatures(%w[label]))
  end

  def test_a_status_with_a_result_too_few_or_too_many_is_refused
    [{ update: "true?" }, { update: "bool" }, { bang: "bool?" }, { bang: "true" }, { bang: "::Parcel" }].each do |changed|
      refute certify(%w[label], signatures(%w[label], **changed)).first, changed.inspect
    end
  end

  def test_many_keyword_sets_are_decided
    keys = (1..MANY).map { "column_#{_1}" }
    assert_equal [true, ""], certify(keys, signatures(keys))
    text = signatures(keys).sub("(column_#{MANY}: ::String) -> true?", "(column_#{MANY}: ::String) -> bool?")
    refute certify(keys, text).first
  end
end
