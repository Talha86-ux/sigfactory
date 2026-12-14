# frozen_string_literal: true

# Holds the certificate of the application surface contract to what it is for:
# Lean accepts the signatures that the report gives, and refuses one where a
# type is taken out of both the report and the RBS, or changed in the RBS
# alone. Each case runs the writer and Lean on a made-up output folder, so it
# needs `lean` and no application.

require "minitest/autorun"
require "json"
require "open3"
require "rbconfig"
require "tmpdir"

class ApplicationCertificatesTest < Minitest::Test
  def self.model
    @model ||= begin
      build = Dir.mktmpdir
      Minitest.after_run { FileUtils.remove_entry(build) }
      lean = File.expand_path("../lean/ApplicationSurface.lean", __dir__)
      output, status = Open3.capture2e("lean", "-o", File.join(build, "ApplicationSurface.olean"), lean)
      raise "ApplicationSurface.lean does not build:\n#{output}" unless status.success?
      build
    end
  end

  def default_report(options: [{ name: "parcel_host", type: "::String" }], paths: [])
    {
      files: {},
      application_surface: {
        observation: {
          before_boot: true,
          after_boot: true,
          route_module: true,
          dynamic_option: true
        },
        config_hashes: {
          "config/application.rb" => "a" * 64,
          "config/environment.rb" => "b" * 64
        },
        paths: paths,
        options: options,
        included_routes: [],
        forwarders: []
      }
    }
  end

  def default_rbs(
    application: "::Rails::Application",
    config_method: "def config: () -> ::Rails::_ApplicationConfig",
    option_method: "def parcel_host: () -> ::String"
  )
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

  def certified(report: default_report, rbs: default_rbs)
    Dir.mktmpdir do |output|
      File.write(File.join(output, "portable.json"), JSON.generate(report))
      File.write(File.join(output, "application_surface.rbs"), rbs)
      written, status = Open3.capture2e(RbConfig.ruby, File.join(__dir__, "application_certificates.rb"), output)
      raise "the writer failed:\n#{written}" unless status.success?
      printed, status = Open3.capture2e({ "LEAN_PATH" => self.class.model }, "lean", File.join(output, "ApplicationSurfaceChecks.lean"))
      [status.success?, printed]
    end
  end

  def test_the_signatures_that_the_report_gives_are_accepted
    assert_equal [true, ""], certified
  end

  def test_a_type_taken_out_of_both_the_report_and_the_rbs_is_refused
    accepted, printed = certified(
      report: default_report(options: []),
      rbs: default_rbs(config_method: "", option_method: "")
    )
    refute accepted
    assert_includes printed, "is false"
  end

  def test_a_type_changed_in_the_rbs_alone_is_refused
    accepted, printed = certified(rbs: default_rbs(option_method: "def parcel_host: () -> ::Integer"))
    refute accepted
    assert_includes printed, "is false"
  end

  def test_a_changed_application_return_type_in_the_rbs_alone_is_refused
    accepted, printed = certified(rbs: default_rbs(application: "::Object"))
    refute accepted
    assert_includes printed, "is false"
  end
end
