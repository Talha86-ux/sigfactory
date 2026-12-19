CR = "class Crate\n  def initialize = @x = 1\n  def v = @x\nend\n"
RS = "class Box\n  def reset = instance_variable_set(:@x, \"s\")\nend\n"
EX = "c = Crate.new; c.reset; c.v"
CASES = [
  ["W1 define_method from const_set", CR + "Module.define_method(:cs1, Module.instance_method(:const_set))\nObject.cs1(:Box, Crate)\n" + RS, EX, "::Crate", "v"],
  ["W2 Kernel eval bind_call", CR + "Kernel.instance_method(:eval).bind_call(self, \"Box = Crate\")\n" + RS, EX, "::Crate", "v"],
  ["W3 method(:const_set).to_proc", CR + "Object.method(:const_set).to_proc.call(:Box, Crate)\n" + RS, EX, "::Crate", "v"],
  ["W4 instance_exec &method", CR + "Object.instance_exec(:Box, Crate, &Object.method(:const_set))\n" + RS, EX, "::Crate", "v"],
]
