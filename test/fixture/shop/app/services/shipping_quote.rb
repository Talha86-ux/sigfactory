# frozen_string_literal: true

# Prices the delivery of a parcel: a plain class with each kind of parameter.
class ShippingQuote
  RATES = { "post" => 300, "courier" => 900 }.freeze

  prepend RoundedPrice

  attr_reader :carrier

  def self.cheapest(parcel, carriers = RATES.keys)
    carriers.map { new(parcel, _1) }.min_by { _1.price(zone: parcel.zone) }
  end

  def initialize(parcel, carrier = "post", express: false)
    @parcel = parcel
    @carrier = carrier
    @express = express
  end

  def price(*extras, zone:, insured: false, **surcharges, &adjust)
    base = rate(zone) + extras.sum + surcharges.values.sum + (insured ? 100 : 0)
    adjust ? adjust.call(base) : base
  end

  private

  def rate(zone) = RATES.fetch(carrier) * (zone == :abroad ? 3 : 1) * (@express ? 2 : 1)
end
