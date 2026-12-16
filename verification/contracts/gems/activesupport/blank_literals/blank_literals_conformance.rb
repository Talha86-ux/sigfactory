# frozen_string_literal: true

# Calls blank? and present? on nil, false, and true with the bundle's own
# Active Support, and hands the contract what each gave and the file Ruby
# names for each method. It loads Active Support alone, and no
# application.

require_relative "../../../conformance"

Contracts::Conformance.run("blank_literals", application: false, plan: :required) do |check|
  require "active_support/core_ext/object/blank"

  values = { "NilClass" => nil, "FalseClass" => false, "TrueClass" => true }
  root = Gem.loaded_specs.fetch("activesupport").full_gem_path
  gave = check.observing { values.transform_values { [_1.blank?, _1.present?] } }
  files = check.observing do
    values.transform_values do |value|
      %i[blank? present?].map { value.method(_1).source_location&.first&.delete_prefix("#{root}/") }
    end
  end
  check.holds("each method is the class's own") do
    values.all? { |owner, value| %i[blank? present?].all? { value.method(_1).owner.name == owner } }
  end
  check.holds("each method takes no argument") do
    values.values.all? do |value|
      %i[blank? present?].all? do |name|
        value.public_send(name, 1)
        false
      rescue ArgumentError
        true
      end
    end
  end
  check.saw(gave:, files:)
end
