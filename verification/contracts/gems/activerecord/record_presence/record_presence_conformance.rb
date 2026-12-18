# frozen_string_literal: true

require_relative "../../../conformance"

Contracts::Conformance.run("record_presence", application: false, plan: :required) do |check|
  require "active_record"
  record = ActiveRecord::Base.allocate
  methods = %i[present? blank?].map { record.public_method(_1) }
  check.holds("both methods come from ActiveRecord::Core and take no arguments") do
    methods.all? { _1.owner == ActiveRecord::Core && _1.parameters.empty? }
  end
  root = Gem.loaded_specs.fetch("activerecord").full_gem_path
  files = methods.map { _1.source_location&.first&.delete_prefix("#{root}/") }
  gave = check.observing { [record.present?, record.blank?] }
  check.saw(gave:, files:)
end
