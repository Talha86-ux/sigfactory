# [name, source, run-time expression, target]: the type written for the target must hold the value.
CASES = [
  ["L0 literal alone", "class Box\n  def m(x) = { \"a\" => x, \"b\" => 1 }\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L1 merge arg", "class Box\n  def m(x) = {}.merge({ \"a\" => x, \"b\" => 1 })\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L2 push arg", "class Box\n  def m(x) = [].push([x, 1])\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L3 Array()", "class Box\n  def m(x) = Array([x, 1])\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L4 tap", "class Box\n  def m(x) = { \"a\" => x, \"b\" => 1 }.tap { }\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L5 itself", "class Box\n  def m(x) = { \"a\" => x, \"b\" => 1 }.itself\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L6 then", "class Box\n  def m(x) = [x, 1].then { _1 }\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L7 Hash[]", "class Box\n  def m(x) = Hash[{ \"a\" => x, \"b\" => 1 }]\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L8 freeze", "class Box\n  def m(x) = { \"a\" => x, \"b\" => 1 }.freeze\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L9 array literal concat", "class Box\n  def m(x) = [1] + [x, 1]\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
]
