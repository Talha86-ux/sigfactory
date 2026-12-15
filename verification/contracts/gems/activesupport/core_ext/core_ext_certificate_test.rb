# frozen_string_literal: true

# Holds the certificate of the core extension contract to what it is for:
# Lean accepts what blank? gives on Active Support, and refuses a table
# where a value is blank that the model says is not, and one where it is
# not blank that the model says is. Each case runs `certify` and Lean on a
# made-up output folder, so it needs `lean` and no application.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "core_ext"

class CoreExtCertificateTest < Minitest::Test
  include Contracts::ContractCase

  BLANK = Contracts::CoreExt::BLANK

  def accepted(blank = BLANK) = certified("core_ext", report: { observations: { blank: } }, signatures: "")

  def test_what_active_support_gives_is_accepted_and_each_change_is_refused
    assert_certificate(
      "a zero that is blank" => [BLANK.merge("zero" => true)],
      "spaces that are not blank" => [BLANK.merge("spaces" => false)]
    ) { |blank = BLANK| accepted(blank) }
  end
end
