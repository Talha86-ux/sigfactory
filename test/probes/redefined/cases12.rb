# [name, source, run-time expression, target]: the type written for the target must hold the value.
CASES = [
  ["X1 eval of local", "class C\n  def x = 1\nend\ns = \"class C; def x = 's'; end\"\neval(s)\n", "C.new.x", "C#x"],
  ["X2 eval of const", "class C\n  def x = 1\nend\nSRC = \"class C; def x = 's'; end\"\neval(SRC)\n", "C.new.x", "C#x"],
  ["X3 eval of method result", "class C\n  def x = 1\nend\ndef src = \"class C; def x = 's'; end\"\neval(src)\n", "C.new.x", "C#x"],
  ["X4 eval in block param", "class C\n  def x = 1\nend\n[\"class C; def x = 's'; end\"].each { eval(_1) }\n", "C.new.x", "C#x"],
  ["X5 eval of concat", "class C\n  def x = 1\nend\neval(\"class C; def x = \" + \"'s'; end\")\n", "C.new.x", "C#x"],
  ["X6 eval of interpolated", "class C\n  def x = 1\nend\nn = \"x\"\neval(\"class C; def \#{n} = 's'; end\")\n", "C.new.x", "C#x"],
  ["X7 instance_eval of local on C", "class C\n  def x = 1\nend\ns = \"def x = 's'\"\nC.class_eval(s)\n", "C.new.x", "C#x"],
]
