# frozen_string_literal: true

# Holds the certificate of the cookie writer contract to what it is for:
# Lean accepts the return type that the conformance's class gives, and
# refuses one that lost the string, also when the report lost the same
# class, and one that the RBS changed alone. Each case runs the writer and
# Lean on a made-up output folder, so it needs `lean` and no application.

require "minitest/autorun"
require "json"
require "open3"
require "rbconfig"
require "tmpdir"

class CookieWriterCertificatesTest < Minitest::Test
  LENGTHS = [{ "bytes" => 16, "length" => 32 }].freeze

  def self.model
    @model ||= begin
      build = Dir.mktmpdir
      Minitest.after_run { FileUtils.remove_entry(build) }
      output, status = Open3.capture2e("lean", "-o", File.join(build, "CookieWriter.olean"),
        File.join(__dir__, "../lean/CookieWriter.lean"))
      raise "CookieWriter.lean does not build:\n#{output}" unless status.success?
      build
    end
  end

  # Whether Lean accepts the certificate that the writer gives for a report
  # and an RBS file with this class and return type, with what Lean printed.
  def certified(observed: "String", written: "::String")
    Dir.mktmpdir do |output|
      report = { "cookie_writers" => { "hex" => { "fresh_class" => observed, "legacy_class" => "Integer", "lengths" => LENGTHS } } }
      File.write(File.join(output, "portable.json"), JSON.generate(report))
      File.write(File.join(output, "formatter.rbs"), <<~RBS)
        module ::SecureRandom
          def self.hex: (?::Integer?) -> #{written}
        end
      RBS
      printed, status = Open3.capture2e(RbConfig.ruby, File.join(__dir__, "cookie_writer_certificates.rb"), output)
      raise "the writer failed:\n#{printed}" unless status.success?
      checked, status = Open3.capture2e({ "LEAN_PATH" => self.class.model }, "lean", File.join(output, "CookieWriterChecks.lean"))
      [status.success?, checked]
    end
  end

  def test_a_parcel_stamp_written_as_a_string_is_accepted
    assert_equal [true, ""], certified
  end

  # The generator writes the return type from one constant, and the report
  # keeps the class the conformance saw. Dropping the string from both
  # still leaves the checker's demand for that string, so Lean refuses.
  def test_a_stamp_taken_out_of_the_parcel_report_and_the_signature_is_refused
    accepted, printed = certified(observed: "Integer", written: "::Integer")
    refute accepted
    assert_includes printed, "is false"
  end

  def test_a_stamp_changed_on_the_signature_alone_is_refused
    refute certified(written: "::Integer").first
  end
end
