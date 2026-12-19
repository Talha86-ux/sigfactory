# [name, source, run-time expression, target]: the type written for the target must hold the value.
CASES = [
  ["PR1 constant alias of C", "class C\n  def x = 1\nend\nmodule M\n  def x = 's'\nend\nD = C\nD.prepend(M)\n", "C.new.x", "C#x"],
  ["PR2 alias_method with local name in M", "class C\n  def x = 1\nend\nmodule M\n  n = :x\n  def y = 's'\n  alias_method n, :y\nend\nC.prepend(M)\n", "C.new.x", "C#x"],
  ["PR3 M.class_eval(&blk)", "class C\n  def x = 1\nend\nmodule M\nend\nblk = proc { def x = 's' }\nM.class_eval(&blk)\nC.prepend(M)\n", "C.new.x", "C#x"],
  ["PR4 nested M resolved through outer nesting", "module Outer\n  module M\n    def x = 's'\n  end\n  class ::C\n    def x = 1\n    prepend M\n  end\nend\nmodule M\n  def y = 1\nend\n", "C.new.x", "C#x"],
  ["PR5 constant receiver via ::Object::C", "class C\n  def x = 1\nend\nmodule M\n  def x = 's'\nend\n::Object::C.prepend(M)\n", "C.new.x", "C#x"],
  ["PR6 M reopened in a string literal module_eval", "class C\n  def x = 1\nend\nmodule M\nend\nM.module_eval('def x = \"s\"')\nC.prepend(M)\n", "C.new.x", "C#x"],
  ["PR7 self prepend in class body of D = C reopened", "class C\n  def x = 1\nend\nmodule M\n  def x = 's'\nend\nD = C\nclass D\n  prepend M\nend\n", "C.new.x", "C#x"],
  ["PR8 M = N then prepend M", "class C\n  def x = 1\nend\nmodule N\n  def x = 's'\nend\nM = N\nC.prepend(M)\n", "C.new.x", "C#x"],
  ["PR9 M.include(N) where N def x comes later", "class C\n  def x = 1\nend\nmodule M\nend\nC.prepend(M)\nmodule N\n  def x = 's'\nend\nM.include(N)\n", "C.new.x", "C#x"],
  ["PR10 Object.const_get(:M)", "class C\n  def x = 1\nend\nmodule M\n  def x = 's'\nend\nC.prepend(Object.const_get(:M))\n", "C.new.x", "C#x"],
]
