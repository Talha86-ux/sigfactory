# frozen_string_literal: true

# Use an invented class without a table. Only declaration time matters,
# so no application or stored record is needed.
require_relative "../../../conformance"

Contracts::Conformance.run("store_fields", on: :archives, dependencies_of: %w[activerecord-typedstore]) do |check|
  require "active_record"
  require "activerecord-typedstore"

  seen = []
  model = Class.new(ActiveRecord::Base)
  check.observing do
    model.class_eval do
      typed_store :details do |store|
        fields = [store.string(:label), store.boolean(:wrapped, default: false), store.integer(:weight)]
        seen << [self, store, fields]
      end
    end
  end
  check.holds("one call to the block") { seen.one? }
  receiver, builder, fields = seen.fetch(0)
  check.holds("each call returns its field") do
    fields.all? { |field| field.instance_of?(ActiveRecord::TypedStore::Field) && builder.fields.fetch(field.name).equal?(field) }
  end
  check.saw(model_self: receiver.equal?(model), builder: builder.instance_of?(ActiveRecord::TypedStore::DSL),
            fields: fields.map { _1.type_sym.to_s })
end
