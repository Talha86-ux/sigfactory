# frozen_string_literal: true

# Runs each case that Formatting.lean prints through a formatter of the
# shape the contract types, on CRuby's own Float, and stops when one
# differs from the model. It loads no gem and no application: the rule is
# about Ruby's numeric methods alone.

require_relative "../../conformance"

Contracts::Conformance.run("formatting", application: false) do |check|
  # A formatter of the shape the contract reads: a literal alias, then
  # rounding to tenths and dropping a zero fraction.
  render = lambda do |value|
    return "three quarters" if value == 0.75

    rounded = (value * 10).round / 10.0
    rounded == rounded.floor ? rounded.to_i.to_s : rounded.to_s
  end

  # The model's finite inputs are multiples of a quarter, which a Float
  # holds exactly.
  inputs = %w[-9 -8 -7 -5 -1 0 1 4 5 9].to_h { [_1, Integer(_1) / 4.0] }
  inputs.merge!("alias" => 0.75, "inf" => Float::INFINITY, "nan" => Float::NAN, "overflow" => Float::MAX)
  check.cases(inputs) do |_key, value|
    text = begin
      render.call(value)
    rescue FloatDomainError
      next "raised"
    end
    next "alias" if text == "three quarters"
    next "integer #{text}" if text.match?(/\A-?\d+\z/)
    tenths = (Float(text) * 10).round
    raise "#{text} is not a number of tenths" unless (tenths / 10.0).to_s == text
    "tenths #{tenths}"
  end

  check.holds("a finite Float can overflow when it is scaled") do
    Float::MAX.finite? && (Float::MAX * 10).infinite?
  end
end
