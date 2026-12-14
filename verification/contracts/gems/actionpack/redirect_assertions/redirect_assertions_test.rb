# frozen_string_literal: true

# What the contract writes for a made-up run with an integration test, as
# the module it was moved from wrote it, and that it writes nothing where
# no integration test reads the locked assertions.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "redirect_assertions"

class RedirectAssertionsTest < Minitest::Test
  include Contracts::ContractCase

BEFORE = "class ::Parcel\nend\n"
# What the module that this contract was moved from wrote for a run with
# an integration test.
WRITTEN = <<~RBS
  class ::Parcel
  end
  class ::ActionDispatch::IntegrationTest
    type redirect_match = ::String | ::Regexp
    type redirect_status = ::Integer | ::Symbol
    def assert_redirected_to: (redirect_match, ?::String?) -> true
                            | (redirect_match, status: redirect_status) -> true
                            | (redirect_match, { status: redirect_status }, ?::String?) -> true
  end
RBS

  # The run stands on no file, and its conformance ran on the same.
  def test_an_integration_test_gets_the_signature_the_module_wrote
    text, = written("redirect_assertions", text: BEFORE, report: { contracts: { integration: { written: true } } },
      sources: {}, seen: { assertions: [] })
    assert_equal WRITTEN, text
  end

  def test_no_integration_test_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no matching integration sources" }],
      written("redirect_assertions", text: BEFORE, report: { contracts: { integration: {} } })
  end
end
