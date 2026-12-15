# frozen_string_literal: true

# Inspect the public methods on a fresh controller base in the archive
# process. Do not boot an application or send a request to the cache.

require_relative "../../../conformance"

Contracts::Conformance.run("page_caching", on: :archives, dependencies_of: %w[actionpack]) do |check|
  require "action_controller"
  require "action_controller/page_caching"

  base = ActionController::Base
  # A missing or private method must withhold the declaration too.
  parameters = {
    cache_page: base.public_methods.include?(:cache_page) ? base.public_method(:cache_page) : nil,
    directory: base.public_methods.include?(:page_cache_directory) ? base.public_method(:page_cache_directory) : nil,
    reader: base.public_method_defined?(:page_cache_directory) ? base.public_instance_method(:page_cache_directory) : nil
  }.transform_values { |method| method&.parameters&.map(&:first) }

  # The wrapper adds the last options hash. The first condition must not
  # run, and the last must see the instance that handled the request.
  require "rack/mock"
  parcel = Class.new(base) do
    self.perform_caching = true
    def self.name = "ParcelController"
    def self.caches_page(*actions)
      super(*actions, if: proc { record_condition(self); false })
    end

    def index
      @served = self
      head :ok
    end

    def cache_page(*) = raise("a false condition must not cache a page")
  end
  seen = []
  order = Class.new(parcel) do
    def self.name = "OrderController"
    define_method(:record_condition) { |receiver| seen << @served.equal?(receiver) }
    caches_page :index, if: -> { raise "the first hash is an action" }
  end
  status, _, body = check.observing { order.action("index").call(Rack::MockRequest.env_for("/")) }
  body.close if body.respond_to?(:close)
  check.saw(parameters: parameters, condition: status == 200 && seen == [true])
end
