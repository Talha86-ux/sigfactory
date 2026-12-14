# frozen_string_literal: true

# What the cookie contract writes on a made-up run, and that it writes
# nothing with no controller ancestry, when no conformance ran, or when its
# conformance found other files loaded than the ones it stands on. The
# shop's run does not reach the signatures (it has no controller ancestry),
# so WRITTEN holds them: the text the contract wrote, from an area
# directory, before it moved here.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "cookies"

class CookiesTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Parcel\nend\n"
  ANCESTRY = { contracts: { strong_parameters: { sources: {} } } }.freeze
  # A made-up plan, for a run with no lock and no archives.
  PLAN = { lock: "0" * 64, sources: { "lib/rack/utils.rb" => { gem: "rack-0.0.0", sha256: "f" * 64 } } }.freeze
  SEEN = { initial: ["parcel", nil, nil], in_memory: 42, after_wire: "42", signed_false: false, encrypted: ["stamp", 42],
    invalid: [nil, nil], jars: %w[CookieJar PermanentCookieJar SignedKeyRotatingCookieJar EncryptedKeyRotatingCookieJar
      SignedKeyRotatingCookieJar].map { "ActionDispatch::Cookies::#{_1}" } }.freeze

  WRITTEN = <<~RBS
    class ::Parcel
    end
    module ::ActionDispatch
      class Request
        def cookies: () -> ::Hash[::String, ::String?]
        def cookie_jar: () -> ::ActionDispatch::Cookies::CookieJar
      end
      class Cookies
        type cookie_name = ::String | ::Symbol
        module ChainedCookieJars
          def permanent: () -> ::ActionDispatch::Cookies::PermanentCookieJar
          def signed: () -> ::ActionDispatch::Cookies::SignedKeyRotatingCookieJar
          def encrypted: () -> ::ActionDispatch::Cookies::EncryptedKeyRotatingCookieJar
        end
        class CookieJar
          include ChainedCookieJars
          def []: (cookie_name) -> top
          def []=: (cookie_name, top) -> void
        end
        class AbstractCookieJar
          include ChainedCookieJars
          def []: (cookie_name) -> top
          def []=: (cookie_name, top) -> void
        end
        class PermanentCookieJar < AbstractCookieJar
        end
        class SignedKeyRotatingCookieJar < AbstractCookieJar
        end
        class EncryptedKeyRotatingCookieJar < AbstractCookieJar
        end
      end
    end
    class ::ActionController::Base
      def request: () -> ::ActionDispatch::Request
      private def cookies: () -> ::ActionDispatch::Cookies::CookieJar
    end
  RBS

  # The run has no archives to read, so the plan and the evidence of the
  # files are the made-up ones.
  module MadeUpPlan
    def plan(_lock, _cache) = PLAN
    def sources(_lock, _cache) = PLAN[:sources]
  end
  Contracts::Cookies.singleton_class.prepend(MadeUpPlan)

  def test_what_it_writes_is_the_text_it_wrote_before_it_moved
    text, report = written("cookies", text: BEFORE, report: ANCESTRY, observations: PLAN.merge(seen: SEEN))
    assert_equal WRITTEN, text
    assert report[:written]
    assert_equal Contracts::Cookies.assumptions, report[:assumptions]
  end

  def test_no_controller_ancestry_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no verified controller ancestry" }], written("cookies", text: BEFORE, report: { contracts: {} })
  end

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no conformance ran" }], written("cookies", text: BEFORE, report: ANCESTRY)
  end

  def test_other_loaded_files_leave_the_signatures_as_they_are
    reason = "lib/rack/utils.rb of rack-0.0.0 differs from the locked archive"
    assert_equal [BEFORE, { unresolved: reason }], written("cookies", text: BEFORE, report: ANCESTRY, observations: { unresolved: reason })
  end
end
