# frozen_string_literal: true

# Holds the certificate of the application surface contract to what it is
# for: Lean accepts the signatures that the report gives, and refuses one
# where a type is taken out of both the report and the RBS, or changed in
# the RBS alone. Each case runs `certify` and Lean on a made-up output
# folder, so it needs `lean` and no application.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "application_surface"

class ApplicationSurfaceCertificateTest < Minitest::Test
  include Contracts::ContractCase

  def report(options: [{ name: "parcel_host", type: "::String" }], paths: [])
    {
      config_hashes: { "config/application.rb" => "a" * 64, "config/environment.rb" => "b" * 64 },
      paths:, options:, included_routes: [], forwarders: []
    }
  end

  def rbs(application: "::Rails::Application", config_method: "def config: () -> ::Rails::_ApplicationConfig",
    option_method: "def parcel_host: () -> ::String")
    <<~RBS
      module ::Rails
        def self.application: () -> #{application}
      end
      class ::Rails::Application
        #{config_method}
      end
      interface ::Rails::_ApplicationConfig
        #{option_method}
      end
    RBS
  end

  def accepted(report: self.report, signatures: rbs) = certified("application_surface", report:, signatures:)

  def test_the_signatures_that_the_report_gives_are_accepted
    assert_equal [true, ""], accepted
  end

  def test_a_type_taken_out_of_both_the_report_and_the_rbs_is_refused
    taken, printed = accepted(report: report(options: []), signatures: rbs(config_method: "", option_method: ""))
    refute taken
    assert_includes printed, "is false"
  end

  def test_a_type_changed_in_the_rbs_alone_is_refused
    taken, printed = accepted(signatures: rbs(option_method: "def parcel_host: () -> ::Integer"))
    refute taken
    assert_includes printed, "is false"
  end

  def test_a_changed_application_return_type_in_the_rbs_alone_is_refused
    taken, printed = accepted(signatures: rbs(application: "::Object"))
    refute taken
    assert_includes printed, "is false"
  end


  # As many options as MANY, one of them with a long type.
  OPTIONS = ((1..MANY).map { { name: "option_#{_1}", type: "::String" } } + [{ name: "phase", type: LONG_TYPE }]).freeze

  def wide(last = "def phase: () -> #{LONG_TYPE}")
    methods = OPTIONS[0..-2].map { "def #{_1[:name]}: () -> #{_1[:type]}" } + [last]
    accepted(report: report(options: OPTIONS), signatures: rbs(option_method: methods.join("\n  ")))
  end

  def test_many_options_are_accepted
    assert_equal [true, ""], wide
  end

  def test_a_long_type_changed_among_many_options_is_refused
    refute wide("def phase: () -> #{LONG_TYPE.sub('"state_12"', '"state_13"')}").first
  end
end
