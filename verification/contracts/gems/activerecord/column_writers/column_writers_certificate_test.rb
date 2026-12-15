# frozen_string_literal: true

require "json"
require "minitest/autorun"
require "tmpdir"
require_relative "../../../contracts"
require_relative "../../../contract_case"
require_relative "column_writers"

class ColumnWritersCertificateTest < Minitest::Test
  include Contracts::ContractCase
  def certify_with(signature, report)
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "signature.rbs"), signature)
      File.write(File.join(dir, "report.json"), JSON.generate(report))
      Contracts::ColumnWriters.certificate(dir)
    end
  end

  def test_emits_lean_decision_for_each_guarded_model
    rbs = <<~RBS
      class ::Parcel
        def id=: (::Integer?) -> (::Integer?)
        def label=: (::String? | ::Symbol) -> (::String? | ::Symbol)
      end
    RBS
    report = {
      "written" => true,
      "models" => [
        {
          "name" => "Parcel",
          "class_construct" => true,
          "writers_booted" => false,
          "writers" => [
            { "column" => "id", "type" => "::Integer?" },
            { "column" => "label", "type" => "::String? | ::Symbol" }
          ]
        }
      ]
    }
    lean = certify_with(rbs, report)
    assert_includes lean, "import ColumnWriters"
    assert_includes lean, "open Sigfactory.ColumnWriters"
    assert_includes lean, "writersVerified true"
    assert_includes lean, '"id="'
    assert_includes lean, '"label="'
  end

  def test_emits_false_guard_when_neither_guard_holds
    rbs = <<~RBS
      class ::Shelf
        def id=: (::Integer?) -> (::Integer?)
      end
    RBS
    report = {
      "written" => true,
      "models" => [
        {
          "name" => "Shelf",
          "class_construct" => false,
          "writers_booted" => false,
          "writers" => [{ "column" => "id", "type" => "::Integer?" }]
        }
      ]
    }
    lean = certify_with(rbs, report)
    assert_includes lean, "writersVerified false"
  end

  def test_returns_nil_when_nothing_was_written
    assert_nil certify_with("", { "written" => false, "models" => [] })
  end
  # A writer of a time column has a type of 120 characters, which the
  # elaborator's `decide` cannot compare. Lean runs here, on a made-up
  # output folder.
  TIME = "::Time | ::ActiveSupport::TimeWithZone | ::DateTime | ::String | nil"

  def stamped(signatures)
    certified("column_writers", signatures:,
      report: { models: [{ name: "Parcel", class_construct: true, writers_booted: false,
                           writers: [{ column: "sent_at", type: TIME }] }] })
  end

  # Lean decides the statement of a writer with a long type in the
  # kernel, and the kernel refuses the proof of the false statement as an
  # application type mismatch of decide over writersVerified, not with
  # "is false".
  def test_a_long_writer_type_is_accepted_and_a_wrong_one_refused
    written = "class ::Parcel\n  def sent_at=: (#{TIME}) -> (#{TIME})\nend\n"
    assert_certificate(
      refused: /\(kernel\) application type mismatch.*decide\s+\(writersVerified/m,
      "a wrong long writer type" => [written.sub("::DateTime | ", "")]
    ) { |signatures = written| stamped(signatures) }
  end

  def writing(columns, signatures, guarded: true)
    certified("column_writers", signatures:,
      report: { models: [{ name: "Parcel", class_construct: guarded, writers_booted: false,
                           writers: columns.map { |column, type| { column:, type: } } }] })
  end

  def writers(columns) = "class ::Parcel\n#{columns.map { |column, type| "  def #{column}=: (#{type}) -> (#{type})\n" }.join}end\n"

  WIDE = ((1..MANY).map { ["field_#{_1}", "::Integer?"] } + [["phase", LONG_TYPE]]).freeze

  def test_many_writers_are_accepted_and_a_wrong_one_among_them_refused
    assert_certificate(
      "a wrong writer among many" => [writers(WIDE).sub("def field_60=: (::Integer?)", "def field_60=: (::String?)")],
      "a writer missing among many" => [writers(WIDE.drop(1))]
    ) { |signatures = writers(WIDE)| writing(WIDE, signatures) }
  end

  # The text tests above say what the certificate states; this one says
  # that Lean holds a model with neither guard to it.
  def test_a_model_with_neither_guard_is_refused
    assert_certificate(
      "a model with neither guard" => { guarded: false }
    ) { |guarded: true| writing(WIDE.first(1), writers(WIDE.first(1)), guarded:) }
  end
end
