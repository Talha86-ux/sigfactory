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

  def test_the_signatures_that_the_report_gives_are_accepted_and_each_change_is_refused
    assert_certificate(
      "a type taken out of both the report and the rbs" => { report: report(options: []), signatures: rbs(config_method: "", option_method: "") },
      "a type changed in the rbs alone" => { signatures: rbs(option_method: "def parcel_host: () -> ::Integer") },
      "a changed application return type in the rbs alone" => { signatures: rbs(application: "::Object") }
    ) { |**change| accepted(**change) }
  end


  # As many options as MANY, one of them with a long type.
  OPTIONS = ((1..MANY).map { { name: "option_#{_1}", type: "::String" } } + [{ name: "phase", type: LONG_TYPE }]).freeze

  def wide(last = "def phase: () -> #{LONG_TYPE}")
    methods = OPTIONS[0..-2].map { "def #{_1[:name]}: () -> #{_1[:type]}" } + [last]
    accepted(report: report(options: OPTIONS), signatures: rbs(option_method: methods.join("\n  ")))
  end

  # Lean refuses this input with a kernel type mismatch on the accepts
  # statement, not with the "is false" line that it prints for the smaller
  # inputs, so this change is held to that refusal.
  def test_many_options_are_accepted_and_a_long_type_changed_among_them_is_refused
    kernel = /\(kernel\) application type mismatch\n  id \(Eq\.refl true\)\nargument has type\n  true = true\nbut function has type\n  decide\s+\(accepts/
    assert_certificate(
      refused: kernel,
      "a long type changed among many options" => ["def phase: () -> #{LONG_TYPE.sub('"state_12"', '"state_13"')}"]
    ) { |last = "def phase: () -> #{LONG_TYPE}"| wide(last) }
  end
end
