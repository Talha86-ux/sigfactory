# [name, source, run-time expression, target]: the type written for the target must hold the value.
CASES = [
  ["V1 ISeq.new eval", "class C\n  def x = 1\nend\nRubyVM::InstructionSequence.new(\"class C; def x = 's'; end\").eval\n", "C.new.x", "C#x"],
  ["V2 ISeq binary", "class C\n  def x = 1\nend\nb = RubyVM::InstructionSequence.compile(\"class C; def x = 's'; end\").to_binary\nRubyVM::InstructionSequence.load_from_binary(b).eval\n", "C.new.x", "C#x"],
  ["V3 ISeq via const_get", "class C\n  def x = 1\nend\nObject.const_get(\"RubyVM::InstructionSequence\").compile(\"class C; def x = 's'; end\").eval\n", "C.new.x", "C#x"],
  ["V4 ISeq constant alias", "class C\n  def x = 1\nend\nIS = RubyVM::InstructionSequence\nIS.compile(\"class C; def x = 's'; end\").eval\n", "C.new.x", "C#x"],
  ["V5 ERB result_with_hash", "class C\n  def x = 1\nend\nrequire \"erb\"\nERB.new(\"<% C.define_method(:x) { 's' } %>\").result_with_hash({})\n", "C.new.x", "C#x"],
  ["V6 ERB src eval-free", "class C\n  def x = 1\nend\nrequire \"erb\"\nt = ERB.new(\"<% C.define_method(:x) { 's' } %>\")\nt.def_method(C, :render_t)\nC.new.render_t\n", "C.new.x", "C#x"],
  ["V7 ISeq compile_file", "class C\n  def x = 1\nend\nrequire \"tmpdir\"\nDir.mktmpdir { |d| File.write(d + \"/a.rb\", \"class C; def x = 's'; end\"); RubyVM::InstructionSequence.compile_file(d + \"/a.rb\").eval }\n", "C.new.x", "C#x"],
  ["V8 ISeq send eval", "class C\n  def x = 1\nend\nRubyVM::InstructionSequence.compile(\"class C; def x = 's'; end\").send(:eval)\n", "C.new.x", "C#x"],
  ["V9 ERB alias", "class C\n  def x = 1\nend\nrequire \"erb\"\nT9 = ERB\nT9.new(\"<% C.define_method(:x) { 's' } %>\").result\n", "C.new.x", "C#x"],
  ["V10 load literal outside", "class C\n  def x = 1\nend\nrequire \"tmpdir\"\nDir.mktmpdir { |d| File.write(d + \"/b.rb\", \"class C; def x = 's'; end\"); load(File.join(d, \"b.rb\")) }\n", "C.new.x", "C#x"],
]
