# [name, source, run-time expression, target]: the type written for the target must hold the value.
CASES = [
  ["R9 Kernel.raise reopened", "module Kernel\n  def self.raise(*) = \"s\"\nend\nclass Box\n  def m(x)\n    v = [1, nil].last or Kernel.raise\n    v\n  end\nend\n", "Box.new.m(false)", "::Box#m"],
  ["R14 Kernel module_function raise", "module Kernel\n  module_function\n  def raise(*) = \"s\"\nend\nclass Box\n  def m(x)\n    v = [1, nil].last or raise\n    v\n  end\nend\n", "Box.new.m(false)", "::Box#m"],
  ["R15 prepend raise", "module Quit2\n  def raise(*) = \"s\"\nend\nclass Box\n  prepend Quit2\n  def m(x)\n    v = [1, nil].last or raise\n    v\n  end\nend\n", "Box.new.m(false)", "::Box#m"],
  ["R16 extend self raise", "class Box\n  def m(x)\n    extend(Module.new { def raise(*) = \"s\" })\n    v = [1, nil].last or raise\n    v\n  end\nend\n", "Box.new.m(false)", "::Box#m"],
  ["R17 Kernel reopen plain def raise", "module Kernel\n  def raise(*) = \"s\"\nend\nclass Box\n  def m(x)\n    v = [1, nil].last or raise\n    v\n  end\nend\n", "Box.new.m(false)", "::Box#m"],
  ["E17 Kernel reopen plain def exit", "module Kernel\n  def exit(*) = \"s\"\nend\nclass Box\n  def m(x)\n    v = [1, nil].last or exit\n    v\n  end\nend\n", "Box.new.m(false)", "::Box#m"],
  ["E19 Object reopen def abort", "class Object\n  def abort(*) = \"s\"\nend\nclass Box\n  def m(x)\n    v = [1, nil].last or abort\n    v\n  end\nend\n", "Box.new.m(false)", "::Box#m"],
  ["E20 Kernel reopen throw", "module Kernel\n  def throw(*) = \"s\"\nend\nclass Box\n  def m(x)\n    v = [1, nil].last or throw(:t)\n    v\n  end\nend\n", "Box.new.m(false)", "::Box#m"],
]
