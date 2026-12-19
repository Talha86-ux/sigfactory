# [name, source, run-time expression, target]: the type written for the target must hold the value.
CASES = [
  ["Y1 def_delegator interpolated", "require \"forwardable\"\nclass Box\n  extend Forwardable\n  def_delegator :to_s, :to_s, :\"ab\#{}ort\"\n  def m(x)\n    v = [1, nil].last or abort\n    v\n  end\nend\n", "Box.new.m(false)", "::Box#m"],
  ["Y2 attr_reader interpolated", "class Box\n  attr_reader :\"ab\#{}ort\"\n  def m(x)\n    v = [1, nil].last or abort\n    v\n  end\nend\n", "Box.new.m(false)", "::Box#m"],
  ["Y3 Struct member interpolated", "class Box < Struct.new(:\"ex\#{}it\")\n  def m(x)\n    v = [1, nil].last or exit\n    v\n  end\nend\n", "Box.new.m(false)", "::Box#m"],
  ["Y4 def_delegators splat of interpolated", "require \"forwardable\"\nclass Box\n  extend Forwardable\n  def_delegators :to_s, *[:\"ab\#{}ort\"]\n  def m(x)\n    v = [1, nil].last or abort\n    v\n  end\nend\n", "Box.new.m(false)", "::Box#m"],
  ["Y5 alias_method interpolated", "class Box\n  def other(*) = \"s\"\n  alias_method :\"ra\#{}ise\", :other\n  def m(x)\n    v = [1, nil].last or raise\n    v\n  end\nend\n", "Box.new.m(false)", "::Box#m"],
  ["Y6 Data member interpolated (control)", "class Box < Data.define(:\"ex\#{}it\")\n  def m(x)\n    v = [1, nil].last or exit\n    v\n  end\nend\n", "Box.new.m(false)", "::Box#m"],
  ["Y7 def_delegator with dsym via constant", "require \"forwardable\"\nNAME = \"ab\" + \"ort\"\nclass Box\n  extend Forwardable\n  def_delegator :to_s, :to_s, NAME\n  def m(x)\n    v = [1, nil].last or abort\n    v\n  end\nend\n", "Box.new.m(false)", "::Box#m"],
]
