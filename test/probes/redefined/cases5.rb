# [name, source, run-time expression, target]: the type written for the target must hold the value.
CASES = [
  ["K1 block param rebound", "class C\n  def x = 1\nend\n%i[to_s inspect].each { |n| binding.local_variable_set(:n, :define_method); C.send(n, :x) { 2 } }\n", "C.new.x", "C#x"],
  ["K2 block param rebound via instance_eval", "class C\n  def x = 1\nend\n%i[to_s].each { |n| instance_eval(\"n = :define_method\"); C.public_send(n, :x) { 2 } }\n", "C.new.x", "C#x"],
  ["K3 local sym then eval", "class C\n  def x = 1\nend\ndef go\n  f = :to_s\n  instance_eval(\"f = :define_method\")\n  C.public_send(f, :x) { 2 }\nend\ngo\n", "C.new.x", "C#x"],
  ["K4 ternary sym with modifier", "class C\n  def x = 1\nend\ndef go(c)\n  f = c ? :to_s : :inspect\n  C.public_send(f, :x) { 2 } if instance_eval(\"f = :define_method\")\nend\ngo(true)\n", "C.new.x", "C#x"],
  ["K5 block param, later block", "class C\n  def x = 1\nend\n%i[to_s].each { |n| [1].each { n = :define_method }; C.send(n, :x) { 2 } }\n", "C.new.x", "C#x"],
  ["K6 quiet tracepoint", "class C\n  def x = 1\nend\nTP = TracePoint.new(:line) { |tp| b = tp.binding; b.local_variable_set(:f, :define_method) if b.local_variable_defined?(:f) && b.local_variable_get(:f) == :to_s }\ndef go\n  f = :to_s\n  TP.enable\n  C.public_send(f, :x) { 2 }\nend\ngo\nTP.disable\n", "C.new.x", "C#x"],
]
