# [name, source, run-time expression, target]: the type written for the target must hold the value.
CASES = [
  ["CW1 control def", "class Box\n  def x = 1\nend\n", "Box.new.x", "::Box#x"],
  ["CW2 public_instance_method of define_method", "class Box\n  def x = 1\nend\nModule.public_instance_method(:define_method).bind_call(Box, :x) { \"s\" }\n", "Box.new.x", "::Box#x"],
  ["CW3 send of instance_method", "class Box\n  def x = 1\nend\nModule.send(:instance_method, :define_method).bind_call(Box, :x) { \"s\" }\n", "Box.new.x", "::Box#x"],
  ["CW4 send of public_instance_method", "class Box\n  def x = 1\nend\nModule.send(:public_instance_method, :define_method).bind_call(Box, :x) { \"s\" }\n", "Box.new.x", "::Box#x"]
].freeze
