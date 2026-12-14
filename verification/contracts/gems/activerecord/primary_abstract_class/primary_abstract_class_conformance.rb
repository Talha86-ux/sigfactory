# frozen_string_literal: true

# Runs primary_abstract_class on the bundle's own Active Record, with two
# abstract classes of its own, and hands the contract the five facts of
# the registration: the call gives its receiver, makes it abstract and
# registers it, the same class may say it again, and another class is
# refused while the first stays. It boots the application for Active
# Record, and puts back the application's own registration after.

require_relative "../../../conformance"

# The classes need names: the registration compares the names of classes.
module SigfactoryPrimaryAbstractClass; end

Contracts::Conformance.run("primary_abstract_class", plan: :required) do |check|
  inheritance = File.join(Gem.loaded_specs.fetch("activerecord").full_gem_path, "lib/active_record/inheritance.rb")
  check.holds("primary_abstract_class is the one of the locked file") do
    ActiveRecord::Base.method(:primary_abstract_class).source_location&.first == inheritance
  end
  first = SigfactoryPrimaryAbstractClass.const_set(:PrimaryRecord, Class.new(ActiveRecord::Base))
  other = SigfactoryPrimaryAbstractClass.const_set(:CompetingRecord, Class.new(ActiveRecord::Base))
  registered = ActiveRecord.application_record_class
  begin
    ActiveRecord.application_record_class = nil
    facts = check.observing do
      result = first.primary_abstract_class
      seen = { same_class: result.equal?(first), abstract: first.abstract_class?,
        registered: ActiveRecord.application_record_class.equal?(first), repeat: first.primary_abstract_class.equal?(first) }
      seen[:conflict_preserved] = begin
        other.primary_abstract_class
        false
      rescue ArgumentError
        ActiveRecord.application_record_class.equal?(first) && !other.abstract_class?
      end
      seen
    end
  ensure
    ActiveRecord.application_record_class = registered
  end
  facts.each { |fact, value| check.holds("primary_abstract_class #{fact.to_s.tr('_', ' ')}") { value } }
  check.saw(**facts)
end
