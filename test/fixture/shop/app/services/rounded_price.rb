# frozen_string_literal: true

# Rounds a quote's price to tens. The quote prepends it, so its prepended
# block runs on the quote's class.
module RoundedPrice
  extend ActiveSupport::Concern

  prepended do
    const_get(:RATES)
  end
end
