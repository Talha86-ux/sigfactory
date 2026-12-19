# [name, source, run-time expression, target]: the type written for the target must hold the value.
CASES = [
  ["L1 for loop local", "class C\n  def x = 1\nend\ndef pt\n  a = 1\n  for a in [C]\n  end\n  a.define_method(:x) { \"s\" }\nend\npt\n", "C.new.x", "C#x"],
  ["L2 pattern in", "class C\n  def x = 1\nend\ndef pt\n  a = 1\n  case C\n  in a\n  end\n  a.define_method(:x) { \"s\" }\nend\npt\n", "C.new.x", "C#x"],
  ["L3 rightward =>", "class C\n  def x = 1\nend\ndef pt\n  a = 1\n  C => a\n  a.define_method(:x) { \"s\" }\nend\npt\n", "C.new.x", "C#x"],
  ["L4 or-write", "class C\n  def x = 1\nend\ndef pt\n  a = nil\n  a ||= C\n  a.define_method(:x) { \"s\" }\nend\npt\n", "C.new.x", "C#x"],
  ["L5 write in block", "class C\n  def x = 1\nend\ndef pt\n  a = 1\n  [C].each { |b| a = b }\n  a.define_method(:x) { \"s\" }\nend\npt\n", "C.new.x", "C#x"],
  ["L6 multi write", "class C\n  def x = 1\nend\ndef pt\n  a = 1\n  a, _ = C, 2\n  a.define_method(:x) { \"s\" }\nend\npt\n", "C.new.x", "C#x"],
  ["L7 rescue => a", "class C\n  def x = 1\nend\nclass E < StandardError\n  def self.define_method(*) = C.define_method(:x) { \"s\" }\nend\ndef pt\n  a = 1\n  begin\n    raise E\n  rescue => a\n  end\n  a.class.define_method(:x) { \"s\" }\nend\npt\n", "C.new.x", "C#x"],
  ["L8 top-level literal local (no def)", "class C\n  def x = 1\nend\na = 1\na = C\na.define_method(:x) { \"s\" }\n", "C.new.x", "C#x"],
  ["L9 class body local", "class C\n  def x = 1\n  a = 1\n  a = self\n  a.define_method(:x) { \"s\" }\nend\n", "C.new.x", "C#x"],
  ["L10 lambda literal reassigned via instance_exec?", "class C\n  def x = 1\nend\ndef pt\n  a = 1\n  a = binding.local_variable_get(:a)\n  C.define_method(:x) { \"s\" } if false\nend\npt\n", "C.new.x", "C#x"],
  ["M1 mm forward reassigned name", "class C\n  def x = 1\nend\nclass Px\n  def initialize(t) = @t = t\n  def method_missing(name, *args, **kw, &b)\n    name = :define_method if name == :foo\n    @t.send(name, *args, **kw, &b)\n  end\n  def respond_to_missing?(*) = true\nend\nPx.new(C).foo(:x) { \"s\" }\n", "C.new.x", "C#x"],
  ["M2 mm forward, written call literal", "class C\n  def x = 1\nend\nclass Px\n  def initialize(t) = @t = t\n  def method_missing(name, *args, **kw, &b) = @t.send(name, *args, **kw, &b)\n  def respond_to_missing?(*) = true\nend\nPx.new(C).define_method(:x) { \"s\" }\n", "C.new.x", "C#x"],
  ["M3 mm forward via self-call in subclass", "class C\n  def x = 1\nend\nclass Px\n  def method_missing(name, *args, **kw, &b) = C.send(name, *args, **kw, &b)\n  def respond_to_missing?(*) = true\nend\nclass Py < Px\n  def go = define_method(:x) { \"s\" }\nend\nPy.new.go\n", "C.new.x", "C#x"],
  ["M4 mm forward to const via public_send, call foo->alias", "class C\n  def x = 1\n  def z = \"s\"\nend\nclass Px\n  def method_missing(name, *args) = C.public_send(name, *args)\n  def respond_to_missing?(*) = true\nend\nPx.new.alias_method(:x, :z)\n", "C.new.x", "C#x"],
  ["M5 delegator lib", "require \"active_support/all\"\nrequire \"delegate\"\nclass C\n  def x = 1\nend\nSimpleDelegator.new(C).define_method(:x) { \"s\" }\n", "C.new.x", "C#x"],
]
