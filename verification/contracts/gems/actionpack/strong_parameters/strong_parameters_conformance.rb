# frozen_string_literal: true

# Runs each case that StrongParameters.lean prints through the gems' own
# Parameters, and a request through a controller, and stops when one
# differs from the model.

require_relative "../../../conformance"

Contracts::Conformance.run("strong_parameters") do |check|
  require "action_controller"
  require "rack/test"
  require "tempfile"
  require "date"

  Tempfile.create(["parcel", ".txt"]) do |file|
    file.write("sample")
    file.rewind
    upload = ActionDispatch::Http::UploadedFile.new(tempfile: file, filename: "parcel.txt", type: "text/plain")
    values = { "missing" => [], "nil" => [nil], "blank" => ["", "  "], "text" => ["sample"],
               "false" => [false], "true" => [true], "number" => [0, 3.5], "symbol" => [:sample],
               "date" => [Date.new(2024, 1, 1)], "time" => [Time.utc(2024, 1, 1)],
               "stream" => [StringIO.new("sample"), file],
               "upload" => [upload, Rack::Test::UploadedFile.new(file.path, "text/plain")],
               "hash" => [{ key: "value" }], "array" => [["sample"], []] }
    check.cases(values) do |key, given|
      records = key == "missing" ? [{}] : given.map { { value: _1 } }
      records.map do |record|
        params = check.observing { ActionController::Parameters.new(record) }
        returned = check.observing { params.expect(:value) }
        raise "Value changed" unless record.fetch(:value).equal?(returned)
        "present"
      rescue ActionController::ParameterMissing
        "raised"
      end
    end
  end

  check.holds("a field list keeps only the requested fields, and two keys give a list") do
    params = ActionController::Parameters.new(order: { note: "gift", extra: "red" }, item: { sku: "hat" })
    one = check.observing { params.expect(order: [:note]) }
    two = check.observing { params.expect(order: [:note], item: [:sku]) }
    one.permitted? && one.to_h == { "note" => "gift" } && two.map(&:to_h) == [one.to_h, { "sku" => "hat" }]
  end

  check.holds("permit gives Parameters whatever the values, and so does require with one key before it") do
    params = ActionController::Parameters.new(note: "gift", order: { note: "gift", count: 2 }, list: [{ note: "a" }], text: "plain")
    permitted = check.observing { params.permit(:note, :missing) }
    chained = check.observing { params.require(:order).permit(:note) }
    scalar = begin
      check.observing { params.require(:text).permit(:note) }
    rescue NoMethodError
      :raised
    end
    listed = begin
      check.observing { params.require(:list).permit(:note) }
    rescue NoMethodError
      :raised
    end
    permitted.instance_of?(ActionController::Parameters) && chained.instance_of?(ActionController::Parameters) &&
      scalar == :raised && listed == :raised
  end

  check.holds("expect with one key and a flat list gives Parameters, and any other value there raises") do
    given = { order: { note: "gift" }, list: [{ note: "a" }], text: "plain", empty: {} }
    params = ActionController::Parameters.new(given)
    one = check.observing { params.expect(order: [:note]) }
    others = %i[list text empty missing].map do |key|
      check.observing { params.expect(key => [:note]) }
      :returned
    rescue ActionController::ParameterMissing
      :raised
    end
    one.instance_of?(ActionController::Parameters) && others.all?(:raised)
  end

  check.holds("merge and reverse_merge give Parameters, permitted where the receiver was") do
    permitted = ActionController::Parameters.new(order: { note: "gift" }).require(:order).permit(:note)
    merged = check.observing { permitted.merge(edit: 1) }
    reversed = check.observing { permitted.reverse_merge(note: "plain", edit: 1) }
    merged.instance_of?(ActionController::Parameters) && reversed.instance_of?(ActionController::Parameters) &&
      merged.permitted? && reversed.permitted? && reversed[:note] == "gift"
  end

  check.holds("a hash in a list or under a key is read as Parameters") do
    items = check.observing { ActionController::Parameters.new(list: [{ id: "one" }], entry: { id: "two" }) }
    items[:list].first.is_a?(ActionController::Parameters) && items[:entry].is_a?(ActionController::Parameters)
  end
  check.holds("a key that is not there reads as nil, and presence keeps a value or gives nil") do
    check.observing { ActionController::Parameters.new({})[:unknown].nil? && false.presence.nil? && "ok".presence == "ok" }
  end

  class ParameterProbeController < ActionController::Base
    def show
      render plain: params.expect(:value).class.name
    end
  end
  query = Rack::MockRequest.env_for("/?value=12")
  json = Rack::MockRequest.env_for("/", method: "POST", input: '{"value":12}', "CONTENT_TYPE" => "application/json")
  { "a query value is a String" => [query, "String"], "a JSON number is an Integer" => [json, "Integer"] }.each do |fact, (request, expected)|
    check.holds(fact) do
      status, _, body = check.observing { ParameterProbeController.action(:show).call(request) }
      actual = body.each.to_a.join
      raise "Unexpected request result #{status}: #{actual}" unless status == 200
      actual == expected
    ensure
      body.close if body.respond_to?(:close)
    end
  end
end
