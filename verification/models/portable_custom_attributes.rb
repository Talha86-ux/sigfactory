# frozen_string_literal: true

# The declaration of `attribute` on a model's class, which the typed ids
# and the money contracts (contracts/gems/activerecord/typed_ids and
# money) both read: whichever of the two writes first writes it.
#
# Boundary: this file is text. It reads nothing.
module PortableCustomAttributes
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
