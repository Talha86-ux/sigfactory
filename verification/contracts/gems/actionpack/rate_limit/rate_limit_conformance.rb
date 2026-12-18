# frozen_string_literal: true

# Runs rate_limiting on a controller of the locked Action Pack: the cache
# key with and without a name, counts at and above the limit, a store that
# returns nil, the default TooManyRequests, Symbol forms of by: and with:,
# and lambdas whose self is the controller. It hands the contract each key
# and outcome it saw.

require_relative "../../../conformance"

Contracts::Conformance.run("rate_limit", on: :archives, dependencies_of: %w[actionpack], plan: :required) do |check|
  require "action_controller"
  require "action_dispatch/testing/test_request"
  require "active_support/cache"

  raises = lambda do |klass, &block|
    block.call
    false
  rescue klass
    true
  end

  store = ActiveSupport::Cache::MemoryStore.new
  controller = Class.new(ActionController::Base) do
    def self.name = "SessionsController"

    def identity = "127.0.0.1"

    def busy = @busy = true
  end
  instance = controller.new
  instance.set_request!(ActionDispatch::TestRequest.create)
  instance.set_response!(ActionDispatch::Response.new)

  # Spy on the key rate_limiting builds by wrapping increment.
  seen_keys = []
  recording = Object.new
  recording.define_singleton_method(:increment) do |key, amount = 1, *rest, **kwargs|
    seen_keys << key
    store.increment(key, amount, *rest, **kwargs)
  end

  keys = check.observing do
    seen_keys.clear
    instance.send(:rate_limiting, to: 10, within: 60, by: -> { identity }, with: -> {}, store: recording, name: nil, scope: "sessions")
    unnamed = seen_keys.last
    seen_keys.clear
    instance.send(:rate_limiting, to: 10, within: 60, by: -> { identity }, with: -> {}, store: recording, name: "short-term", scope: "sessions")
    named = seen_keys.last
    [
      { "scope" => "sessions", "named" => false, "name" => "", "by" => "127.0.0.1", "key" => unnamed },
      { "scope" => "sessions", "named" => true, "name" => "short-term", "by" => "127.0.0.1", "key" => named }
    ]
  end
  check.holds("the cache key joins rate-limit, scope, optional name, and by") do
    keys == [
      { "scope" => "sessions", "named" => false, "name" => "", "by" => "127.0.0.1", "key" => "rate-limit:sessions:127.0.0.1" },
      { "scope" => "sessions", "named" => true, "name" => "short-term", "by" => "127.0.0.1",
        "key" => "rate-limit:sessions:short-term:127.0.0.1" }
    ]
  end

  limits = check.observing do
    window = ActiveSupport::Cache::MemoryStore.new
    rows = []
    3.times do |index|
      limited = false
      instance.send(:rate_limiting, to: 2, within: 60, by: -> { "client" }, with: -> { limited = true }, store: window, name: "cap", scope: "api")
      rows << { "to" => 2, "held" => true, "count" => index + 1, "limited" => limited }
    end
    empty = Object.new
    empty.define_singleton_method(:increment) { |*| nil }
    limited = false
    instance.send(:rate_limiting, to: 2, within: 60, by: -> { "client" }, with: -> { limited = true }, store: empty, name: "nil", scope: "api")
    rows << { "to" => 2, "held" => false, "count" => 0, "limited" => limited }
    rows
  end
  check.holds("a count above to runs with:, and a nil increment does not") do
    limits == [
      { "to" => 2, "held" => true, "count" => 1, "limited" => false },
      { "to" => 2, "held" => true, "count" => 2, "limited" => false },
      { "to" => 2, "held" => true, "count" => 3, "limited" => true },
      { "to" => 2, "held" => false, "count" => 0, "limited" => false }
    ]
  end

  # to: 0 makes the first increment exceed, so the default with: runs once.
  too_many = check.observing do
    raises.(ActionController::TooManyRequests) do
      instance.send(:rate_limiting, to: 0, within: 60, by: -> { "ip" }, with: -> { raise ActionController::TooManyRequests },
        store: ActiveSupport::Cache::MemoryStore.new, name: "raise", scope: "login")
    end
  end
  check.holds("the default with: raises TooManyRequests when the limit is hit") { too_many }

  by_self = false
  with_self = false
  instance.send(:rate_limiting, to: 0, within: 60, by: -> { by_self = equal?(instance); "id" },
    with: -> { with_self = equal?(instance) }, store: ActiveSupport::Cache::MemoryStore.new, name: "self", scope: "check")
  check.holds("by: and with: lambdas run with the controller as self") { by_self && with_self }

  by_symbol = check.observing do
    instance.send(:rate_limiting, to: 10, within: 60, by: :identity, with: -> {}, store: ActiveSupport::Cache::MemoryStore.new,
      name: "sym-by", scope: "check")
    true
  end
  with_symbol = check.observing do
    instance.instance_variable_set(:@busy, false)
    instance.send(:rate_limiting, to: 0, within: 60, by: -> { identity }, with: :busy,
      store: ActiveSupport::Cache::MemoryStore.new, name: "sym-with", scope: "check")
    instance.instance_variable_get(:@busy) == true
  end
  check.holds("a Symbol by: and with: are sent on the controller") { by_symbol && with_symbol }

  check.holds("rate_limit registers a before_action") do
    Class.new(ActionController::Base) do
      rate_limit to: 1, within: 60, only: :create
    end
    true
  end

  check.saw(keys:, limits:, too_many:, by_self:, with_self:, by_symbol:, with_symbol:)
end
