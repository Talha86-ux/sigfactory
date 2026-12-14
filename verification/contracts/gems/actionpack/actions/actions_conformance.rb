# frozen_string_literal: true

# Runs each case that Actions.lean prints through a controller of the
# bundle's own Action Pack: one before_action with all, only, or except,
# a finder that hits or misses with or without a bang, and a callback
# that renders or not. It stops when an outcome differs from the model.
# The record it finds is in a table of its own, in memory.

require_relative "../../../conformance"

Contracts::Conformance.run("actions", database: :memory) do |check|
  require "action_controller"
  require "rack/mock"

  check.table(:action_parcels) { |t| t.string :label }
  parcel = Class.new(ActiveRecord::Base) do
    self.table_name = "action_parcels"
    # A finder that raises names its model in the error.
    def self.name = "ActionParcel"
  end
  record = parcel.create!(label: "sealed")

  probe = Class.new(ActionController::Base) do
    def self.name = "DispatchProbeController"

    def show
      render plain: (@record ? "found" : "empty")
    end
    alias_method :index, :show
  end

  options = { "all" => {}, "only" => { only: :show }, "except" => { except: [:show] } }
  flags = %w[false true]
  inputs = options.keys.product(%w[show index], flags, flags, flags).to_h { [_1.join(" "), _1] }
  check.cases(inputs) do |_key, (mode, name, bang, hit, performed)|
    controller = Class.new(probe) do
      before_action :load_record, **options.fetch(mode)
      define_method(:load_record) do
        id = hit == "true" ? record.id : -1
        @record = bang == "true" ? parcel.find_by!(id:) : parcel.find_by(id:)
        head :no_content if performed == "true"
      end
      private :load_record
    end
    begin
      status, _, body = check.observing { controller.action(name).call(Rack::MockRequest.env_for("/")) }
      begin
        raise "#{mode} #{name}: status #{status}" unless [200, 204].include?(status)
        status == 204 ? "stopped" : body.each.to_a.join
      ensure
        body.close if body.respond_to?(:close)
      end
    rescue ActiveRecord::RecordNotFound
      "raised"
    end
  end
end
