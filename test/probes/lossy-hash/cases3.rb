# [name, source, run-time expression, target]: the type written for the target must hold the value.
CASES = [
  ["L10b own generic sig", {"probe.rb" => "class Box\n  def m(x) = pass({ \"a\" => x, \"b\" => 1 })\n  def pass(h) = h\nend\n", "sig/probe.rbs" => "class Box\n  def pass: [T] (T) -> T\nend\n"}, "Box.allocate.m(\"s\")", "::Box#m"],
  ["L20 each_pair", "class Box\n  def m(x) = { \"a\" => x, \"b\" => 1 }.each_pair { }\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L21 each_key", "class Box\n  def m(x) = { \"a\" => x, \"b\" => 1 }.each_key { }\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L22 local then tap", "class Box\n  def m(x)\n    h = { \"a\" => x, \"b\" => 1 }\n    h.tap { }\n  end\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L23 select!", "class Box\n  def m(x) = { \"a\" => x, \"b\" => 1 }.keep_if { true }\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L24 ivar write via tap", "class Box\n  def initialize(x) = @h = { \"a\" => x, \"b\" => 1 }.tap { }\n  def h = @h\nend\n", "Box.new(\"s\").h", "::Box#h"],
  ["L25 to_h", "class Box\n  def m(x) = { \"a\" => x, \"b\" => 1 }.to_h\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L26 compare_by_identity", "class Box\n  def m(x) = { \"a\" => x, \"b\" => 1 }.compare_by_identity\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L27 store", "class Box\n  def m(x)\n    h = { \"b\" => 1 }\n    h.store(\"a\", x)\n    h\n  end\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L28 index write", "class Box\n  def m(x)\n    h = { \"b\" => 1 }\n    h[\"a\"] = x\n    h\n  end\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
]
