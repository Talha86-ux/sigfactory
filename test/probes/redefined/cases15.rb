# [name, source, run-time expression, target]: the type written for the target must hold the value.
CASES = [
  ["AA1 send eval local", "class C\n  def x = 1\nend\nclass D; end\ns = \"class ::C; def x = 's'; end\"\nsend(:eval, s)\n", "C.new.x", "C#x"],
  ["AA2 binding.eval local", "class C\n  def x = 1\nend\nclass D; end\ns = \"class ::C; def x = 's'; end\"\nbinding.eval(s)\n", "C.new.x", "C#x"],
  ["AA3 TOPLEVEL_BINDING.eval local", "class C\n  def x = 1\nend\nclass D; end\ns = \"class ::C; def x = 's'; end\"\nTOPLEVEL_BINDING.eval(s)\n", "C.new.x", "C#x"],
  ["AA4 Kernel.eval local", "class C\n  def x = 1\nend\nclass D; end\ns = \"class ::C; def x = 's'; end\"\nKernel.eval(s)\n", "C.new.x", "C#x"],
  ["AA5 D.public_send class_eval local", "class C\n  def x = 1\nend\nclass D; end\ns = \"class ::C; def x = 's'; end\"\nD.public_send(:class_eval, s)\n", "C.new.x", "C#x"],
  ["AA6 D.module_eval heredoc interp", "class C\n  def x = 1\nend\nclass D; end\nn = \"x\"\nD.module_eval <<~R\n  class ::C; def \#{n} = 's'; end\nR\n", "C.new.x", "C#x"],
  ["AA7 instance_eval on object local", "class C\n  def x = 1\nend\nclass D; end\ns = \"class ::C; def x = 's'; end\"\nObject.new.instance_eval(s)\n", "C.new.x", "C#x"],
  ["AA8 eval with binding arg", "class C\n  def x = 1\nend\nclass D; end\ns = \"class ::C; def x = 's'; end\"\neval(s, binding)\n", "C.new.x", "C#x"],
  ["AA9 eval literal with interp in class D", "class C\n  def x = 1\nend\nclass D; end\nclass D\n  n = :x\n  eval(\"class ::C; def \#{n} = 's'; end\")\nend\n", "C.new.x", "C#x"],
  ["AA10 literal eval reopening ::C from D", "class C\n  def x = 1\nend\nclass D; end\nD.class_eval(\"class ::C; def x = 's'; end\")\n", "C.new.x", "C#x"],
  ["AA11 literal eval C.define_method from D", "class C\n  def x = 1\nend\nclass D; end\nD.instance_eval(\"C.define_method(:x) { 's' }\")\n", "C.new.x", "C#x"],
]
