# frozen_string_literal: true

# What the contract writes on a made-up parcel model: the keyword sets
# its update calls use, with DateTime in a datetime column only where the
# conformance saw it written; and nothing when no conformance ran.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "updates"
# The probe measures the uses with the checker of the pipeline.
require_relative "../../../../application/portable"

class UpdatesTest < Minitest::Test
  include Contracts::ContractCase

  FILES = {
    "app/models/parcel.rb" => "class Parcel < ApplicationRecord\nend\n",
    "app/controllers/parcels_controller.rb" => <<~RUBY
      class ParcelsController
        def seal(parcel) = parcel.update!(label: "sealed", sealed_at: Time.current)
        def rename(parcel) = parcel.update(label: "renamed")
      end
    RUBY
  }.freeze

  MODELS = [{
    owner: "Parcel", path: "app/models/parcel.rb", blocked: [],
    columns: [{ name: "label", type: "::String?", required: true },
              { name: "sealed_at", type: "::ActiveSupport::TimeWithZone?", kind: :datetime, codec: :datetime, required: false }]
  }].freeze

  def written_for(datetime) = written("updates", text: "class ::Parcel\nend\n", files: FILES, report: { models: MODELS }, sources: {}, seen: { datetime_write: datetime })

  def test_each_keyword_set_with_datetime_where_the_conformance_saw_it
    text, report = written_for(true)
    assert_equal <<~RBS, text
      class ::Parcel
      end
      class ::ActiveSupport::TimeWithZone
      end
      class ::Time
        def self.current: () -> (::Time | ::ActiveSupport::TimeWithZone)
      end
      class ::Date
      end
      class ::DateTime < ::Date
      end
      class ::Parcel
        def update!: (label: ::String, sealed_at: (::Time | ::ActiveSupport::TimeWithZone | ::DateTime)?) -> true?
        def update: (label: ::String) -> bool?
      end
    RBS
    assert_equal %w[update! update], report.fetch(:signatures).map { _1[:name] }
    assert report[:written]
    # The models stage declares the module in a run.
    assert_equal 2, Contracts::Updates.probe("module ::ActiveSupport\nend\n" + text, report)
  end

  def test_a_false_fact_leaves_datetime_out
    text, = written_for(false)
    refute_includes text, "DateTime"
    assert_includes text, "def update!: (label: ::String, sealed_at: (::Time | ::ActiveSupport::TimeWithZone)?) -> true?"
  end

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal ["class ::Parcel\nend\n", { unresolved: "no conformance ran" }],
      written("updates", text: "class ::Parcel\nend\n", files: FILES, report: { models: MODELS })
  end
end
