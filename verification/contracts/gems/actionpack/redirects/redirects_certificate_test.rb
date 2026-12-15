# frozen_string_literal: true

# Holds the certificate of the redirect contract to what it is for: Lean
# accepts the symbols and the keywords that the observed helpers and the
# locked flash types give, and refuses a symbol or a keyword that was taken
# out of the signatures, one that was changed, and one that the observation
# does not allow. Each case runs `certify` and Lean on a made-up output
# folder, so it needs `lean` and no application.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "redirects"

class RedirectsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  # The route conformance's rows of an invented parcel service: two helpers
  # that need no part, one that needs a part, and one the route contract
  # left untyped.
  HELPERS = [
    { "name" => "root_path", "required" => 0, "unresolved" => false },
    { "name" => "parcels_path", "required" => 0, "unresolved" => false },
    { "name" => "parcel_path", "required" => 1, "unresolved" => false },
    { "name" => "stamps_path", "required" => 0, "unresolved" => true },
    { "name" => "rates_path", "required" => 0, "unresolved" => false }
  ].freeze
  SYMBOLS = %w[parcels rates root].freeze
  FLASH_TYPES = %w[alert notice].freeze
  STATUS = "status: redirect_status"
  HOST = "allow_other_host: boolish"
  FLASH = "flash: ::Hash[untyped, untyped]"
  ROW = { "result" => 302, "status" => 302 }.freeze

  def keywords(flash_types)
    ["?#{STATUS}", "?#{HOST}", *flash_types.map { "?#{_1}: untyped" }, "?#{FLASH}"]
  end

  def signatures(symbols, written)
    route = symbols.empty? ? "" : "  type redirect_route = #{symbols.map { ":#{_1}" }.join(" | ")}\n"
    lines = ["(::String, #{written.join(", ")}) -> ::Integer", "(::String, redirect_options) -> ::Integer"]
    lines.push("(redirect_route, #{written.join(", ")}) -> ::Integer", "(redirect_route, redirect_options) -> ::Integer") unless symbols.empty?
    lines.push("(redirect_url, #{written.join(", ")}) -> ::Integer", "(redirect_url, redirect_options) -> ::Integer", "(**untyped) -> ::Integer")
    <<~RBS
      class ::ActionController::Base
        type redirect_status = ::Integer | ::Symbol
        type redirect_url = ::Hash[::Symbol | ::String, untyped]
        type redirect_options = { #{written.join(", ")} }
      #{route.chomp}
        def redirect_to: #{lines.join("\n                 | ")}
      end
    RBS
  end

  def accepted(symbols: SYMBOLS, flash_types: FLASH_TYPES, written: keywords(flash_types), helpers: HELPERS, row: ROW)
    report = { sources: { Contracts::Redirects::FLASH => { flash_types: } }, helpers:,
               observations: { redirects: [row], instrumented: ROW } }
    certified("redirects", report:, signatures: signatures(symbols, written))
  end

  # Lean refuses by deciding the statement false, and not by failing to
  # read the file, so each refusal says so. A statement decided in the
  # kernel (`by decide +kernel`) says it as a type mismatch of its proof.
  def refused(**options)
    taken, printed = accepted(**options)
    refute taken
    assert_match(/is false|\(kernel\) application type mismatch\n  id \(Eq\.refl true\)/, printed)
  end

  def test_the_signature_that_the_observation_gives_is_accepted
    assert_equal [true, ""], accepted
  end

  def test_a_symbol_taken_out_of_the_alias_is_refused
    refused(symbols: SYMBOLS - %w[rates])
  end

  def test_a_symbol_changed_in_the_alias_is_refused
    refused(symbols: %w[parcel rates root])
  end

  def test_a_symbol_of_a_helper_that_needs_a_part_is_refused
    refused(symbols: SYMBOLS + %w[parcel])
  end

  def test_a_symbol_of_an_untyped_helper_is_refused
    refused(symbols: SYMBOLS + %w[stamps])
  end

  def test_a_helper_that_left_the_observation_leaves_the_alias
    assert accepted(symbols: %w[parcels root], helpers: HELPERS.reject { _1["name"] == "rates_path" }).first
  end

  def test_no_symbol_is_a_destination_when_no_helper_is_observed
    assert_equal [true, ""], accepted(symbols: [], helpers: [])
    refused(symbols: SYMBOLS, helpers: [])
  end

  def test_a_flash_keyword_taken_out_of_the_signatures_is_refused
    refused(written: keywords(FLASH_TYPES - %w[alert]))
  end

  def test_a_keyword_type_changed_is_refused
    refused(written: ["?#{STATUS}", "?#{HOST}", "?alert: untyped", "?notice: ::String", "?#{FLASH}"])
    refused(written: ["?#{STATUS}", "?#{HOST}", "?alert: untyped", "?notice: untyped", "?flash: untyped"])
  end

  def test_a_keyword_that_is_not_optional_is_refused
    refused(written: ["?#{STATUS}", "?#{HOST}", "?alert: untyped", "notice: untyped", "?#{FLASH}"])
  end

  def test_a_keyword_that_the_source_does_not_add_is_refused
    refused(written: keywords(FLASH_TYPES + %w[warning]))
  end

  # A lock whose own source adds another flash type takes the keyword for it.
  def test_a_flash_type_that_the_source_adds_takes_its_keyword
    assert accepted(flash_types: FLASH_TYPES + %w[warning]).first
    refused(flash_types: FLASH_TYPES + %w[warning], written: keywords(FLASH_TYPES))
  end

  def test_a_redirect_that_returned_another_status_is_refused
    refused(row: { "result" => 302, "status" => 303 })
  end


  # As many route helpers as MANY, as an application of many resources
  # has, with a keyword whose type text is long among the written ones.
  MANY_HELPERS = (1..MANY).map { { "name" => "shelf_#{_1}s_path", "required" => 0, "unresolved" => false } }.freeze
  MANY_SYMBOLS = (1..MANY).map { "shelf_#{_1}s" }.freeze

  def test_many_helpers_are_accepted
    assert_equal [true, ""], accepted(symbols: MANY_SYMBOLS, helpers: MANY_HELPERS)
  end

  def test_a_symbol_left_out_among_many_or_a_long_keyword_type_is_refused
    refused(symbols: MANY_SYMBOLS - %w[shelf_60s], helpers: MANY_HELPERS)
    refused(symbols: MANY_SYMBOLS, helpers: MANY_HELPERS,
            written: ["?#{STATUS}", "?#{HOST}", "?alert: untyped", "?notice: #{LONG_TYPE}", "?#{FLASH}"])
  end
end
