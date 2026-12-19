# [name, source, run-time expression, target]: the type written for the target must hold the value.
CASES = [
  ["L30 replace", "class Box\n  def m(x)\n    h = { \"b\" => 1 }\n    h.replace({ \"a\" => x, \"b\" => 1 })\n  end\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L31 merge! into typed", "class Box\n  def m(x)\n    h = { \"b\" => 1 }\n    h.merge!({ \"a\" => x })\n  end\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L32 update", "class Box\n  def m(x)\n    h = { \"b\" => 1 }\n    h.update({ \"a\" => x })\n    h\n  end\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L33 each_with_object memo", "class Box\n  def m(x) = [1].each_with_object({ \"a\" => x, \"b\" => 1 }) { }\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L34 inject memo", "class Box\n  def m(x) = [1].inject({ \"a\" => x, \"b\" => 1 }) { |a, _| a }\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L35 instance_eval self", "class Box\n  def m(x) = { \"a\" => x, \"b\" => 1 }.instance_eval { self }\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L36 yield_self", "class Box\n  def m(x) = { \"a\" => x, \"b\" => 1 }.yield_self { _1 }\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L37 Hash#merge into typed recv", "class Box\n  def m(x) = { \"b\" => 1 }.merge({ \"a\" => x })\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L38 store via each_pair copy", "class Box\n  def m(x)\n    h = { \"b\" => 1 }\n    { \"a\" => x }.each_pair { |k, v| h[k] = v }\n    h\n  end\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L39 ivar merge!", "class Box\n  def initialize(x)\n    @h = { \"b\" => 1 }\n    @h.merge!({ \"a\" => x })\n  end\n  def h = @h\nend\n", "Box.new(\"s\").h", "::Box#h"],
  ["L40 select returns lossy", "class Box\n  def m(x) = { \"a\" => x, \"b\" => 1 }.select { true }\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L41 to_a", "class Box\n  def m(x) = { \"a\" => x, \"b\" => 1 }.to_a\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L42 values", "class Box\n  def m(x) = { \"a\" => x, \"b\" => 1 }.values\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L43 dig", "class Box\n  def m(x) = { \"a\" => x, \"b\" => 1 }.fetch(\"a\")\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
]
