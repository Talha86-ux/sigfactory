# frozen_string_literal: true

# Holds the certificate of the redirect contract to what it is for: Lean
# accepts the symbols and the keywords that the observed helpers and the
# locked flash types give, and refuses a symbol or a keyword that was taken
# out of both the report and the RBS, one that was changed in the RBS alone,
# and one that the observation does not allow. Each case runs the writer and
# Lean on a made-up output folder, so it needs `lean` and no application.

require "minitest/autorun"
require "json"
require "open3"
require "rbconfig"
require "tmpdir"
require "fileutils"

class RedirectCertificatesTest < Minitest::Test
  # The route conformance's rows of an invented parcel service: two helpers
  # that need no part, one that needs a part, and one the contract left untyped.
  PATHS = [
    { "name" => "root_path", "required" => [] },
    { "name" => "parcels_path", "required" => [] },
    { "name" => "parcel_path", "required" => ["id"] },
    { "name" => "stamps_path", "required" => [] },
    { "name" => "rates_path", "required" => [] }
  ].freeze
  UNRESOLVED = { "stamps_path" => "path segment constraint" }.freeze
  SYMBOLS = %w[parcels rates root].freeze
  FLASH_TYPES = %w[alert notice].freeze
  STATUS = "status: redirect_status"
  HOST = "allow_other_host: boolish"
  FLASH = "flash: ::Hash[untyped, untyped]"

  def self.model
    @model ||= begin
      build = Dir.mktmpdir
      Minitest.after_run { FileUtils.remove_entry(build) }
      output, status = Open3.capture2e("lean", "-o", File.join(build, "Redirect.olean"), "Redirect.lean", chdir: File.expand_path("../lean", __dir__))
      raise "Redirect.lean does not build:\n#{output}" unless status.success?
      build
    end
  end

  def keywords(flash_types)
    ["?#{STATUS}", "?#{HOST}", *flash_types.map { "?#{_1}: untyped" }, "?#{FLASH}"]
  end

  def observations(flash_types)
    row = { "result" => 302, "status" => 302, "confirmations" => [true, true, true], "double_render" => true, "default_assertion" => true }
    { "sources" => { "lib/action_controller/metal/flash.rb" => { "flash_types" => flash_types } },
      "symbols" => { "known" => true, "required" => true, "missing" => true },
      "flash" => { "notice" => true, "alert" => true, "flash" => true, "ignored" => true, "external" => true },
      "redirects" => [row], "instrumented" => row }
  end

  # Whether Lean accepts the certificate that the writer gives for a report
  # and an RBS file with these lists, with what Lean printed. `listed` is the
  # report's own list of symbols, which the writer does not read.
  def certified(symbols: SYMBOLS, listed: symbols, flash_types: FLASH_TYPES, written: keywords(flash_types), paths: PATHS, unresolved: UNRESOLVED)
    Dir.mktmpdir do |output|
      report = { controller: true, integration: false, destinations: listed, observations: observations(flash_types) }
      routes = { observation: { paths:, unresolved_helpers: unresolved } }
      File.write(File.join(output, "portable.json"), JSON.generate({ redirects: report, routes: }))
      route = symbols.empty? ? "" : "  type redirect_route = #{symbols.map { ":#{_1}" }.join(" | ")}\n"
      overload = "(::String, #{written.join(", ")}) -> ::Integer"
      options = "(::String, redirect_options) -> ::Integer"
      if symbols.empty?
        methods = "#{overload}\n                 | #{options}"
      else
        methods = "#{overload}\n                 | #{options}\n                 | (redirect_route, #{written.join(", ")}) -> ::Integer\n                 | (redirect_route, redirect_options) -> ::Integer"
      end
      File.write(File.join(output, "redirects.rbs"), <<~RBS)
        class ::ActionController::Base
          type redirect_status = ::Integer | ::Symbol
          type redirect_options = { #{written.join(", ")} }
        #{route.chomp}
          def redirect_to: #{methods}
        end
      RBS
      written_by_writer, status = Open3.capture2e(RbConfig.ruby, File.join(__dir__, "redirect_certificates.rb"), output)
      raise "the writer failed:\n#{written_by_writer}" unless status.success?
      printed, status = Open3.capture2e({ "LEAN_PATH" => self.class.model }, "lean", File.join(output, "RedirectChecks.lean"))
      [status.success?, printed]
    end
  end

  # Lean refuses by deciding the statement false, and not by failing to read
  # the file, so each refusal says so.
  def refused(**options)
    accepted, printed = certified(**options)
    refute accepted
    assert_includes printed, "is false"
  end

  def test_the_signature_that_the_observation_gives_is_accepted
    assert_equal [true, ""], certified
  end

  # The generator keeps `destinations` and writes the alias from one rule, so
  # a symbol it drops is gone from both. The rows are the conformance's.
  def test_a_symbol_taken_out_of_the_report_and_the_alias_is_refused
    refused(symbols: SYMBOLS - %w[rates])
  end

  def test_a_symbol_changed_in_the_alias_alone_is_refused
    refused(symbols: %w[parcel rates root], listed: SYMBOLS)
  end

  def test_a_symbol_of_a_helper_that_needs_a_part_is_refused
    refused(symbols: SYMBOLS + %w[parcel])
  end

  def test_a_symbol_of_an_untyped_helper_is_refused
    refused(symbols: SYMBOLS + %w[stamps])
  end

  def test_a_helper_that_left_the_observation_leaves_the_alias
    assert certified(symbols: %w[parcels root], paths: PATHS.reject { _1["name"] == "rates_path" }).first
  end

  def test_no_symbol_is_a_destination_when_no_helper_is_observed
    assert_equal [true, ""], certified(symbols: [], paths: [], unresolved: {})
    refused(symbols: SYMBOLS, paths: [], unresolved: {})
  end

  def test_a_flash_keyword_taken_out_of_the_report_and_the_rbs_is_refused
    refused(written: keywords(FLASH_TYPES - %w[alert]))
  end

  def test_a_keyword_type_changed_in_the_rbs_alone_is_refused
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
    assert certified(flash_types: FLASH_TYPES + %w[warning]).first
    refused(flash_types: FLASH_TYPES + %w[warning], written: keywords(FLASH_TYPES))
  end
end
