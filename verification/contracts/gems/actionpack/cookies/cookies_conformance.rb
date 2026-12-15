# frozen_string_literal: true

# Reads cookies through a request of the booted application: the parsed
# header, the jar of a controller, a raw write before and after the wire,
# what the signed and encrypted jars decode, and what each and delete
# give on a jar. It hands the contract the kinds of values and the
# classes of the jars it saw.

require_relative "../../../conformance"

Contracts::Conformance.run("cookies", plan: :required) do |check|
  require "action_controller"

  request = lambda do |header|
    env = Rack::MockRequest.env_for("/", "HTTP_COOKIE" => header)
    ActionDispatch::Request.new(Rails.application.env_config.merge(env))
  end

  seen = check.observing do
    incoming = request.("plain=hello%20world; flag")
    controller = ActionController::Base.new
    controller.set_request!(incoming)
    jar = controller.send(:cookies)
    check.holds("a controller's cookies are the request's jar") { jar.equal?(incoming.cookie_jar) }
    initial = [incoming.cookies["plain"], incoming.cookies["flag"], jar[:absent]]
    check.holds("the header gives a string, and nil for an entry with no value") { initial == ["hello world", nil, nil] }
    jar[:plain] = 42
    in_memory = jar[:plain]
    after_wire = request.(jar.to_header).cookie_jar[:plain]
    check.holds("a raw write keeps its value in the request and is a string after the wire") do
      in_memory == 42 && after_wire == "42" && incoming.cookies["plain"] == "hello world"
    end

    jar.permanent.signed[:signed] = false
    jar.signed[:number] = 42
    jar.encrypted[:encrypted] = ["ready", 42]
    decoded = request.(jar.to_header).cookie_jar
    check.holds("a signed jar decodes false and an integer") { decoded.signed[:signed].equal?(false) && decoded.signed[:number] == 42 }
    check.holds("an encrypted jar decodes an array") { decoded.encrypted[:encrypted] == ["ready", 42] }
    broken = request.("signed=invalid; encrypted=invalid").cookie_jar
    check.holds("an invalid signed or encrypted value reads as nil") { broken.signed[:signed].nil? && broken.encrypted[:encrypted].nil? }
    walking = request.("one=1; two=2").cookie_jar
    pairs = []
    walked = walking.each { |name, value| pairs << [name, value] }
    check.holds("each yields each name as a string with its value and gives a hash") { pairs == [%w[one 1], %w[two 2]] && walked.instance_of?(Hash) }
    deleted = [walking.delete(:one), walking.delete(:absent)]
    check.holds("delete gives the value it removed, and nil for a name the jar lacks") { deleted == ["1", nil] && !walking.key?("one") }
    { initial:, in_memory:, after_wire:, signed_false: decoded.signed[:signed], signed_integer: decoded.signed[:number],
      encrypted: decoded.encrypted[:encrypted], invalid: [broken.signed[:signed], broken.encrypted[:encrypted]],
      jars: [jar, jar.permanent, jar.signed, jar.encrypted, jar.permanent.signed].map { _1.class.name },
      walked: [pairs, walked.class.name], deleted: }
  end
  check.saw(**seen)
end
