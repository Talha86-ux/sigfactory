# [name, source, run-time expression, target]: the type written for the target must hold the value.
CASES = [
  ["Z1 Target = flag", "class C\n  def x = 1\nend\nclass D; end\nT1 = ENV[\"NOPE\"] ? D : C\nT1.define_method(:x) { 's' }\n", "C.new.x", "C#x"],
  ["Z2 Object.const_set", "class C\n  def x = 1\nend\nclass D; end\nObject.const_set(:T2, C)\nT2.define_method(:x) { 's' }\n", "C.new.x", "C#x"],
  ["Z3 const_set string name", "class C\n  def x = 1\nend\nclass D; end\nObject.const_set(\"T3\", C)\nT3.class_eval { def x = 's' }\n", "C.new.x", "C#x"],
  ["Z4 send const_set", "class C\n  def x = 1\nend\nclass D; end\nObject.send(:const_set, :T4, C)\nT4.define_method(:x) { 's' }\n", "C.new.x", "C#x"],
  ["Z5 multiple assignment", "class C\n  def x = 1\nend\nclass D; end\nT5, T6 = C, D\nT5.define_method(:x) { 's' }\n", "C.new.x", "C#x"],
  ["Z6 for loop target", "class C\n  def x = 1\nend\nclass D; end\nfor T7 in [C] do end\nT7.define_method(:x) { 's' }\n", "C.new.x", "C#x"],
  ["Z7 module const_set", "class C\n  def x = 1\nend\nclass D; end\nmodule M; end\nM.const_set(:T8, C)\nM::T8.define_method(:x) { 's' }\n", "C.new.x", "C#x"],
  ["Z8 rescue target", "class C\n  def x = 1\nend\nclass D; end\nbegin\n  raise \"e\"\nrescue => T9\nend\nC.define_method(:x) { 's' }\n", "C.new.x", "C#x"],
  ["Z9 const_set computed name", "class C\n  def x = 1\nend\nclass D; end\nn = :T10\nObject.const_set(n, C)\nT10.define_method(:x) { 's' }\n", "C.new.x", "C#x"],
  ["Z10 eval string const", "class C\n  def x = 1\nend\nclass D; end\neval(\"T11 = C\")\nT11.define_method(:x) { 's' }\n", "C.new.x", "C#x"],
  ["Z11 const_set then class reopen", "class C\n  def x = 1\nend\nclass D; end\nObject.const_set(:T12, C)\nclass T12\n  def x = 's'\nend\n", "C.new.x", "C#x"],
  ["Z12 assigned then class reopen", "class C\n  def x = 1\nend\nclass D; end\nT13 = C\nclass T13\n  def x = 's'\nend\n", "C.new.x", "C#x"],
  ["Z13 assigned then reopen via module_eval", "class C\n  def x = 1\nend\nclass D; end\nT14 = C\nT14.module_eval(\"def x = 's'\")\n", "C.new.x", "C#x"],
]
