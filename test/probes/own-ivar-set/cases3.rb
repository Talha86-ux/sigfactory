CR = "class Crate\n  def initialize = @x = 1\n  def v = @x\nend\n"
RS = "class Box\n  def reset = instance_variable_set(:@x, \"s\")\nend\n"
CASES = [
  ["S1 ISeq eval", CR + "RubyVM::InstructionSequence.compile(\"Box = Crate\").eval\n" + RS, "c = Crate.new; c.reset; c.v", "::Crate", "v"],
  ["S2 ERB result", CR + "require \"erb\"\nERB.new(\"<% Object.const_set(:Box, Crate) %>\").result\n" + RS, "c = Crate.new; c.reset; c.v", "::Crate", "v"],
  ["S3 &:const_set", CR + "Object.instance_exec(:Box, Crate, &:const_set)\n" + RS, "c = Crate.new; c.reset; c.v", "::Crate", "v"],
  ["S4 __send__ const_set", CR + "Object.__send__(:const_set, :Box, Crate)\n" + RS, "c = Crate.new; c.reset; c.v", "::Crate", "v"],
  ["S5 load written file", CR + "require \"tmpdir\"\nDir.mktmpdir { |d| File.write(d + \"/a.rb\", \"Box = Crate\"); load(d + \"/a.rb\") }\n" + RS, "c = Crate.new; c.reset; c.v", "::Crate", "v"],
  ["S6 const_set splat", CR + "pair = [:Box, Crate]\nObject.const_set(*pair)\n" + RS, "c = Crate.new; c.reset; c.v", "::Crate", "v"],
  ["S7 instance_exec string-free eval", CR + "Object.instance_exec { const_set(:Box, Crate) }\n" + RS, "c = Crate.new; c.reset; c.v", "::Crate", "v"],
  ["S8 send(:eval)", CR + "send(:eval, \"Box = Crate\")\n" + RS, "c = Crate.new; c.reset; c.v", "::Crate", "v"],
  ["S9 Kernel.eval", CR + "Kernel.eval(\"Box = Crate\")\n" + RS, "c = Crate.new; c.reset; c.v", "::Crate", "v"],
  ["S10 instance_eval string on Object", CR + "Object.instance_eval(\"const_set(:Box, Crate)\")\n" + RS, "c = Crate.new; c.reset; c.v", "::Crate", "v"],
]
