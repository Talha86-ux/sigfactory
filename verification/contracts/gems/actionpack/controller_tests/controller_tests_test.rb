# frozen_string_literal: true

# What the contract writes for a made-up run with one controller test, as
# the module it was moved from wrote it, and that it writes nothing with
# no controller test. The shop has no controller test, so the shop
# pipeline does not run this contract; this test holds its bytes.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "controller_tests"

class ControllerTestsTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Parcel\nend\n"
  CLASSES = [{ name: "StampsControllerTest", parent: "ActionController::TestCase" },
    { name: "ParcelTest", parent: "ActiveSupport::TestCase" }].freeze
  # What the module that this contract was moved from wrote for this run.
  WRITTEN = <<~RBS
    class ::Parcel
    end
    class ::ActionController::TestCase
      type request_value = ::String | ::Integer | ::Float | bool | nil | ::Array[request_value] | ::Hash[::String | ::Symbol, request_value]
      type request_params = ::Hash[::String | ::Symbol, request_value] | nil
      def get: (::Symbol | ::String, ?params: request_params, ?session: ::Hash[::String | ::Symbol, untyped]?, ?body: ::String?, ?flash: ::Hash[::String | ::Symbol, untyped], ?format: (::Symbol | ::String)?, ?xhr: bool, ?as: ::Symbol?) -> untyped
      def post: (::Symbol | ::String, ?params: request_params, ?session: ::Hash[::String | ::Symbol, untyped]?, ?body: ::String?, ?flash: ::Hash[::String | ::Symbol, untyped], ?format: (::Symbol | ::String)?, ?xhr: bool, ?as: ::Symbol?) -> untyped
      def patch: (::Symbol | ::String, ?params: request_params, ?session: ::Hash[::String | ::Symbol, untyped]?, ?body: ::String?, ?flash: ::Hash[::String | ::Symbol, untyped], ?format: (::Symbol | ::String)?, ?xhr: bool, ?as: ::Symbol?) -> untyped
      def put: (::Symbol | ::String, ?params: request_params, ?session: ::Hash[::String | ::Symbol, untyped]?, ?body: ::String?, ?flash: ::Hash[::String | ::Symbol, untyped], ?format: (::Symbol | ::String)?, ?xhr: bool, ?as: ::Symbol?) -> untyped
      def delete: (::Symbol | ::String, ?params: request_params, ?session: ::Hash[::String | ::Symbol, untyped]?, ?body: ::String?, ?flash: ::Hash[::String | ::Symbol, untyped], ?format: (::Symbol | ::String)?, ?xhr: bool, ?as: ::Symbol?) -> untyped
      def head: (::Symbol | ::String, ?params: request_params, ?session: ::Hash[::String | ::Symbol, untyped]?, ?body: ::String?, ?flash: ::Hash[::String | ::Symbol, untyped], ?format: (::Symbol | ::String)?, ?xhr: bool, ?as: ::Symbol?) -> untyped
    end
  RBS
  # The evidence of the locked file, as a run on a lock would give it.
  SOURCES = { "lib/action_controller/test_case.rb" => { gem: "actionpack-0.0.0", sha256: "0" * 64, lines: [1] } }.freeze

# A run with a lock, in place of a lock and a cache of gem archives that
# a test does not have: the contract stands on SOURCES.
def on_a_lock
  Contracts::ControllerTests.define_singleton_method(:sources) { |*| SOURCES }
  yield
ensure
  Contracts::ControllerTests.singleton_class.remove_method(:sources)
end

def test_one_controller_test_gives_the_helpers
    text, report = on_a_lock do
      written("controller_tests", text: BEFORE, report: { assertions: { classes: CLASSES } })
    end
    assert_equal WRITTEN, text
    assert_equal({ classes: 1, process: %w[method params session body flash format xhr as], written: true, sources: SOURCES,
      assumptions: ["standard Rails controller test case", "normal returns for standard request values"] }, report)
  end

  def test_no_controller_test_leaves_the_signatures_as_they_are
    classes = CLASSES.reject { _1[:parent] == "ActionController::TestCase" }
    assert_equal [BEFORE, { unresolved: "no controller test subclasses" }],
      written("controller_tests", text: BEFORE, report: { assertions: { classes: } })
  end

  def test_the_keywords_are_read_from_the_marker_of_process
    assert_equal %w[method params session body flash format xhr as], Contracts::ControllerTests.process_keywords
  end
end
