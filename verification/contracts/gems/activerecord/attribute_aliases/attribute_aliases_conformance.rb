# frozen_string_literal: true

# Runs alias_attribute on the bundle's own Active Record, on a table of
# its own in memory: the alias reads and writes its column, where takes
# it as a key, and pluck gives the column's values by its name. It hands
# the contract one fact: the names that a record answers before any
# alias, which an alias must not take. It runs in the bundle that the
# conformances share, whose application gives Active Record and the base
# class of its models.

require_relative "../../../conformance"

Contracts::Conformance.run("attribute_aliases", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_alias_records) do |t|
    t.string :label
    t.text :description
  end
  record = Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_alias_records"
    def self.name = "AliasRecord"
    alias_attribute :remarks, :description
  end

  methods = File.join(Gem.loaded_specs.fetch("activerecord").full_gem_path, "lib/active_record/attribute_methods.rb")
  check.holds("alias_attribute is the one of the locked file") { record.method(:alias_attribute).source_location&.first == methods }

  check.observing do
    fresh = record.create!(label: "annotated", remarks: "initial")
    check.holds("the alias reads what create! wrote to the column through it") { [fresh.description, fresh.remarks] == %w[initial initial] }
    fresh.remarks = "changed"
    fresh.save!
    check.holds("the alias's writer writes the column") { fresh.reload.description == "changed" && fresh.remarks == "changed" }
    scope = record.where(remarks: "changed")
    check.holds("where takes the alias as a key of the column") { scope.to_a == [fresh] }
    check.holds("pluck by the alias gives the column's values from SQL") { scope.pluck(:remarks) == ["changed"] }
    check.holds("pluck by the alias gives the column's values from loaded rows") { scope.load.pluck(:remarks) == ["changed"] }
    fresh.remarks = nil
    fresh.save!
    check.holds("the alias's writer takes nil, and the reader gives it") { fresh.reload.description.nil? && fresh.remarks.nil? }
    check.holds("where finds a nil column by the alias") { record.where(id: fresh.id, remarks: nil).exists? }
  end

  reserved = [ActiveRecord::Base, ApplicationRecord].flat_map do |klass|
    klass.instance_methods + klass.private_instance_methods + klass.protected_instance_methods
  end
  check.saw(reserved: reserved.map(&:to_s).uniq.sort)
end
