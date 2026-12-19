# [name, source, run-time expression, target]: the type written for the target must hold the value.
CASES = [
  ["X1 send(:define_method, :raise)", "class Box\n  send(:define_method, :raise) { |*| \"s\" }\n  def m(x)\n    v = [1, nil].last or raise\n    v\n  end\nend\n", "Box.new.m(false)", "::Box#m"],
  ["X2 attr_reader :abort", "class Box\n  attr_reader :abort\n  def m(x)\n    v = [1, nil].last or abort\n    v\n  end\nend\n", "Box.new.m(false)", "::Box#m"],
  ["X3 Struct member exit", "class Box < Struct.new(:exit)\n  def m(x)\n    v = [1, nil].last or exit\n    v\n  end\nend\n", "Box.new.m(false)", "::Box#m"],
  ["X4 undef raise + method_missing", "class Box\n  undef_method :raise\n  def method_missing(*) = \"s\"\n  def m(x)\n    v = [1, nil].last or raise\n    v\n  end\nend\n", "Box.new.m(false)", "::Box#m"],
  ["X5 Kernel.send(:alias_method, :exit, :to_s)", "Kernel.send(:alias_method, :exit, :object_id)\nclass Box\n  def m(x)\n    v = [1, nil].last or exit\n    v\n  end\nend\n", "Box.new.m(false)", "::Box#m"],
  ["X6 public_send define_method", "class Box\n  public_send(:define_method, :throw) { |*| \"s\" }\n  def m(x)\n    v = [1, nil].last or throw(:t)\n    v\n  end\nend\n", "Box.new.m(false)", "::Box#m"],
  ["X7 attr_accessor :fail", "class Box\n  attr_accessor :fail\n  def m(x)\n    v = [1, nil].last or fail\n    v\n  end\nend\n", "Box.new.m(false)", "::Box#m"],
  ["X8 def_delegator", "require \"forwardable\"\nclass Box\n  extend Forwardable\n  def_delegator :to_s, :to_s, :abort\n  def m(x)\n    v = [1, nil].last or abort\n    v\n  end\nend\n", "Box.new.m(false)", "::Box#m"],
  ["X9 Data member", "class Box < Data.define(:exit)\n  def m(x)\n    v = [1, nil].last or exit\n    v\n  end\nend\n", "Box.new.m(false)", "::Box#m"],
  ["X10 instance_exec define_method via binding", "class Box\n  instance_exec { define_method(:raise) { |*| \"s\" } }\n  def m(x)\n    v = [1, nil].last or raise\n    v\n  end\nend\n", "Box.new.m(false)", "::Box#m"],
  ["X11 send(:alias_method)", "class Box\n  def other(*) = \"s\"\n  send(:alias_method, :raise, :other)\n  def m(x)\n    v = [1, nil].last or raise\n    v\n  end\nend\n", "Box.new.m(false)", "::Box#m"],
]
