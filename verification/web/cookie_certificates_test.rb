# frozen_string_literal: true

# Holds the certificate of the cookie contract to what it is for: Lean accepts
# the signatures that the conformance observations give, and refuses one where
# a type is taken out of both the report and the RBS, or changed in the RBS
# alone. Each case runs the writer and Lean on a made-up output folder, so it
# needs `lean` and no application.

require "minitest/autorun"
require "json"
require "open3"
require "rbconfig"
require "tmpdir"

class CookieCertificatesTest < Minitest::Test
  JARS = [
    "ActionDispatch::Cookies::CookieJar",
    "ActionDispatch::Cookies::PermanentCookieJar",
    "ActionDispatch::Cookies::SignedKeyRotatingCookieJar",
    "ActionDispatch::Cookies::EncryptedKeyRotatingCookieJar",
    "ActionDispatch::Cookies::SignedKeyRotatingCookieJar"
  ].freeze

  def self.model
    @model ||= begin
      build = Dir.mktmpdir
      Minitest.after_run { FileUtils.remove_entry(build) }
      lean = File.expand_path("../lean/Cookie.lean", __dir__)
      output, status = Open3.capture2e("lean", "-o", File.join(build, "Cookie.olean"), lean)
      raise "Cookie.lean does not build:\n#{output}" unless status.success?
      build
    end
  end

  def default_rbs(
    request_cookies: "::Hash[::String, ::String?]",
    request_cookie_jar: "::ActionDispatch::Cookies::CookieJar",
    controller_cookies: "::ActionDispatch::Cookies::CookieJar",
    cookie_jar_read: "top",
    abstract_jar_read: "top",
    permanent: "::ActionDispatch::Cookies::PermanentCookieJar",
    signed: "::ActionDispatch::Cookies::SignedKeyRotatingCookieJar",
    encrypted: "::ActionDispatch::Cookies::EncryptedKeyRotatingCookieJar"
  )
    permanent_line = permanent ? "def permanent: () -> #{permanent}" : ""
    signed_line = signed ? "def signed: () -> #{signed}" : ""
    encrypted_line = encrypted ? "def encrypted: () -> #{encrypted}" : ""
    <<~RBS
      module ::ActionDispatch
        class Request
          def cookies: () -> #{request_cookies}
          def cookie_jar: () -> #{request_cookie_jar}
        end
        class Cookies
          type cookie_name = ::String | ::Symbol
          module ChainedCookieJars
            #{permanent_line}
            #{signed_line}
            #{encrypted_line}
          end
          class CookieJar
            include ChainedCookieJars
            def []: (cookie_name) -> #{cookie_jar_read}
            def []=: (cookie_name, top) -> void
          end
          class AbstractCookieJar
            include ChainedCookieJars
            def []: (cookie_name) -> #{abstract_jar_read}
            def []=: (cookie_name, top) -> void
          end
        end
      end
      class ::ActionController::Base
        def request: () -> ::ActionDispatch::Request
        private def cookies: () -> #{controller_cookies}
      end
    RBS
  end

  def certified(jars: JARS, **rbs_overrides)
    Dir.mktmpdir do |output|
      observation = {
        initial: ["parcel", nil, nil],
        in_memory: 42,
        after_wire: "42",
        signed_false: false,
        encrypted: ["stamp", 42],
        invalid: [nil, nil],
        jars: jars
      }
      File.write(File.join(output, "portable.json"), JSON.generate(cookies: { observation: observation }))
      File.write(File.join(output, "cookies.rbs"), default_rbs(**rbs_overrides))
      written, status = Open3.capture2e(RbConfig.ruby, File.join(__dir__, "cookie_certificates.rb"), output)
      raise "the writer failed:\n#{written}" unless status.success?
      printed, status = Open3.capture2e({ "LEAN_PATH" => self.class.model }, "lean", File.join(output, "CookieChecks.lean"))
      [status.success?, printed]
    end
  end

  def test_the_signatures_that_the_observations_give_are_accepted
    assert_equal [true, ""], certified
  end

  def test_a_type_taken_out_of_both_the_report_and_the_rbs_is_refused
    jars = JARS.dup
    jars[1] = nil
    accepted, printed = certified(jars: jars, permanent: nil)
    refute accepted
    assert_includes printed, "is false"
  end

  def test_a_type_changed_in_the_rbs_alone_is_refused
    accepted, printed = certified(permanent: "::ActionDispatch::Cookies::CookieJar")
    refute accepted
    assert_includes printed, "is false"
  end

  def test_a_changed_header_return_type_in_the_rbs_alone_is_refused
    accepted, printed = certified(request_cookies: "::Hash[::String, ::String]")
    refute accepted
    assert_includes printed, "is false"
  end
end
