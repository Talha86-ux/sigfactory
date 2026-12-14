# frozen_string_literal: true

# Check result shapes without loading any target model code.
require "active_support/all"
require "digest"
require "json"

module ReaderExpressionConformance
  def self.run(plan)
    return plan if plan["unresolved"]
    rows = plan.fetch("sources")
    path = "lib/active_support/core_ext/object/blank.rb"
    gem = Gem.loaded_specs.fetch("activesupport")
    source = File.join(gem.full_gem_path, path)
    unless rows.fetch(path).values_at("gem", "sha256") == [gem.full_name, Digest::SHA256.file(source).hexdigest]
      return { unresolved: "different loaded Active Support presence sources" }
    end
    clock = Time.utc(2025, 1, 1)
    examples = {
      dispatch: Object.instance_method(:present?).source_location&.first == source,
      nil_absent: nil.present? == false,
      blank_absent: "".present? == false && " \t".present? == false,
      string_present: "text".present? == true,
      time_present: clock.present? == true,
      zoned_present: clock.in_time_zone("UTC").present? == true,
      integer_present: 0.present? == true,
      split_array: "one,two,".split(",") == %w[one two],
      split_empty: "".split(",").empty?,
      split_nil: raises?(NoMethodError) { nil.split(",") },
      difference_absent: difference(nil, nil, nil, 0).nil?,
      difference_value: difference(7, 7, 2, 0) == 5,
      difference_floor: difference(3, 3, 5, 0) == 0,
      difference_negative_floor: difference(1, 1, 6, -2) == -2,
      difference_missing_operand: raises?(TypeError) { difference(7, 7, nil, 0) },
      difference_reread: raises?(NoMethodError) { difference(7, nil, 2, 0) }
    }
    raise "Unexpected reader expression behavior #{examples}" unless examples.values.all?
    # The classes above define their own blank?; a plain object reads
    # Object's present? and blank?, as a reader that returns a record does.
    raise "A plain object was not present" unless Object.new.present? == true
    plan.merge(checks: examples)
  end

  def self.difference(initial, reread, operand, floor)
    initial.nil? ? nil : [reread - operand, floor].max
  end

  def self.raises?(type)
    yield
    false
  rescue type
    true
  end
end

puts JSON.pretty_generate(ReaderExpressionConformance.run(JSON.parse(File.binread(ARGV.fetch(0))))) if $PROGRAM_NAME == __FILE__
