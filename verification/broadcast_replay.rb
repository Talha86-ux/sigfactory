# frozen_string_literal: true

# Use actual Action Cable transports with synthetic caller guards.
require "active_support/all"
require "action_cable"
require "timeout"

seen = []
servers = {}
STDIN.each_line do |line|
  adapter, early, suppressed, subscribed, expected = line.split
  raise unless %w[inline async test].include?(adapter)
  seen << [adapter, early, suppressed, subscribed]
  server = servers[adapter] ||= begin
    config = ActionCable::Server::Configuration.new
    config.logger = Logger.new(nil)
    config.cable = { "adapter" => adapter }
    ActionCable::Server::Base.new(config:)
  end
  channel = "example-#{seen.size}"
  delivered = Queue.new
  callback = ->(message) { delivered << message }
  if subscribed == "true"
    ready = Queue.new
    server.pubsub.subscribe(channel, callback, -> { ready << true })
    Timeout.timeout(5) { ready.pop }
  end
  publish = -> { server.broadcast(channel, "message") unless suppressed == "true" }
  command = -> { return if early == "true"; publish.call }
  result = command.call
  if expected == "array"
    raise line unless result == [callback]
    raise line unless Timeout.timeout(5) { delivered.pop } == '"message"'
  else
    raise line unless expected == "nil" && result.nil?
  end
end
flags = %w[false true]
raise unless seen.sort == %w[inline async test].product(flags, flags, flags).sort
puts "#{seen.size} broadcast cases matched Action Cable"
