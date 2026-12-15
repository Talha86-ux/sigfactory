# frozen_string_literal: true

# Runs each case the Lean model prints on CRuby: sampling a nonempty
# character range, sampling an empty range, joining an empty range, and
# nested mapped joins. It loads nothing but Ruby, and no application.

require_relative "../../conformance"

Contracts::Conformance.run("string_builders", application: false) do |check|
  letters = ("a".."z").to_a
  empty = ("z".."a").to_a
  random = Random.new(17)

  check.holds("a..z has 26 single-character strings") { letters.size == 26 && letters.all? { _1.instance_of?(String) } }

  inputs = {
    "nonempty_sample" => -> { letters.sample(random:) },
    "empty_sample" => -> { empty.sample },
    "empty_join" => -> { empty.join },
    "joined_groups" => -> {
      results = (1..12).map { (1..3).map { (1..3).map { letters.sample(random:) }.join }.join("-") }
      check.holds("every sampled letter comes from the alphabet") { results.all? { _1.delete("-").chars.all? { |c| letters.include?(c) } } }
      check.holds("nested joins match the expected shape") { results.all? { _1.instance_of?(String) && _1.match?(/\A[a-z]{3}(?:-[a-z]{3}){2}\z/) } }
      results.first
    }
  }

  check.cases(inputs) do |_key, run|
    value = check.observing { run.call }
    case value
    when String then "string"
    when Array then "array"
    when nil then "none"
    else value.class.name
    end
  end
end
