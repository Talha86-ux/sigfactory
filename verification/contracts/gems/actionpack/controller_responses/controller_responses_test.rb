# frozen_string_literal: true

# What the contract writes for a made-up parcels controller: the formats
# the conformance saw, head and respond_to, each wrapper with its
# visibility, and the note at the end of each wrapper's respond_to; and
# what it leaves unresolved.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "controller_responses"
# The controllers of the files, as the chain hands them on.
require_relative "../../../../application/controllers"

class ControllerResponsesTest < Minitest::Test
  include Contracts::ContractCase

  PATH = "app/controllers/parcels_controller.rb"
  SOURCE = <<~RUBY
    class ParcelsController < ActionController::Base
      def show
        head :ok
      end
      private
      def finish
        respond_to do |format|
          format.html { redirect_to "/parcels" }
          format.turbo_stream { head :no_content }
        end
      end
      def back
        respond_to do |format|
          format.html { redirect_to parcel_path(@parcel) }
        end
      end
    end
  RUBY

  SEEN = { head: { result: true, status: 204, double_render: true }, options: { result: true, header: "/records" },
    formats: { html: { result: 302, status: 302, selected: "html" }, turbo_stream: { result: true, status: 204, selected: "turbo_stream" } },
    no_block: nil, unknown_format: true, duplicate: true }.freeze

  def report(files, redirects: true)
    contracts = { strong_parameters: { written: true, controllers: Controllers.of(files) },
      routes: { written: true, helpers: [{ "name" => "parcel_path" }] } }
    contracts[:redirects] = { written: true } if redirects
    { contracts: }
  end

  # The signatures, the checked file with the notes, and the report.
  def run_on(source, seen: SEEN, **options)
    files = { PATH => source.dup.freeze }
    text, report = written("controller_responses", files:, checked: files, report: report(files, **options), sources: {}, parts: [:turbo], seen:)
    copies = Contracts.annotated(files, report.fetch(:annotations, []))
    assert_equal source, files[PATH]
    [text, copies.fetch(PATH), report]
  end

  def wrappers(source) = run_on(source).last.fetch(:wrappers)

  # The bytes that the stage gave before it moved into this folder.
  def test_the_signatures_and_the_notes_are_those_of_the_stage
    text, checked, = run_on(SOURCE)
    assert_equal <<~RBS, text
      module ::ActionController::MimeResponds
        class Collector
          def html: () ?{ () -> top } -> void
          def turbo_stream: () ?{ () -> top } -> void
        end
      end
      class ::ActionController::Base
        def head: (::Integer | ::Symbol | nil, ?::Hash[untyped, untyped]) -> true
                | (::Integer | ::Symbol | nil, **untyped) -> true
        def respond_to: () { (::ActionController::MimeResponds::Collector) -> void } -> top
      end
      class ::ParcelsController
        def show: () -> (true)
        private def finish: () -> (::Integer | true)
        private def back: () -> (::Integer)
      end
    RBS
    assert_equal SOURCE.sub("end\n  end\n  def back", "end #: (::Integer | true)\n  end\n  def back")
      .sub("parcel_path(@parcel) }\n    end", "parcel_path(@parcel) }\n    end #: (::Integer)"), checked
  end

  def test_combines_return_types_from_each_format_and_preserves_visibility
    row = wrappers(SOURCE).find { _1[:method] == "finish" }
    assert_equal ["finish", "private", "::Integer | true", 10], row.values_at(:method, :visibility, :type, :annotation_line)
  end

  def test_leaves_unmodeled_registrations_and_effectful_path_arguments_unresolved
    {
      SOURCE.sub("format.turbo_stream", "format.html") => "finish",
      SOURCE.sub("format.turbo_stream { head :no_content }", "format.turbo_stream") => "finish",
      SOURCE.sub("format.turbo_stream", "format.xml") => "finish",
      SOURCE.sub("redirect_to parcel_path(@parcel)", "redirect_to parcel_path(load_record)") => "back"
    }.each { |source, left| refute_includes wrappers(source).map { _1[:method] }, left }
  end
  
  def test_a_redirect_is_no_arm_where_the_redirect_contract_did_not_write
    _, _, report = run_on(SOURCE, redirects: false)
    assert_equal %w[show], report.fetch(:wrappers).map { _1[:method] }
  end

  def test_with_no_controller_of_the_parameter_contract_it_writes_nothing
    files = { PATH => SOURCE }
    text, report = written("controller_responses", text: "", files:, checked: files, report: { contracts: {} }, sources: {}, seen: SEEN)
    assert_equal "", text
    assert_equal({ wrappers: [] }, report)
  end

  def test_a_head_that_the_conformance_saw_give_another_value_stops_the_run
    error = assert_raises(RuntimeError) { run_on(SOURCE, seen: SEEN.merge(head: { result: 204, status: 204, double_render: true })) }
    assert_includes error.message, "head"
  end
end
