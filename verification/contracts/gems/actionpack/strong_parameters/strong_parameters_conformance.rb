# frozen_string_literal: true

# Runs each case that StrongParameters.lean prints through the gems' own
# Parameters, and a request through a controller, and stops when one
# differs from the model. It runs in the root of a booted application,
# as every conformance of a folder contract does.

require File.expand_path("config/environment")
require "action_controller"
require "rack/test"
require "tempfile"
require "date"

observe = defined?(RunEvidence) ? RunEvidence.method(:observing) : ->(&block) { block.call }

Tempfile.create(["parcel", ".txt"]) do |file|
  file.write("sample")
  file.rewind
  upload = ActionDispatch::Http::UploadedFile.new(tempfile: file, filename: "parcel.txt", type: "text/plain")
  inputs = { "missing" => [], "nil" => [nil], "blank" => ["", "  "], "text" => ["sample"],
             "false" => [false], "true" => [true], "number" => [0, 3.5], "symbol" => [:sample],
             "date" => [Date.new(2024, 1, 1)], "time" => [Time.utc(2024, 1, 1)],
             "stream" => [StringIO.new("sample"), file],
             "upload" => [upload, Rack::Test::UploadedFile.new(file.path, "text/plain")],
             "hash" => [{ key: "value" }], "array" => [["sample"], []] }
  seen = []
  count = 0
  ARGF.each_line do |line|
    key, expected = line.split
    values = inputs.fetch(key)
    seen << key
    records = key == "missing" ? [{}] : values.map { { value: _1 } }
    records.each do |record|
      params = observe.call { ActionController::Parameters.new(record) }
      actual = begin
        returned = observe.call { params.expect(:value) }
        raise "Value changed" unless record.fetch(:value).equal?(returned)
        "present"
      rescue ActionController::ParameterMissing
        "raised"
      end
      raise "#{key}: #{actual}" unless actual == expected
      count += 1
    end
  end
  raise unless seen.sort == inputs.keys.sort
  observe.call do
    items = ActionController::Parameters.new(list: [{ id: "one" }], entry: { id: "two" })
    raise unless items[:list].first.is_a?(ActionController::Parameters) && items[:entry].is_a?(ActionController::Parameters)
    raise unless items[:unknown].nil? && false.presence.nil? && "ok".presence == "ok"
  end
  puts "#{count} strong parameter cases matched Rails"
end

class ParameterProbeController < ActionController::Base
  def show
    render plain: params.expect(:value).class.name
  end
end

query = Rack::MockRequest.env_for("/?value=12")
json = Rack::MockRequest.env_for("/", method: "POST", input: '{"value":12}', "CONTENT_TYPE" => "application/json")
[[query, "String"], [json, "Integer"]].each do |request, expected|
  status, _, body = observe.call { ParameterProbeController.action(:show).call(request) }
  begin
    actual = body.each.to_a.join
    raise "Unexpected request result #{status}: #{actual}" unless status == 200 && actual == expected
  ensure
    body.close if body.respond_to?(:close)
  end
end
puts "The query value was a String and the JSON value was an Integer"
