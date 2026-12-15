# frozen_string_literal: true

# Runs the built-in validators on the bundle's own Active Model and
# Active Record, on a table of its own in memory: presence, a maximum
# length, a format, and uniqueness each refuse the value they are for,
# with the error of their kind on the column, and a record that meets
# them all is valid. It runs in the bundle that the conformances share,
# whose application gives Active Record.

require_relative "../../../conformance"

Contracts::Conformance.run("validations", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_validated_records) do |t|
    t.string :label
    t.string :code
  end
  record = Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_validated_records"
    def self.name = "ValidatedRecord"
  end

  validates = File.join(Gem.loaded_specs.fetch("activemodel").full_gem_path, "lib/active_model/validations/validates.rb")
  check.holds("validates is the one of the locked file") { record.method(:validates).source_location&.first == validates }

  check.observing do
    record.validates(:label, presence: true, length: { maximum: 4 })
    record.validates(:code, presence: true, uniqueness: true, format: { with: /\A[a-z]+\z/ })
    record.create!(label: "good", code: "used")
    refused = lambda do |label, code, field, kind|
      candidate = record.new(label:, code:)
      !candidate.valid? && candidate.errors.of_kind?(field, kind)
    end
    check.holds("presence refuses nil with :blank") { refused.(nil, "free", :label, :blank) }
    check.holds("length refuses a longer value with :too_long") { refused.("large", "free", :label, :too_long) }
    check.holds("format refuses a value that does not match with :invalid") { refused.("good", "1", :code, :invalid) }
    check.holds("uniqueness refuses a value a row holds with :taken") { refused.("good", "used", :code, :taken) }
    check.holds("a record that meets every validator is valid") { record.new(label: "good", code: "free").valid? }
  end
end
