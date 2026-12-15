# frozen_string_literal: true

# Declares an attribute of each kind that names no column on the
# bundle's own Active Record, on a table of its own in memory, and reads
# and writes it: a record from `new` gives nil or the default, each
# assignment gives the type's cast of the value or nil, and a loaded
# record gives nil again, because no column keeps the value. It hands the
# contract the kinds that cast so, and the names that a record answers
# before any attribute, which an attribute must not take. It runs in the
# bundle that the conformances share, whose application gives Active
# Record and the base class of its models.

require_relative "../../../conformance"

Contracts::Conformance.run("virtual_attributes", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_virtual_records) do |t|
    t.string :label
  end
  record = Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_virtual_records"
    def self.name = "VirtualRecord"
    attribute :tally, :integer
    attribute :remark, :string
    attribute :flagged, :boolean, default: false
  end

  attributes = File.join(Gem.loaded_specs.fetch("activerecord").full_gem_path, "lib/active_record/attributes.rb")
  check.holds("resolve_type_name is the one of the locked file") { record.method(:resolve_type_name).source_location&.first == attributes }

  # Each kind's attribute, the class its reader gives, and the values to
  # write, each with what the reader gives after it.
  kinds = {
    "integer" => [:tally, [Integer], { 3 => 3, "4" => 4, "12abc" => 12, 2.9 => 2, "" => nil, nil => nil }],
    "string" => [:remark, [String], { "plain" => "plain", 1 => "1", :sym => "sym", true => "t", nil => nil }],
    "boolean" => [:flagged, [TrueClass, FalseClass], { true => true, "0" => false, "f" => false, 1 => true, "" => nil, nil => nil }]
  }

  seen = []
  check.observing do
    fresh = record.new
    check.holds("a record from new gives nil, or the default") { [fresh.tally, fresh.remark, fresh.flagged] == [nil, nil, false] }
    kinds.each do |kind, (name, classes, values)|
      casts = values.all? do |given, expected|
        fresh.public_send(:"#{name}=", given)
        read = fresh.public_send(name)
        read == expected && (read.nil? || classes.any? { read.is_a?(_1) })
      end
      seen << kind if casts
    end
    check.holds("each kind's reader gives the cast of the written value, or nil") { seen == kinds.keys }
    fresh.assign_attributes(tally: 5, remark: "kept", flagged: true)
    fresh.save!
    loaded = record.find(fresh.id)
    check.holds("a loaded record gives nil or the default, because no column keeps the value") { [loaded.tally, loaded.remark, loaded.flagged] == [nil, nil, false] }
  end

  reserved = [ActiveRecord::Base, ApplicationRecord].flat_map do |klass|
    klass.instance_methods + klass.private_instance_methods + klass.protected_instance_methods
  end
  check.saw(kinds: seen, reserved: reserved.map(&:to_s).uniq.sort)
end
