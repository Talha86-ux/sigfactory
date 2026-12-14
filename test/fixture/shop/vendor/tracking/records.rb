# frozen_string_literal: true

# The tracking library's models. Each has a table in the app's database,
# and one method the library wrote itself.
module Tracking
  class Record < ActiveRecord::Base
    self.abstract_class = true
  end

  # A parcel on its way, with every place it was scanned at.
  class Shipment < Record
    self.table_name = "tracking_shipments"

    has_many :scans, class_name: "Tracking::Scan"

    def delivered? = scans.exists?(place: "door")
  end

  class Scan < Record
    self.table_name = "tracking_scans"

    belongs_to :shipment, class_name: "Tracking::Shipment"
  end
end
