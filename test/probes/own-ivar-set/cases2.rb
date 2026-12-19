CR = "class Crate\n  def initialize = @x = 1\n  def v = @x\nend\n"
RS = "class Box\n  def reset = instance_variable_set(:@x, \"s\")\nend\n"
CASES = [
  ["R1 eval const write", CR + "eval(\"Box = Crate\")\n" + RS, "c = Crate.new; c.reset; c.v", "::Crate", "v"],
  ["R2 core alias Queue", "class Thread::Queue\n  def put = @x = 1\n  def v = @x\nend\nclass Queue\n  def reset = instance_variable_set(:@x, \"s\")\nend\n", "q = Thread::Queue.new; q.put; q.reset; q.v", "::Thread::Queue", "v"],
  ["R3 method(:const_set)", CR + "Object.method(:const_set).call(:Box, Crate)\n" + RS, "c = Crate.new; c.reset; c.v", "::Crate", "v"],
  ["R4 public_send const_set", CR + "Object.public_send(:const_set, :Box, Crate)\n" + RS, "c = Crate.new; c.reset; c.v", "::Crate", "v"],
  ["R5 instance_eval const", CR + "Object.instance_eval { const_set(:Box, Crate) }\n" + RS, "c = Crate.new; c.reset; c.v", "::Crate", "v"],
  ["R6 class_eval string", CR + "Object.class_eval(\"Box = Crate\")\n" + RS, "c = Crate.new; c.reset; c.v", "::Crate", "v"],
  ["R7 core alias Mutex", "class Thread::Mutex\n  def put = @x = 1\n  def v = @x\nend\nclass Mutex\n  def reset = instance_variable_set(:@x, \"s\")\nend\n", "q = Thread::Mutex.new; q.put; q.reset; q.v", "::Thread::Mutex", "v"],
  ["R8 binding local const", CR + "TOPLEVEL_BINDING.eval(\"Box = Crate\")\n" + RS, "c = Crate.new; c.reset; c.v", "::Crate", "v"],
]
