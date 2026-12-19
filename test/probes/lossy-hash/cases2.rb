# [name, source, run-time expression, target]: the type written for the target must hold the value.
CASES = [
  ["L10 own generic sig", {"probe.rb" => "class Box\n  def m(x) = pass({ \"a\" => x, \"b\" => 1 })\n  def pass(h) = h\nend\n", "sig/probe.rbs" => "class Box\n  def m: (untyped) -> untyped\n  def pass: [T] (T) -> T\nend\n"}, "Box.allocate.m(\"s\")", "::Box#m"],
  ["L11 array tap", "class Box\n  def m(x) = [x, 1].tap { }\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L12 each returns self", "class Box\n  def m(x) = [x, 1].each { }\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L13 hash each", "class Box\n  def m(x) = { \"a\" => x, \"b\" => 1 }.each { }\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L14 sort_by!", "class Box\n  def m(x) = [x, 1].select! { true } || []\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L15 dup", "class Box\n  def m(x) = [x, 1].dup\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L16 compact", "class Box\n  def m(x) = [x, 1].compact\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L17 to_a", "class Box\n  def m(x) = [x, 1].to_a\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L18 reverse", "class Box\n  def m(x) = [x, 1].reverse\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L19 Kernel#then on hash", "class Box\n  def m(x) = { \"a\" => x, \"b\" => 1 }.then { _1 }\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
]
