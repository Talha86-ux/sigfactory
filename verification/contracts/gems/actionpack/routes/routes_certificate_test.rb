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
    "class ::ApplicationController\n" + helpers.map { "  def #{_1.fetch('name')}: #{PortableRoutes.overloads(_1).join("\n    | ")}\n" }.join + "end\n"
  end

  def certify(paths: [PARCEL, ROOT], helpers: [PARCEL, ROOT], text: signatures(helpers))
    report = { observation: { rows: ROWS, paths: }, roots: ["ApplicationController"], helpers: }
    certified("routes", report:, signatures: text)
  end

  def test_the_derived_helpers_and_their_written_overloads_are_accepted
    accepted, printed = certify
    assert accepted, printed
  end

  def test_an_observation_that_the_rows_do_not_give_is_refused
    refute certify(paths: [PARCEL.merge("required" => []), ROOT]).first
    refute certify(paths: [ROOT]).first
  end

  def test_a_changed_overload_is_refused
    format_dropped = signatures([PARCEL, ROOT]).sub(/\n    \| \(format: \(::String \| ::Symbol\)\?, \?anchor: ::String\?\) -> ::String/, "")
    refute_equal signatures([PARCEL, ROOT]), format_dropped
    refute certify(text: format_dropped).first
    # A helper written with no path key for a route that needs one.
    refute certify(helpers: [PARCEL, ROOT], text: signatures([PARCEL.merge("required" => []), ROOT])).first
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

  def test_many_helpers_are_accepted
    accepted, printed = wide
    assert accepted, printed
  end

  def test_a_changed_overload_among_many_is_refused
    text = signatures(WIDE)
    last = text.index("def shelf60_path")
    format_dropped = text[0...last] + text[last..].sub(/\n    \| \(\(::String \| ::Integer \| ::ActionDispatch::Routing::_PathParameter\), format: [^\n]*/, "")
    refute_equal text, format_dropped
    refute wide(text: format_dropped).first
    refute wide(text: signatures(WIDE[0..-2] + [WIDE.last.merge("required" => [])])).first
  end
end
