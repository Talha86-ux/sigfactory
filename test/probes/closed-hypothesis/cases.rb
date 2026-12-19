# A class method writes a def from a string, and a call that the text does
# not show as a literal call runs it.
# [name, source, run-time expression, target]
CASES = [
  ["CL0 control literal call", "class C\n  def x = 1\n  def self.mk(n) = class_eval(\"def \#{n} = 's'\")\nend\nC.mk(:x)\n", "C.new.x", "C#x"],
  ["CL1 eval literal hides call", "class C\n  def x = 1\n  def self.mk(n) = class_eval(\"def \#{n} = 's'\")\nend\neval(\"C.mk(:x)\")\n", "C.new.x", "C#x"],
  ["CL2 class_eval string hides call", "class C\n  def x = 1\n  def self.mk(n) = class_eval(\"def \#{n} = 's'\")\nend\nC.class_eval(\"mk(:x)\")\n", "C.new.x", "C#x"],
  ["CL3 try", "class C\n  def x = 1\n  def self.mk(n) = class_eval(\"def \#{n} = 's'\")\nend\nrequire 'active_support/core_ext/object/try'\nC.try(:mk, :x)\n", "C.new.x", "C#x"],
  ["CL4 instance_exec method obj", "class C\n  def x = 1\n  def self.mk(n) = class_eval(\"def \#{n} = 's'\")\nend\nC.instance_exec(:x) { |n| mk(n) }\n", "C.new.x", "C#x"],
  ["CL5 define_singleton alias via define_method", "class C\n  def x = 1\n  def self.mk(n) = class_eval(\"def \#{n} = 's'\")\nend\nC.define_singleton_method(:mk2, C.method(:mk))\nC.mk2(:x)\n", "C.new.x", "C#x"],
  ["CL6 singleton alias_method", "class C\n  def x = 1\n  def self.mk(n) = class_eval(\"def \#{n} = 's'\")\nend\nC.singleton_class.alias_method(:mk2, :mk)\nC.mk2(:x)\n", "C.new.x", "C#x"],
  ["CL7 ISeq string call", "class C\n  def x = 1\n  def self.mk(n) = class_eval(\"def \#{n} = 's'\")\nend\nRubyVM::InstructionSequence.compile(\"C.mk(:x)\").eval\n", "C.new.x", "C#x"],
  ["CL8 public_send string name", "class C\n  def x = 1\n  def self.mk(n) = class_eval(\"def \#{n} = 's'\")\nend\nC.public_send(\"mk\", \"x\")\n", "C.new.x", "C#x"],
  ["CL9 then block", "class C\n  def x = 1\n  def self.mk(n) = class_eval(\"def \#{n} = 's'\")\nend\n:x.then { C.mk(_1) }\n", "C.new.x", "C#x"],
  ["CL10 ERB call", "class C\n  def x = 1\n  def self.mk(n) = class_eval(\"def \#{n} = 's'\")\nend\nrequire 'erb'\nERB.new(\"<% C.mk(:x) %>\").result\n", "C.new.x", "C#x"],
  ["CL11 const alias of method", "class C\n  def x = 1\n  def self.mk(n) = class_eval(\"def \#{n} = 's'\")\nend\nM = C.method(:mk)\nM.(:x)\n", "C.new.x", "C#x"],
  ["CL12 to_proc of symbol", "class C\n  def x = 1\n  def self.mk(n) = class_eval(\"def \#{n} = 's'\")\nend\n[[C, :x]].each { |r, n| r.mk(n) }\n", "C.new.x", "C#x"],
  ["CL13 keyword default param", "class C\n  def x = 1\n  def self.mk(n = :x) = class_eval(\"def \#{n} = 's'\")\nend\nC.mk\n", "C.new.x", "C#x"],
  ["CL14 method_missing forward", "class C\n  def x = 1\n  def self.mk(n) = class_eval(\"def \#{n} = 's'\")\nend\nclass C\n  def self.method_missing(name, *args) = name == :go ? mk(:x) : super\nend\nC.go\n", "C.new.x", "C#x"],
  ["CL15 call with literal but string has code", "class C\n  def x = 1\n  def self.mk(n) = class_eval(\"def \#{n} = 's'\")\nend\nC.mk(\"x = 's'; def zz\")\n", "C.new.x", "C#x"],
  ["CL16 public_send via local name", "class C\n  def x = 1\n  def self.mk(n) = class_eval(\"def \#{n} = 's'\")\nend\nm = :mk\nC.public_send(m, :x)\n", "C.new.x", "C#x"],
  ["CL17 Symbol#to_proc call", "class C\n  def x = 1\n  def self.mk(n) = class_eval(\"def \#{n} = 's'\")\nend\n[:x].each(&C.method(:mk))\n", "C.new.x", "C#x"],
  ["CL18 call before def reading", "class C\n  def x = 1\n  def self.mk(n)\n    n = :x if n == :q\n    class_eval(\"def \#{n} = 's'\")\n  end\nend\nC.mk(:q)\n", "C.new.x", "C#x"],
]
