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

  def test_the_signature_that_the_observation_gives_is_accepted_and_each_change_is_refused
    assert_certificate(
      "a symbol taken out of the alias" => { symbols: SYMBOLS - %w[rates] },
      "a symbol changed in the alias" => { symbols: %w[parcel rates root] },
      "a symbol of a helper that needs a part" => { symbols: SYMBOLS + %w[parcel] },
      "a symbol of an untyped helper" => { symbols: SYMBOLS + %w[stamps] },
      "a symbol when no helper is observed" => { symbols: SYMBOLS, helpers: [] },
      "a flash keyword taken out of the signatures" => { written: keywords(FLASH_TYPES - %w[alert]) },
      "a keyword type changed: notice" => { written: ["?#{STATUS}", "?#{HOST}", "?alert: untyped", "?notice: ::String", "?#{FLASH}"] },
      "a keyword type changed: flash" => { written: ["?#{STATUS}", "?#{HOST}", "?alert: untyped", "?notice: untyped", "?flash: untyped"] },
      "a keyword that is not optional" => { written: ["?#{STATUS}", "?#{HOST}", "?alert: untyped", "notice: untyped", "?#{FLASH}"] },
      "a keyword that the source does not add" => { written: keywords(FLASH_TYPES + %w[warning]) },
      "a flash type that the source adds without its keyword" => { flash_types: FLASH_TYPES + %w[warning], written: keywords(FLASH_TYPES) },
      "a redirect that returned another status" => { row: { "result" => 302, "status" => 303 } }
    ) { |**change| accepted(**change) }
  end

  def test_a_helper_that_left_the_observation_leaves_the_alias
    assert accepted(symbols: %w[parcels root], helpers: HELPERS.reject { _1["name"] == "rates_path" }).first
  end

  def test_no_symbol_is_a_destination_when_no_helper_is_observed
    assert_equal [true, ""], accepted(symbols: [], helpers: [])
  end

  # A lock whose own source adds another flash type takes the keyword for it.
  def test_a_flash_type_that_the_source_adds_takes_its_keyword
    assert accepted(flash_types: FLASH_TYPES + %w[warning]).first
  end


  # As many route helpers as MANY, as an application of many resources
  # has, with a keyword whose type text is long among the written ones.
  MANY_HELPERS = (1..MANY).map { { "name" => "shelf_#{_1}s_path", "required" => 0, "unresolved" => false } }.freeze
  MANY_SYMBOLS = (1..MANY).map { "shelf_#{_1}s" }.freeze

  def many(**change) = accepted(**{ symbols: MANY_SYMBOLS, helpers: MANY_HELPERS }.merge(change))

  def test_many_helpers_are_accepted_and_a_symbol_left_out_among_them_is_refused
    assert_certificate(
      "a symbol left out among many" => { symbols: MANY_SYMBOLS - %w[shelf_60s] }
    ) { |**change| many(**change) }
  end

  # The keywords are decided in the kernel (`by decide +kernel`). For a
  # long type text the elaborator does not say that the statement is false,
  # and the kernel refuses it as a type mismatch of its proof.
  KERNEL_REFUSED = /\(kernel\) application type mismatch\n  id \(Eq\.refl true\)\nargument has type\n  true = true\nbut function has type\n  decide\n        \(acceptsKeywords \["alert", "notice"\]/

  def test_a_long_keyword_type_among_many_helpers_is_refused
    assert_certificate(
      refused: KERNEL_REFUSED,
      "a long keyword type among many" => { written: ["?#{STATUS}", "?#{HOST}", "?alert: untyped", "?notice: #{LONG_TYPE}", "?#{FLASH}"] }
    ) { |**change| many(**change) }
  end
end
