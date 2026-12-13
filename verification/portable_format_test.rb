# frozen_string_literal: true

require "minitest/autorun"
require_relative "portable_format"

class PortableFormatTest < Minitest::Test
  METHOD = <<~SOURCE
    def format(amount)
      return "special" if amount == 0.75
      rounded = (amount * 10).round / 10.0
      rounded == rounded.floor ? rounded.to_i.to_s : rounded.to_s
    end
  SOURCE

  def infer(source)
    PortableFormat.exits(PortableSchema.parse(source).first)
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
    PortableFormat.sites(method, PortableNumeric.map_sites(method))
  end

  def test_call_site_requires_unchanged_local
    assert_equal [:display], candidates.map { _1[:name] }
    assert_empty candidates("low = nil")
  end
end
