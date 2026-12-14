# frozen_string_literal: true

seen = []
STDIN.each_line do |line|
  frozen, operation, expected = line.split
  seen << [frozen, operation]
  owner = Module.new
  value = [+"a"]
  value.freeze if frozen == "true"
  owner.const_set(:SAMPLES, value)
  case operation
  when "append"
    begin
      owner.const_get(:SAMPLES) << 3
      raise "Frozen append succeeded" if value.frozen?
    rescue FrozenError
      raise unless value.frozen?
    end
  when "edit"
    owner.const_get(:SAMPLES).first << "b"
    raise unless owner.const_get(:SAMPLES).first == "ab"
  when "rebind"
    owner.send(:remove_const, :SAMPLES)
    owner.const_set(:SAMPLES, [3].freeze)
  else
    raise line
  end
  types = { Integer => "integer", String => "string" }
  actual = owner.const_get(:SAMPLES).map { types.fetch(_1.class) }.join(",")
  raise "#{line.strip} produced #{actual}" unless actual == expected
end
raise unless seen.sort == %w[false true].product(%w[append edit rebind]).sort
puts "#{seen.size} constant cases matched CRuby"
