# frozen_string_literal: true

# What the contract writes for a made-up run, as the module it was moved
# from wrote it, which named routes it takes as symbol destinations, and
# that it writes nothing where it does not hold. The shop has no
# controller, so the shop pipeline does not hold these bytes.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "redirects"

class RedirectsTest < Minitest::Test
  include Contracts::ContractCase

BEFORE = "class ::Parcel\nend\n"
# What the module that this contract was moved from wrote for a run with
# a controller and two named routes with no required parts.
WRITTEN = <<~RBS
  class ::Parcel
  end
  class ::ActionController::Base
    type redirect_status = ::Integer | ::Symbol
    type redirect_options = { ?status: redirect_status, ?allow_other_host: boolish, ?notice: untyped, ?alert: untyped, ?flash: ::Hash[untyped, untyped] }
    type redirect_route = :root | :stamps
    def redirect_to: (::String, ?status: redirect_status, ?allow_other_host: boolish, ?notice: untyped, ?alert: untyped, ?flash: ::Hash[untyped, untyped]) -> ::Integer
                   | (::String, redirect_options) -> ::Integer
                   | (redirect_route, ?status: redirect_status, ?allow_other_host: boolish, ?notice: untyped, ?alert: untyped, ?flash: ::Hash[untyped, untyped]) -> ::Integer
                   | (redirect_route, redirect_options) -> ::Integer
  end
RBS
SEEN = { "symbols" => { "known" => true, "required" => true, "missing" => true },
         "flash" => { "notice" => true, "alert" => true, "flash" => true, "ignored" => true, "external" => true } }.freeze
ROUTES = { observation: { "paths" => [{ "name" => "root_path", "required" => [] }, { "name" => "parcel_path", "required" => ["id"] },
  { "name" => "stamps_path", "required" => [] }], "unresolved_helpers" => {} } }.freeze

# A run with a lock, in place of a lock and a cache of gem archives that
# a test does not have: the contract stands on no file, and its
# conformance ran on the same.
def on_a_lock
  Contracts::Redirects.define_singleton_method(:sources) { |*| {} }
  Contracts::Redirects.define_singleton_method(:plan) { |*| { lock: "0", sources: {} } }
  yield
ensure
  Contracts::Redirects.singleton_class.remove_method(:sources, :plan)
end

def test_a_controller_with_named_routes_gets_the_signature_the_module_wrote
  text, report = on_a_lock do
    written("redirects", text: BEFORE, report: { contracts: { strong_parameters: { sources: {} } }, routes: ROUTES },
      observations: { lock: "0", sources: {}, seen: SEEN })
  end
  assert_equal WRITTEN, text
  assert_equal [%w[root stamps], "parcel"], report.values_at(:destinations, :refused_symbol)
  assert_equal "a symbol destination is a named route with no required parts", report[:destination_rule]
end

  def observation(paths, unresolved = {})
    { observation: { "paths" => paths, "unresolved_helpers" => unresolved } }
  end

  def test_symbol_destinations_are_named_routes_with_no_required_parts
    routes = observation([
      { "name" => "root_path", "required" => [] },
      { "name" => "parcel_path", "required" => ["id"] },
      { "name" => "stamps_path", "required" => [] }
    ], { "rates_path" => "path segment constraint" })
    assert_equal %w[root stamps], Contracts::Redirects.symbol_destinations(routes)
    assert_equal "parcel", Contracts::Redirects.refused_symbol(routes, %w[root stamps])
  end

  def test_an_untyped_route_is_not_a_symbol_destination
    routes = observation([{ "name" => "rates_path", "required" => [] }], { "rates_path" => "path segment constraint" })
    assert_empty Contracts::Redirects.symbol_destinations(routes)
    assert_nil Contracts::Redirects.refused_symbol(routes, [])
  end

  def test_the_helpers_keep_the_number_of_parts_and_whether_they_are_typed
    routes = observation([{ "name" => "parcel_path", "required" => ["id"] }, { "name" => "rates_path", "required" => [] }],
      { "rates_path" => "path segment constraint" })
    assert_equal [{ name: "parcel_path", required: 1, unresolved: false }, { name: "rates_path", required: 0, unresolved: true }],
      Contracts::Redirects.helpers(routes)
  end

  def test_the_flash_types_are_read_from_one_call_of_plain_symbols
    assert_equal %w[alert notice], Contracts::Redirects.flash_types("    add_flash_types(:alert, :notice)\n")
    assert_nil Contracts::Redirects.flash_types("    add_flash_types(*types)\n")
    assert_nil Contracts::Redirects.flash_types("add_flash_types(:alert)\nadd_flash_types(:notice)\n")
  end

  def test_no_controller_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no matching controller sources" }],
      written("redirects", text: BEFORE, report: { contracts: { strong_parameters: {} } })
  end

  def test_a_file_that_adds_flash_types_leaves_the_signatures_as_they_are
    files = { "app/controllers/stamps_controller.rb" => "class StampsController < ApplicationController\n  add_flash_types :warning\nend\n" }
    assert_equal [BEFORE, { unresolved: "a file of the application calls add_flash_types" }],
      written("redirects", text: BEFORE, files:, report: { contracts: { strong_parameters: { sources: {} } } })
  end
end
