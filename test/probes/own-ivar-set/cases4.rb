CR = "class Crate\n  def initialize = @x = 1\n  def v = @x\nend\n"
RS = "class Box\n  def reset = instance_variable_set(:@x, \"s\")\nend\n"
EX = "c = Crate.new; c.reset; c.v"
CASES = [
  ["T1 alias eval", CR + "module Kernel\n  alias ev1 eval\nend\nev1(\"Box = Crate\")\n" + RS, EX, "::Crate", "v"],
  ["T2 alias_method eval", CR + "module Kernel\n  alias_method :ev2, :eval\nend\nev2(\"Box = Crate\")\n" + RS, EX, "::Crate", "v"],
  ["T3 send computed", CR + "send([\"ev\", \"al\"].join, \"Box = Crate\")\n" + RS, EX, "::Crate", "v"],
  ["T4 send interpolated", CR + "e = \"al\"\n__send__(:\"ev\#{e}\", \"Box = Crate\")\n" + RS, EX, "::Crate", "v"],
  ["T5 alias const_set", CR + "class Module\n  alias cs5 const_set\nend\nObject.cs5(:Box, Crate)\n" + RS, EX, "::Crate", "v"],
  ["T6 instance_exec computed const_set", CR + "Object.instance_exec(:Box, Crate) { |n, c| const_set(n, c) }\n" + RS, EX, "::Crate", "v"],
  ["T7 alias_method via send", CR + "Module.send(:alias_method, :cs7, :const_set)\nObject.cs7(:Box, Crate)\n" + RS, EX, "::Crate", "v"],
  ["T8 wrapper def", CR + "class Module\n  def cs8(n, c) = const_set(n, c)\nend\nObject.cs8(:Box, Crate)\n" + RS, EX, "::Crate", "v"],
]
