# frozen_string_literal: true

# The fixture labels point only to rows made here in memory.
require_relative "../../../conformance"

Contracts::Conformance.run("flow", database: :memory, plan: :required) do |check|
  require "active_record/fixtures"
  check.table(:sigfactory_flow_parcels) { |t| t.string :label }
  class SigfactoryFlowParcel < ActiveRecord::Base
    self.table_name = "sigfactory_flow_parcels"
  end

  class SigfactoryFlowTest < ActiveSupport::TestCase
    include ActiveRecord::TestFixtures
    fixtures :parcels

    # Supply the loaded set directly so Rails never loads the app's fixtures.
    SetOfParcels = Struct.new(:fixtures) do
      def [](label) = fixtures[label]
    end

    def load_parcels(rows)
      @fixture_cache = {}
      @loaded_fixtures = { "parcels" => SetOfParcels.new(rows.to_h do |row|
        [row.label, ActiveRecord::Fixture.new({ "id" => row.id }, SigfactoryFlowParcel)]
      end) }
    end

    def read(*labels) = parcels(*labels)
  end

  small, large = %w[small large].map { SigfactoryFlowParcel.create!(label: _1) }
  reader = SigfactoryFlowTest.new("read")
  reader.load_parcels([small, large])
  check.observing do
    [SigfactoryFlowParcel, SigfactoryFlowParcel.all].each do |scope|
      check.holds("find_by gives the matching parcel") { scope.find_by(label: "small") == small }
      check.holds("find_by! gives the matching parcel") { scope.find_by!(label: "large") == large }
      check.holds("find_by gives nil for a miss") { scope.find_by(label: "missing").nil? }
      check.holds("find_by! raises for a miss") do
        scope.find_by!(label: "missing")
        false
      rescue ActiveRecord::RecordNotFound
        true
      end
    end
    small.label = "changed"
    check.holds("reload restores the same parcel") { small.reload.equal?(small) && small.label == "small" }
    check.holds("one label gives a record") { reader.read(:small) == small && reader.read("large") == large }
    check.holds("no labels gives all records") { reader.read == [small, large] }
    check.holds("several labels give records in order") { reader.read(:large, :small) == [large, small] }
  end
end
