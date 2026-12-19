# [name, source, run-time expression, target]: the type written for the target must hold the value.
CASES = [
  ["I1 ISeq eval def", "class C\n  def x = 1\nend\nRubyVM::InstructionSequence.compile(\"class C; def x = 's'; end\").eval\n", "C.new.x", "C#x"],
  ["I2 ERB def", "class C\n  def x = 1\nend\nrequire \"erb\"\nERB.new(\"<% C.define_method(:x) { 's' } %>\").result\n", "C.new.x", "C#x"],
]
