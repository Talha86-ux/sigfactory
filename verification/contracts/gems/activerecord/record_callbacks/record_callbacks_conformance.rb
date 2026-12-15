# frozen_string_literal: true

# Compare object identity on a table made here. No application record
# or application callback enters this check.

require_relative "../../../conformance"

Contracts::Conformance.run("record_callbacks", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_callback_parcels) { |t| t.string :label }
  created = []
  destroyed = []
  parcel = Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_callback_parcels"
    def self.name = "CallbackParcel"
    after_create { created << self }
    after_destroy { destroyed << self }
  end
  check.observing do
    row = parcel.create!
    row.destroy!
    check.saw(after_create: created.one? && created.first.equal?(row),
      after_destroy: destroyed.one? && destroyed.first.equal?(row))
  end
end
