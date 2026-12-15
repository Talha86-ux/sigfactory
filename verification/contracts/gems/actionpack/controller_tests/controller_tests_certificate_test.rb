# frozen_string_literal: true

# Holds the certificate of the controller test contract to what it is for:
# Lean accepts helpers that take the keywords of process but method, and
# refuses a helper that lost a keyword, one that takes method, and one
# whose keywords come from another process. Each case runs `certify` and
# Lean on a made-up output folder, so it needs `lean` and no application.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "controller_tests"

class ControllerTestsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  PROCESS = %w[method params session body flash format xhr as].freeze
  KEYWORDS = Contracts::ControllerTests::KEYWORDS

  def signatures(keywords)
    arguments = keywords.map { "?#{_1}: #{_2}" }.join(", ")
    "class ::ActionController::TestCase\n" +
      Contracts::ControllerTests::VERBS.map { "  def #{_1}: (::Symbol | ::String, #{arguments}) -> untyped\n" }.join + "end\n"
  end

  def accepted(process: PROCESS, keywords: KEYWORDS)
    certified("controller_tests", report: { process: }, signatures: signatures(keywords))
  end

  def test_the_keywords_of_process_but_method_are_accepted_and_each_change_is_refused
    assert_certificate(
      "a helper that lost a keyword" => { keywords: KEYWORDS.except("flash") },
      "a helper that takes method" => { keywords: { "method" => "::String" }.merge(KEYWORDS) },
      "a process with another keyword" => { process: PROCESS + ["headers"] }
    ) { |**change| accepted(**change) }
  end
end
