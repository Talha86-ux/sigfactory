# frozen_string_literal: true

class MisleadingArray < Array
  def empty? = false
end

seen = []
STDIN.each_line do |line|
  encoded, mode, *expected = line.split
  keys = encoded == "-" ? [] : encoded.chars
  keys = MisleadingArray.new(keys) if mode == "lie"
  seen << [encoded, mode]
  actual = if keys.empty?
             ["guard"]
           else
             counts = keys.tally
             counts.clear if mode == "clear"
             pair = counts.max_by { |_key, count| count }
             pair ? pair.map(&:to_s) : ["nil"]
           end
  raise "#{line.strip} produced #{actual}" unless actual == expected
end
raise unless seen.sort == %w[- a ab ba abb baab].product(%w[plain clear lie]).sort
puts "#{seen.size} tally cases matched CRuby"
