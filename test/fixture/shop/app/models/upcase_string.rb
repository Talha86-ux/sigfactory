# frozen_string_literal: true

# A String type of the app's own, which config/sigfactory.rb leaves undeclared.
class UpcaseString < ActiveModel::Type::String
  def cast(value) = super&.upcase
end
