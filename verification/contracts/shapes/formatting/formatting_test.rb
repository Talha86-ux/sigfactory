# frozen_string_literal: true

# What the contract reads as a formatter, and the bytes it writes for one.

require "minitest/autorun"
require_relative "../../contract_case"
require_relative "formatting"

class FormattingTest < Minitest::Test
  include Contracts::ContractCase

  METHOD = <<~SOURCE
    def format(amount)
      return "special" if amount == 0.75
      rounded = (amount * 10).round / 10.0
      rounded == rounded.floor ? rounded.to_i.to_s : rounded.to_s
    end
  SOURCE

  def infer(source)
    Contracts::Formatting.exits(PortableSchema.parse(source).first)
  end

  def test_normal_returns
    assert_equal [2, 4], infer(METHOD)
    assert_nil infer(METHOD.sub("rounded.to_i.to_s", "rounded.to_i"))
    assert_nil infer(METHOD.sub(".round ", ".round(1) "))
    assert_nil infer(METHOD.sub("amount * 10", "amount * rate"))
    assert_nil infer(METHOD.sub('return "special"', 'return nil'))
  end

  def candidates(insert = "")
    source = <<~'SOURCE'
      def collect(entries)
        values = entries.map { |entry| parse(entry) }.compact
        if values.size > 1
          low = values.min
          INSERT
          "from #{display(low)}"
        end
      end
    SOURCE
    method = PortableSchema.parse(source.sub("INSERT", insert)).first
    Contracts::Formatting.sites(method, PortableNumeric.map_sites(method))
  end

  def test_call_site_requires_unchanged_local
    assert_equal [:display], candidates.map { _1[:name] }
    assert_empty candidates("low = nil")
  end

  PATH = "app/models/parcel.rb"
  PARCEL = <<~'SOURCE'
    class Parcel
      def initialize(weights)
        @label, = describe(weights)
      end

      private

      def describe(weights)
        values = weights.map { |weight| grams(weight) }.compact
        if values.size > 1
          low = values.min
          "from #{stamp(low)}"
        end
      end

      def stamp(amount)
        return "light" if amount == 0.75
        rounded = (amount * 10).round / 10.0
        rounded == rounded.floor ? rounded.to_i.to_s : rounded.to_s
      end
    end
  SOURCE
  BEFORE = "class ::Parcel\nend\n"

  # The reports of the object and numeric stages for Parcel, as those
  # stages give them.
  def report(source)
    helper = PortableSchema.parse(source).grep(Prism::ClassNode).first.body.body.grep(Prism::DefNode).find { _1.name == :describe }
    { contracts: { objects: { rows: [{ owner: "Parcel", path: PATH, helper: "describe" }] },
                   numeric_parsers: { parsers: [{ owner: "Parcel", uses: PortableNumeric.map_sites(helper) }] } } }
  end

  def test_a_formatter_takes_a_float_and_gives_a_string
    text, report = written("formatting", text: BEFORE, files: { PATH => PARCEL }, report: report(PARCEL))
    assert_equal "#{BEFORE}class ::Parcel\n  private\n  def stamp: (::Float) -> ::String\nend\n", text
    assert_equal [[:stamp, [17, 19]]], report.fetch(:formatters).map { _1.values_at(:method, :exits) }
    assert report.fetch(:written)
  end

  def test_a_formatter_with_an_exit_that_is_no_string_is_left_out
    source = PARCEL.sub('return "light"', "return amount")
    assert_equal [BEFORE, { formatters: [] }], written("formatting", text: BEFORE, files: { PATH => source }, report: report(source))
  end
end
