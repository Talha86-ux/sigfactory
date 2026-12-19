# [name, source, run-time expression, target]: the type written for the target must hold the value.
CASES = [
  ["AB1 top eval literal C.define_method", "class C\n  def x = 1\nend\nclass D; end\neval(\"C.define_method(:x) { 's' }\")\n", "C.new.x", "C#x"],
  ["AB2 D.class_eval literal C.define_method", "class C\n  def x = 1\nend\nclass D; end\nD.class_eval(\"C.define_method(:x) { 's' }\")\n", "C.new.x", "C#x"],
  ["AB3 D.instance_eval literal C.define_method", "class C\n  def x = 1\nend\nclass D; end\nD.instance_eval(\"C.define_method(:x) { 's' }\")\n", "C.new.x", "C#x"],
  ["AB4 D.instance_eval literal C.class_eval block", "class C\n  def x = 1\nend\nclass D; end\nD.instance_eval(\"C.class_eval { def x = 's' }\")\n", "C.new.x", "C#x"],
  ["AB5 plain C.define_method", "class C\n  def x = 1\nend\nclass D; end\nC.define_method(:x) { 's' }\n", "C.new.x", "C#x"],
  ["AB6 D.instance_eval block C.define_method", "class C\n  def x = 1\nend\nclass D; end\nD.instance_eval { C.define_method(:x) { 's' } }\n", "C.new.x", "C#x"],
]
