# frozen_string_literal: true

# Runs tally and max_by on CRuby with the keys that Tally.lean prints: an
# empty input that the guard returns on, and nonempty ones as they are, with
# the counts cleared after the tally, and with an input whose empty? lies.
# It loads no gem and no application: the rule is about Ruby's own Array
# and Hash.

require_relative "../../conformance"

# An input whose empty? says false for no element, which the model's
# `lie` mode stands for.
class MisleadingArray < Array
  def empty? = false
end

Contracts::Conformance.run("tally", application: false) do |check|
  inputs = %w[- a ab ba abb baab].product(%w[plain clear lie]).to_h { |encoded, mode| ["#{encoded} #{mode}", [encoded, mode]] }
  check.cases(inputs) do |_key, (encoded, mode)|
    keys = encoded == "-" ? [] : encoded.chars
    keys = MisleadingArray.new(keys) if mode == "lie"
    if keys.empty?
      "guard"
    else
      counts = keys.tally
      counts.clear if mode == "clear"
      pair = counts.max_by { |_key, count| count }
      pair ? pair.map(&:to_s).join(" ") : "nil"
    end
  end
end
