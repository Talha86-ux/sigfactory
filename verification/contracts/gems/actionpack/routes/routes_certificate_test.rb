# frozen_string_literal: true

# Holds the certificate of the routes contract to what it is for: Lean
# accepts the helpers that the rows derive and the overloads that the
# contract writes for them, and refuses an observation that is not what
# the rows give and a helper whose overloads were changed. Each case runs
# `certify` and Lean on a made-up output folder, so it needs `lean` and
# no application.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "routes"

class RoutesCertificateTest < Minitest::Test
  include Contracts::ContractCase

  ROWS = JSON.parse(JSON.generate(RoutePlan.scan(<<~RUBY)))
    Rails.application.routes.draw do
      root "parcels#index"
      resources :parcels, only: [:show]
    end
  RUBY
  PARCEL = { "name" => "parcel_path", "required" => ["id"], "format_segment" => true, "query_keys" => ["q"] }.freeze
  ROOT = { "name" => "root_path", "required" => [], "format_segment" => false, "query_keys" => [] }.freeze

  def signatures(helpers)
    "class ::ApplicationController\n" + helpers.map { "  def #{_1.fetch('name')}: #{RouteShapes.overloads(_1).join("\n    | ")}\n" }.join + "end\n"
  end

  def certify(paths: [PARCEL, ROOT], helpers: [PARCEL, ROOT], text: signatures(helpers))
    report = { observation: { rows: ROWS, paths: }, roots: ["ApplicationController"], helpers: }
    certified("routes", report:, signatures: text)
  end

  def test_the_derived_helpers_and_their_written_overloads_are_accepted_and_each_change_is_refused
    written = signatures([PARCEL, ROOT])
    format_dropped = written.sub(/\n    \| \(format: \(::String \| ::Symbol\)\?, \?anchor: ::String\?\) -> ::String/, "")
    refute_equal written, format_dropped
    assert_certificate(
      "a changed overload: the one with format taken away" => { text: format_dropped },
      # A helper written with no path key for a route that needs one.
      "a changed overload: no path key" => { text: signatures([PARCEL.merge("required" => []), ROOT]) }
    ) { |**change| certify(**change) }
  end

  # The statement that the rules derive the observed helpers is decided in
  # the kernel. When it is false, Lean says so as a `decide` that it could
  # not reduce on the rules' names, which the elaborator does not build.
  ROWS_REFUSED = /error: Tactic `decide` failed to reduce\n  @decide\n    \(sameCases \(List\.map helperKey \(\[\("root_path", \[\], false\)\] \+\+ plural "parcels" \["show"\]\)\)/

  def test_an_observation_that_the_rows_do_not_give_is_refused
    assert_certificate(
      refused: ROWS_REFUSED,
      "an observation that the rows do not give: a key taken away" => { paths: [PARCEL.merge("required" => []), ROOT] },
      "an observation that the rows do not give: a helper taken away" => { paths: [ROOT] }
    ) { |**change| certify(**change) }
  end


  # An application of as many resources as MANY.
  NAMES = (1..MANY).map { "shelf#{_1}" }.freeze
  WIDE_ROWS = JSON.parse(JSON.generate(RoutePlan.scan(<<~RUBY)))
    Rails.application.routes.draw do
      root "parcels#index"
    #{NAMES.map { "  resources :#{_1}s, only: [:show]" }.join("\n")}
    end
  RUBY
  WIDE = ([ROOT] + NAMES.map { PARCEL.merge("name" => "#{_1}_path") }).freeze

  def wide(helpers: WIDE, text: signatures(helpers))
    report = { observation: { rows: WIDE_ROWS, paths: WIDE }, roots: ["ApplicationController"], helpers: }
    certified("routes", report:, signatures: text)
  end

  def test_many_helpers_are_accepted_and_each_change_among_them_is_refused
    text = signatures(WIDE)
    last = text.index("def shelf60_path")
    format_dropped = text[0...last] + text[last..].sub(/\n    \| \(\(::String \| ::Integer \| ::ActionDispatch::Routing::_PathParameter\), format: [^\n]*/, "")
    refute_equal text, format_dropped
    assert_certificate(
      "a changed overload among many: the one with format taken away" => { text: format_dropped },
      "a changed overload among many: no path key" => { text: signatures(WIDE[0..-2] + [WIDE.last.merge("required" => [])]) }
    ) { |**change| wide(**change) }
  end
end
