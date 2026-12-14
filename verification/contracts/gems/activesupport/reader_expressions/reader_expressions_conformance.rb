# frozen_string_literal: true

# Runs present? and split on the bundle's own Active Support, and the
# guarded difference as the contract reads it, on the values a typed
# reader returns. It loads Active Support alone, and no application, so
# no model of the application runs.

require_relative "../../../conformance"

Contracts::Conformance.run("reader_expressions", application: false, plan: :required) do |check|
  require "active_support/all"

  blank = File.join(Gem.loaded_specs.fetch("activesupport").full_gem_path, "lib/active_support/core_ext/object/blank.rb")
  check.holds("present? is the one of the locked file") { Object.instance_method(:present?).source_location&.first == blank }

  clock = Time.utc(2025, 1, 1)
  check.holds("nil is not present") { nil.present? == false }
  check.holds("a blank string is not present") { "".present? == false && " \t".present? == false }
  check.holds("a string with text is present") { "text".present? == true }
  check.holds("a time is present") { clock.present? == true }
  check.holds("a zoned time is present") { clock.in_time_zone("UTC").present? == true }
  check.holds("an integer is present, zero too") { 0.present? == true }
  # The classes above define their own blank?; a plain object reads
  # Object's present? and blank?, as a reader that returns a record does.
  check.holds("a plain object is present") { Object.new.present? == true }

  check.holds("split with a separator gives strings") { "one,two,".split(",") == %w[one two] }
  check.holds("split of an empty string gives an empty array") { "".split(",").empty? }

  raises = lambda do |type, &body|
    body.call
    false
  rescue type
    true
  end
  check.holds("split on nil raises") { raises.call(NoMethodError) { nil.split(",") } }

  # The body the contract reads: `initial.nil? ? nil : [reread - operand, floor].max`.
  difference = ->(initial, reread, operand, floor) { initial.nil? ? nil : [reread - operand, floor].max }
  check.holds("the difference of a nil reader is nil") { difference.call(nil, nil, nil, 0).nil? }
  check.holds("the difference of two integers is their difference") { difference.call(7, 7, 2, 0) == 5 }
  check.holds("the difference stops at its floor") { difference.call(3, 3, 5, 0).zero? }
  check.holds("the difference stops at a negative floor") { difference.call(1, 1, 6, -2) == -2 }
  check.holds("the guard does not protect the second operand") { raises.call(TypeError) { difference.call(7, 7, nil, 0) } }
  check.holds("the guard does not protect a second read of the first") { raises.call(NoMethodError) { difference.call(7, nil, 2, 0) } }
end
