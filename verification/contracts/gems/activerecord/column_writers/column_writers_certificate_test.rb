# frozen_string_literal: true

require "json"
require "minitest/autorun"
require "tmpdir"
require_relative "../../../contracts"
require_relative "column_writers"

class ColumnWritersCertificateTest < Minitest::Test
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
end
