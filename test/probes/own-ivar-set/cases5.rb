CR = "class Crate\n  def initialize = @x = 1\n  def v = @x\nend\n"
RS = "class Box\n  def reset = instance_variable_set(:@x, \"s\")\nend\n"
EX = "c = Crate.new; c.reset; c.v"
CASES = [
  ["U1 bind_call alias_method", CR + "Module.instance_method(:alias_method).bind_call(Kernel, :ev1, :eval)\nev1(\"Box = Crate\")\n" + RS, EX, "::Crate", "v"],
  ["U2 module_eval block alias", CR + "Kernel.module_eval { alias ev2 eval }\nev2(\"Box = Crate\")\n" + RS, EX, "::Crate", "v"],
  ["U3 define_method from instance_method", CR + "Kernel.define_method(:ev3, Kernel.instance_method(:eval))\nev3(\"Box = Crate\")\n" + RS, EX, "::Crate", "v"],
  ["U4 refinement alias", CR + "module R4\n  refine Kernel do\n    alias ev4 eval\n  end\nend\nusing R4\nev4(\"Box = Crate\")\n" + RS, EX, "::Crate", "v"],
  ["U5 singleton alias", CR + "class << Object\n  alias cs5 const_set\nend\nObject.cs5(:Box, Crate)\n" + RS, EX, "::Crate", "v"],
  ["U6 Object.const_set via then", CR + "Object.then { _1.const_set(:Box, Crate) }\n" + RS, EX, "::Crate", "v"],
]
