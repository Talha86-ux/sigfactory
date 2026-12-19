# [name, source, run-time expression, target]: the type written for the target must hold the value.
CASES = [
  ["W1 binding.eval", "class C\n  def x = 1\nend\nbinding.eval(\"class C; def x = 's'; end\")\n", "C.new.x", "C#x"],
  ["W2 TOPLEVEL_BINDING.eval", "class C\n  def x = 1\nend\nTOPLEVEL_BINDING.eval(\"class C; def x = 's'; end\")\n", "C.new.x", "C#x"],
  ["W3 Kernel.method(:eval).call", "class C\n  def x = 1\nend\nKernel.method(:eval).call(\"class C; def x = 's'; end\")\n", "C.new.x", "C#x"],
  ["W4 ISeq method(:eval)", "class C\n  def x = 1\nend\nRubyVM::InstructionSequence.compile(\"class C; def x = 's'; end\").method(:eval).call\n", "C.new.x", "C#x"],
  ["W5 ERB run", "class C\n  def x = 1\nend\nrequire \"erb\"\nERB.new(\"<% C.define_method(:x) { 's' } %>\").run\n", "C.new.x", "C#x"],
  ["W6 ERB src eval", "class C\n  def x = 1\nend\nrequire \"erb\"\neval(ERB.new(\"<% C.define_method(:x) { 's' } %>\").src)\n", "C.new.x", "C#x"],
  ["W7 instance_eval string on C", "class C\n  def x = 1\nend\nC.class_exec { eval(\"def x = 's'\") }\n", "C.new.x", "C#x"],
  ["W8 ISeq compile then tap eval", "class C\n  def x = 1\nend\nRubyVM::InstructionSequence.compile(\"class C; def x = 's'; end\").tap(&:eval)\n", "C.new.x", "C#x"],
  ["W9 ERB public_send result", "class C\n  def x = 1\nend\nrequire \"erb\"\nERB.new(\"<% C.define_method(:x) { 's' } %>\").public_send(:result)\n", "C.new.x", "C#x"],
  ["W10 ERB subclass", "class C\n  def x = 1\nend\nrequire \"erb\"\nclass MyErb < ERB; end\nMyErb.new(\"<% C.define_method(:x) { 's' } %>\").result\n", "C.new.x", "C#x"],
  ["W11 ISeq local alias", "class C\n  def x = 1\nend\ni = RubyVM::InstructionSequence\ni.compile(\"class C; def x = 's'; end\").eval\n", "C.new.x", "C#x"],
  ["W12 ISeq compile_prism", "class C\n  def x = 1\nend\nRubyVM::InstructionSequence.compile_prism(\"class C; def x = 's'; end\").eval\n", "C.new.x", "C#x"],
  ["W13 ERB result(binding)", "class C\n  def x = 1\nend\nrequire \"erb\"\nt = ERB.new(\"<% C.define_method(:x) { 's' } %>\")\nt.result(binding)\n", "C.new.x", "C#x"],
  ["W14 eval via then", "class C\n  def x = 1\nend\n\"class C; def x = 's'; end\".then { eval(_1) }\n", "C.new.x", "C#x"],
  ["W15 Binding alias", "class C\n  def x = 1\nend\nb = binding\nb.public_send(:eval, \"class C; def x = 's'; end\")\n", "C.new.x", "C#x"],
]
