# frozen_string_literal: true

class TicketAmount
  def render(value)
    return "three quarters" if value == 0.75

    rounded = (value * 10).round / 10.0
    rounded == rounded.floor ? rounded.to_i.to_s : rounded.to_s
  end
end

formatter = TicketAmount.new
special = { "alias" => 0.75, "inf" => Float::INFINITY, "nan" => Float::NAN, "overflow" => Float::MAX }
seen = []
STDIN.each_line do |line|
  key, kind, amount = line.split
  # The explicit alias case takes this branch before arithmetic.
  raise "Duplicate alias" if key == "3"
  seen << key
  value = special.fetch(key) { Integer(key) / 4.0 }
  expected = case kind
             when "alias" then "three quarters"
             when "integer" then amount
             when "tenths" then (Integer(amount) / 10.0).to_s
             when "raised" then :raised
             else raise line
             end
  actual = begin
    formatter.render(value)
  rescue FloatDomainError
    :raised
  end
  raise "#{line.strip}: #{actual}" unless actual == expected
end
raise unless seen.sort == %w[-9 -8 -7 -5 -1 0 1 4 5 9 alias inf nan overflow].sort
raise unless special.fetch("overflow").finite? && (special.fetch("overflow") * 10).infinite?
puts "#{seen.size} formatting cases matched CRuby. A finite operand overflowed during scaling."
