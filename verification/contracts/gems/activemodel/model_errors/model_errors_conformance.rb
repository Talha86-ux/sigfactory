# frozen_string_literal: true

# Reads errors on the booted application's Active Model and Active Record:
# on a plain object that includes ActiveModel::Validations, on a new
# record, on a dup and on its original after a read, and on a record
# after reload. It hands the contract the class of each and whether the
# dup shares its original's errors.

require_relative "../../../conformance"

Contracts::Conformance.run("model_errors", database: :memory, plan: :required) do |check|
  check.table(:parcels_for_errors) { |t| t.string :label }
  record_class = Class.new(ActiveRecord::Base) do
    self.table_name = "parcels_for_errors"
    validates :label, presence: true
    def self.name = "ParcelForErrors"
  end
  plain_class = Class.new do
    include ActiveModel::Validations
    attr_accessor :label
    validates :label, presence: true
    def self.name = "PlainForErrors"
  end

  seen = check.observing do
    plain = plain_class.new
    plain.valid?
    record = record_class.new
    check.holds("errors gives the same object on a second read") { record.errors.equal?(record.errors) }
    record.valid?
    copy = record.dup
    shares = copy.errors.equal?(record.errors)
    check.holds("a dup's errors start empty") { copy.errors.empty? }
    saved = record_class.create!(label: "Stamped")
    saved.errors.add(:label, :invalid)
    saved.reload
    classes = [plain.errors, record.errors, copy.errors, record.errors, saved.errors].map { _1.class.name }
    { classes:, dup_shares: shares }
  end
  check.saw(**seen)
end
