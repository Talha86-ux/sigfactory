# frozen_string_literal: true

# What the contract notes on a made-up parcel model whose helper maps its
# tokens through a parser: the compacted collection, and its extrema and
# mean under a nonempty guard; nothing past a write of the collection or
# a guard that does not say it is not empty; and nothing where the parser
# contract typed no parser.

require "minitest/autorun"
require_relative "../../contract_case"
require_relative "parsed_collections"
# The probe measures the uses with the checker of the pipeline.
require_relative "../../../application/portable"

class ParsedCollectionsTest < Minitest::Test
  include Contracts::ContractCase

  PATH = "app/models/parcel.rb"
  OBJECTS = [{ owner: "Parcel", path: PATH, helper: "totals", input: "::Array[::String]" }].freeze

  def source(prefix = "", guard: "values.size > 1")
    <<~SOURCE
      class Parcel
        def totals(tokens)
          values = tokens.map { |token| parse(token) }.compact
          if #{guard}
            #{prefix}
            low = values.min
            high = values.max
            mean = values.sum / values.size
          end
        end
      end
    SOURCE
  end

  # The checked file with the contract's notes, and its report, for the
  # parsers that the contract before it read in the file.
  def noted(text, parsers: :read)
    helper = PortableSchema.parse(text).grep(Prism::ClassNode).first.body.body.grep(Prism::DefNode).first
    parsers = [{ owner: "Parcel", uses: PortableNumeric.map_sites(helper) }] if parsers == :read
    files = { PATH => text.dup.freeze }
    report = { contracts: { objects: { rows: OBJECTS }, numeric_parsers: { parsers:, written: true } } }
    _, written = written("parsed_collections", files:, checked: files, report:)
    copies = Contracts.annotated(files, written.fetch(:annotations, []))
    assert_equal text, files[PATH]
    assert_equal text.lines.size, copies[PATH].lines.size
    [copies[PATH], written]
  end

  def vias(...) = noted(source(...)).last.fetch(:collections).map { _1[:via] }

  # The bytes that the stage gave before it moved into this folder.
  def test_the_notes_are_the_copy_of_the_stage
    copy, report = noted(source)
    assert_equal <<~NOTED, copy
      class Parcel
        def totals(tokens)
          values = tokens.map { |token| parse(token) }.compact #: ::Array[::Float]
          if values.size > 1
      #{'      '}
            low = values.min #: ::Float
            high = values.max #: ::Float
            mean = values.sum / values.size #: ::Float
          end
        end
      end
    NOTED
    assert_equal [{ path: PATH, line: 3, type: "::Array[::Float]", via: "compact" }, { path: PATH, line: 6, type: "::Float", via: "min" },
                  { path: PATH, line: 7, type: "::Float", via: "max" }, { path: PATH, line: 8, type: "::Float", via: "mean" }],
                 report.fetch(:collections)
    assert_equal 1, Contracts::ParsedCollections.probe("", report)
  end

  def test_the_aggregates_need_a_nonempty_stable_collection
    assert_equal %w[compact min max mean], vias
    assert_equal ["compact"], vias("values.clear")
    assert_equal ["compact"], vias(guard: "values.size > -1")
    assert_equal ["compact"], vias("values = []")
  end

  def test_a_line_that_ends_in_a_comment_takes_no_note
    copy, report = noted(source.sub("low = values.min", "low = values.min # least"))
    assert_includes copy, "low = values.min # least\n"
    assert_equal %w[compact max mean], report.fetch(:collections).map { _1[:via] }
  end

  def test_no_note_without_a_parser
    copy, report = noted(source, parsers: [])
    assert_equal source, copy
    assert_equal({ collections: [] }, report)
  end
end
