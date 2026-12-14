# frozen_string_literal: true

# Runs each case the Lean model prints on a real Action Cable server, with
# the inline, async, and test adapters: a command that may stop early, a
# broadcast that may be suppressed, and a channel that may have a
# subscriber. The answer is what the command returned: the subscribers
# ("array") or nil. Where it returns the subscribers, the subscriber also
# gets the message. It loads Action Cable from the shared bundle, and no
# application.

require_relative "../../conformance"

Contracts::Conformance.run("effects", application: false) do |check|
  require "active_support/all"
  require "action_cable"
  require "timeout"

  servers = {}
  flags = %w[false true]
  inputs = %w[inline async test].product(flags, flags, flags).to_h { [_1.join(" "), _1] }
  check.cases(inputs) do |key, (adapter, early, suppressed, subscribed)|
    server = servers[adapter] ||= begin
      config = ActionCable::Server::Configuration.new
      config.logger = Logger.new(nil)
      config.cable = { "adapter" => adapter }
      ActionCable::Server::Base.new(config:)
    end
    channel = "example-#{key.tr(' ', '-')}"
    delivered = Queue.new
    callback = ->(message) { delivered << message }
    if subscribed == "true"
      ready = Queue.new
      server.pubsub.subscribe(channel, callback, -> { ready << true })
      Timeout.timeout(5) { ready.pop }
    end
    result = nil
    check.observing do
      publish = -> { server.broadcast(channel, "message") unless suppressed == "true" }
      command = -> { return if early == "true"; publish.call }
      result = command.call
    end
    if result.nil?
      "nil"
    else
      check.holds("a broadcast that returns the subscribers returns this channel's") { result == [callback] }
      check.holds("the subscriber gets the message") { Timeout.timeout(5) { delivered.pop } == '"message"' }
      "array"
    end
  end
end
