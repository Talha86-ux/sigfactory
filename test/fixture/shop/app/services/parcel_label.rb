# frozen_string_literal: true

# The label on a parcel, numbered by a library with no signature. Its prefix
# is a private constant, which Ruby does not list to Reflect.
class ParcelLabel
  include Tracking

  PREFIX = "PCL"
  private_constant :PREFIX

  def text = tracking_number(PREFIX)

  def page = Tracking::Page.url_for(text)

  # The library extends every model, so a model answers its lookup.
  def self.order_of(number) = Order.tracked(number)

  # The library adds to Ruby's own classes too: a String, an Integer, and
  # Time answer what it added.
  def self.number?(text) = String(text).tracking_number? && String(text).begins_with?(PREFIX)

  def self.limit = 20.kilograms

  def self.pickup = Time.next_pickup
end
