# [name, source, run-time expression, target]: the type written for the target must hold the value.
CASES = [
  ["Y1 D.class_eval of local reopening C", "class C\n  def x = 1\nend\nclass D; end\ns = \"class ::C; def x = 's'; end\"\nD.class_eval(s)\n", "C.new.x", "C#x"],
  ["Y2 class D body eval of local", "class C\n  def x = 1\nend\nclass D; end\nclass D\n  s = \"class ::C; def x = 's'; end\"\n  eval(s)\nend\n", "C.new.x", "C#x"],
  ["Y3 D.instance_eval of local", "class C\n  def x = 1\nend\nclass D; end\ns = \"class ::C; def x = 's'; end\"\nD.instance_eval(s)\n", "C.new.x", "C#x"],
  ["Y4 D.class_eval of local with C.class_eval inside", "class C\n  def x = 1\nend\nclass D; end\ns = \"C.class_eval { def x = 's' }\"\nD.class_eval(s)\n", "C.new.x", "C#x"],
  ["Y5 eval of local define_method", "class C\n  def x = 1\nend\nclass D; end\ns = \"C.define_method(:x) { 's' }\"\neval(s)\n", "C.new.x", "C#x"],
]
