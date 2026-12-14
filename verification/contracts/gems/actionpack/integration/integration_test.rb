# frozen_string_literal: true

# What the contract writes for a made-up run with one integration test and
# two route helpers, as the module it was moved from wrote it, and that it
# writes nothing with no integration test, with a Session#process of
# another shape, or with other results from the conformance. The shop has
# no integration test, so the shop pipeline does not hold these bytes.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "integration"

class IntegrationTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Parcel\nend\n"
  CLASSES = [{ name: "ParcelsTest", parent: "ActionDispatch::IntegrationTest", path: "test/integration/parcels_test.rb", line: 3 },
    { name: "ParcelTest", parent: "ActiveSupport::TestCase", path: "test/models/parcel_test.rb", line: 3 }].freeze
  ROUTES = { helpers: [
    { "name" => "parcels_path", "required" => [], "query_keys" => [], "format_segment" => true },
    { "name" => "parcel_path", "required" => ["id"], "query_keys" => ["page"], "format_segment" => true }
  ], untyped_helpers: ["stamps_path"] }.freeze
  KEYWORDS = %w[params headers env xhr as].freeze
  # The evidence of the locked files, as a run on a lock would give it.
  SOURCES = Contracts::Integration.premises.values.flat_map(&:keys).to_h { [_1, { gem: "actionpack-0.0.0", sha256: "0" * 64, lines: [1] }] }
  SEEN = Contracts::Integration::OBSERVED.transform_keys(&:to_s).merge("node_set" => %w[each first length text], "nokogiri" => %w[HTML XML parse]).freeze
  # What the module that this contract was moved from wrote for this run.
  WRITTEN = <<~RBS
    class ::Parcel
    end
    module ::Nokogiri
      def self.HTML: (*untyped) ?{ (*untyped, **untyped) -> untyped } -> untyped
      def self.XML: (*untyped) ?{ (*untyped, **untyped) -> untyped } -> untyped
      def self.parse: (*untyped) ?{ (*untyped, **untyped) -> untyped } -> untyped
      module XML
        class NodeSet
          def each: (*untyped) ?{ (*untyped, **untyped) -> untyped } -> untyped
          def first: (*untyped) ?{ (*untyped, **untyped) -> untyped } -> untyped
          def length: (*untyped) ?{ (*untyped, **untyped) -> untyped } -> untyped
          def text: (*untyped) ?{ (*untyped, **untyped) -> untyped } -> untyped
        end
      end
    end
    class ::ActionDispatch::IntegrationTest
      type request_value = ::String | ::Integer | ::Float | bool | nil | ::Array[request_value] | ::Hash[::String | ::Symbol, request_value]
      type request_params = ::String | ::Hash[::String | ::Symbol, request_value] | nil
      type selector_match = ::Integer | ::String | ::Regexp | ::Range[::Integer] | bool | nil
      def get: (::String, ?params: request_params, ?headers: ::Hash[::String, ::String]?, ?env: ::Hash[untyped, untyped]?, ?xhr: bool, ?as: ::Symbol?) -> ::Integer
      def post: (::String, ?params: request_params, ?headers: ::Hash[::String, ::String]?, ?env: ::Hash[untyped, untyped]?, ?xhr: bool, ?as: ::Symbol?) -> ::Integer
      def assert_response: (::Integer | ::Symbol, ?::String?) -> true
      def assert_select: (::String, ?selector_match, ?::String?) ?{ (::Nokogiri::XML::NodeSet) -> void } -> ::Nokogiri::XML::NodeSet?
                | (::String, ?text: ::String | ::Regexp, ?html: ::String | ::Regexp, ?count: ::Integer, ?minimum: ::Integer, ?maximum: ::Integer, ?strict: bool, **untyped) ?{ (::Nokogiri::XML::NodeSet) -> void } -> ::Nokogiri::XML::NodeSet?
      def parcels_path: (?(::String | ::Symbol)?, ?anchor: ::String?) -> ::String
               | (format: (::String | ::Symbol)?, ?anchor: ::String?) -> ::String
      def parcel_path: ((::String | ::Integer | ::ActionDispatch::Routing::_PathParameter), ?(::String | ::Symbol)?, ?anchor: ::String?, ?page: ::String) -> ::String
               | ((::String | ::Integer | ::ActionDispatch::Routing::_PathParameter), format: (::String | ::Symbol)?, ?anchor: ::String?, ?page: ::String) -> ::String
               | (id: (::String | ::Integer | ::ActionDispatch::Routing::_PathParameter), ?format: (::String | ::Symbol)?, ?anchor: ::String?, ?page: ::String) -> ::String
      def stamps_path: (*untyped) ?{ (*untyped, **untyped) -> untyped } -> untyped
    end
  RBS

  def sources(keywords = KEYWORDS)
    evidence = keywords ? { process_keywords: keywords } : {}
    SOURCES.merge(Contracts::Integration::INTEGRATION => SOURCES.fetch(Contracts::Integration::INTEGRATION).merge(evidence))
  end

  def run_on(classes: CLASSES, keywords: KEYWORDS, seen: SEEN)
    written("integration", text: BEFORE, report: { contracts: { assertions: { classes: }, routes: ROUTES } }, sources: sources(keywords), seen:)
  end

  def test_one_integration_test_gets_the_signature_the_module_wrote
    text, report = run_on
    assert_equal WRITTEN, text
    assert_equal [KEYWORDS, 2, true], report.values_at(:process_keywords, :inherited_paths, :written)
    assert_equal ["ParcelsTest"], report.fetch(:classes).map { _1[:name] }
    # What certify reads of each helper, with no report of the routes contract.
    assert_equal %w[name required format_segment query_keys], report.fetch(:route_helpers).first.keys
    assert_equal ROUTES.fetch(:helpers).map { _1.fetch("name") }, report.fetch(:route_helpers).map { _1.fetch("name") }
  end

  def test_no_integration_test_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no integration test subclasses" }],
      run_on(classes: CLASSES.reject { _1[:parent] == "ActionDispatch::IntegrationTest" })
  end

  def test_a_process_of_another_shape_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "Session#process of another shape" }], run_on(keywords: nil)
  end

  def test_another_result_from_the_conformance_stops_the_run
    assert_raises(RuntimeError) { run_on(seen: SEEN.merge("zero_body_class" => "Nokogiri::XML::NodeSet")) }
  end

  def test_the_keywords_are_read_from_the_locked_process
    source = <<~RUBY
      module ActionDispatch
        module Integration
          class Session
            def process(method, path, params: nil, headers: nil, as: nil)
            end
          end
        end
      end
    RUBY
    assert_equal %w[params headers as], Contracts::Integration.process_keywords(source)
    assert_nil Contracts::Integration.process_keywords(source.sub("as: nil", "**rest"))
  end
end
