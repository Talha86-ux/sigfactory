# frozen_string_literal: true

# Holds the certificate of the controller response contract to what it is
# for: Lean accepts the wrappers whose written unions cover their arms and
# the formats whose arms gave what the model chooses, and refuses an arm
# taken out of the written union, a format that gave another kind, and a
# head, with or without options, that the RBS alone says is an Integer. Each case runs `certify` and
# Lean on a made-up output folder, so it needs `lean` and no application.

require "minitest/autorun"
require_relative "../../../contract_case"

class ControllerResponsesCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SIGNATURES = <<~RBS
    class ::ActionController::Base
      def head: (::Integer | ::Symbol | nil, ?::Hash[untyped, untyped]) -> true
              | (::Integer | ::Symbol | nil, **untyped) -> true
    end
    class ::ParcelsController
      def show: () -> (true)
      private def finish: () -> (::Integer | true)
    end
  RBS

  WRAPPERS = [
    { owner: "ParcelsController", method: "show", visibility: "public", type: "true", arms: nil },
    { owner: "ParcelsController", method: "finish", visibility: "private", type: "::Integer | true",
      arms: [{ format: "html", kind: "::Integer" }, { format: "turbo_stream", kind: "true" }] }
  ].freeze

  def accepted(signatures: SIGNATURES, html: 302)
    observations = { head: { result: true, status: 204, double_render: true },
      formats: { html: { result: html, status: 302, selected: "html" }, turbo_stream: { result: true, status: 204, selected: "turbo_stream" } } }
    certified("controller_responses", report: { observations:, controller: true, wrappers: WRAPPERS }, signatures:)
  end

  def test_the_wrappers_and_formats_that_the_run_gives_are_accepted_and_each_change_is_refused
    assert_certificate(
      "an arm taken out of the written union" => { signatures: SIGNATURES.sub("(::Integer | true)", "(true)") },
      "a format that gave another kind" => { html: true },
      "a wrapper made public in the rbs alone" => { signatures: SIGNATURES.sub("private def finish", "def finish") }
    ) { |**change| accepted(**change) }
  end

  # The statement on head is proved by `rfl`, not decided, so Lean refuses
  # a false one as an equation whose two lists are not the same.
  HEAD_REFUSED = /the left-hand side\n  \[ReturnKind\.affirmative\]\nis not definitionally equal to the right-hand side\n  \[[^\]]*ReturnKind\.integer/

  def test_a_head_that_the_rbs_alone_says_is_an_integer_is_refused
    assert_certificate(
      refused: HEAD_REFUSED,
      "a head that the rbs alone says is an integer" => { signatures: SIGNATURES.sub("untyped]) -> true", "untyped]) -> ::Integer") },
      "a head whose overload with keywords the rbs alone says is an integer" =>
        { signatures: SIGNATURES.sub("**untyped) -> true", "**untyped) -> ::Integer") }
    ) { |**change| accepted(**change) }
  end
end
