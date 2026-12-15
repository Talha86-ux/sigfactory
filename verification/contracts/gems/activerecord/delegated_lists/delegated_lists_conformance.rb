# frozen_string_literal: true

# Only the booted application knows its model lists and inflections.
# Leave its database settings alone and never load a record.
require_relative "../../../conformance"

Contracts::Conformance.run("delegated_lists", plan: :required) do |check|
  Rails.application.eager_load!
  lists = {}
  ActiveRecord::Base.descendants.select(&:name).sort_by(&:name).each do |model|
    model.reflect_on_all_associations(:belongs_to).select(&:polymorphic?).each do |reflection|
      reader = :"#{reflection.name}_types"
      next unless model.singleton_methods(false).include?(reader)

      rows = model.public_send(reader).map { |listed| { "listed" => listed, "singular" => listed.tableize.tr("/", "_").singularize } }
      (lists[model.name] ||= []).concat(rows)
    end
  end
  check.saw(lists: lists.transform_values { |rows| rows.uniq.sort_by { _1.fetch("listed") } })
end
