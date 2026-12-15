# frozen_string_literal: true

module PortableCustomAttributes
  # The money plan and the typed id plan look up its markers.
  OBSERVED_BY = %w[money_conformance typed_ids_conformance].freeze
  REGISTRATION = {
    "activemodel" => {
      "lib/active_model/attribute_registration.rb" => ["def attribute(name, type = nil, default: (no_default = true), **options)",
        "type = resolve_type_name(type, **options) if type.is_a?(Symbol)"]
    }
  }.freeze

  def self.signatures
    <<~RBS
      module ::ActiveModel
        module Type
          class Value
          end
        end
      end
      class ::ActiveRecord::Base
        def self.attribute: (::Symbol, ?(::Symbol | ::ActiveModel::Type::Value)?) -> void
      end
    RBS
  end
end
