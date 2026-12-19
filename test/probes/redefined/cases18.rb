# [name, source, run-time expression, target]: the type written for the target must hold the value.
CASES = [
  ["PQ1 send(:alias_method) then call", "class C\n  def x = 1\nend\nmodule M\n  def x = 's'\nend\nModule.send(:alias_method, :pp3, :prepend)\nC.pp3(M)\n", "C.new.x", "C#x"],
  ["PQ2 public_method(:prepend)", "class C\n  def x = 1\nend\nmodule M\n  def x = 's'\nend\nC.public_method(:prepend).call(M)\n", "C.new.x", "C#x"],
  ["PQ3 method(:prepend).to_proc", "class C\n  def x = 1\nend\nmodule M\n  def x = 's'\nend\nC.method(:prepend).to_proc.call(M)\n", "C.new.x", "C#x"],
  ["PQ4 send(:prepend_features) via public_send of send", "class C\n  def x = 1\nend\nmodule M\n  def x = 's'\nend\nM.public_send(:send, :prepend_features, C)\n", "C.new.x", "C#x"],
  ["PQ5 tap(&:prepend)? (M.tap)", "class C\n  def x = 1\nend\nmodule M\n  def x = 's'\nend\n[M].each(&C.method(:prepend))\n", "C.new.x", "C#x"],
  ["PQ6 instance_method(:prepend_features).bind_call", "class C\n  def x = 1\nend\nmodule M\n  def x = 's'\nend\nModule.instance_method(:prepend_features).bind_call(M, C)\n", "C.new.x", "C#x"],
  ["PQ7 alias in Module of prepend_features", "class C\n  def x = 1\nend\nmodule M\n  def x = 's'\nend\nclass Module\n  alias pf prepend_features\nend\nM.send(:pf, C)\n", "C.new.x", "C#x"],
  ["PQ8 define_method wrapper", "class C\n  def x = 1\nend\nmodule M\n  def x = 's'\nend\nclass Module\n  define_method(:pp4) { |m| prepend(m) }\nend\nC.pp4(M)\n", "C.new.x", "C#x"],
  ["PQ9 def wrapper in Module", "class C\n  def x = 1\nend\nmodule M\n  def x = 's'\nend\nclass Module\n  def pp5(m) = prepend(m)\nend\nC.pp5(M)\n", "C.new.x", "C#x"],
  ["PQ10 singleton_class.prepend on instance? control (C.new)", "class C\n  def x = 1\nend\nmodule M\n  def x = 's'\nend\nC.singleton_class.prepend(M)\n", "C.new.x", "C#x"],
  ["PQ11 control: def wrapper of define_method in Module", "class C\n  def x = 1\nend\nclass Module\n  def dm(n) = define_method(n) { 's' }\nend\nC.dm(:x)\n", "C.new.x", "C#x"],
  ["PQ12 alias pf prepend_features, direct call", "class C\n  def x = 1\nend\nmodule M\n  def x = 's'\nend\nclass Module\n  alias pf prepend_features\n  public :pf\nend\nM.pf(C)\n", "C.new.x", "C#x"],
  ["PQ13 alias pp prepend in Module, send", "class C\n  def x = 1\nend\nmodule M\n  def x = 's'\nend\nclass Module\n  alias pp6 prepend\nend\nC.send(:pp6, M)\n", "C.new.x", "C#x"],
]
