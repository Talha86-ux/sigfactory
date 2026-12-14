# frozen_string_literal: true

# What the shop reads of the tracking library's own models: a column, an
# association, and a method the library wrote. No signature declares the
# models, and their tables are in the shop's database.
class DeliveryStatus
  def self.carrier_of(number) = Tracking::Shipment.find_by!(number: number).carrier

  def self.places_of(number) = Tracking::Shipment.find_by!(number: number).scans.map(&:place)

  def self.delivered?(number) = Tracking::Shipment.find_by!(number: number).delivered?

  def self.last_seen(number) = Tracking::Scan.where(shipment: Tracking::Shipment.find_by!(number: number)).order(:scanned_at).last&.scanned_at
end
