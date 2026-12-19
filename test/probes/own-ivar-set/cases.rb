# Each: [name, src, runtime expr that returns the read value, owner, method]
CASES = [
  ["Q0 control own", "class Box\n  def initialize = @x = 1\n  def v = @x\n  def reset = instance_variable_set(:@x, \"s\")\nend\n", "b = Box.new; b.reset; b.v", "::Box", "v"],
  ["Q1 module reader", "module Readable\n  def rv = @x\nend\nclass Box\n  include Readable\n  def initialize = @x = 1\n  def reset = instance_variable_set(:@x, \"s\")\nend\n", "b = Box.new; b.reset; b.rv", "::Readable", "rv"],
  ["Q2 lexical outer path", "module Outer\n  class Inner\n    def initialize = @x = 1\n    def v = @x\n  end\nend\nmodule Other\n  class Outer::Inner\n    def reset = instance_variable_set(:@x, \"s\")\n  end\nend\n", "b = Outer::Inner.new; b.reset; b.v", "::Outer::Inner", "v"],
  ["Q3 extend reader", "module Readable\n  def rv = @x\nend\nclass Box\n  def initialize = @x = 1\n  def reset = instance_variable_set(:@x, \"s\")\nend\n", "b = Box.new; b.extend(Readable); b.reset; b.rv", "::Readable", "rv"],
  ["Q4 override ivs on self", "class Crate\n  def initialize = @x = 1\n  def v = @x\nend\nclass Box\n  def initialize(c) = @c = c\n  def instance_variable_set(*) = @c.instance_variable_set(*)\n  def reset = instance_variable_set(:@x, \"s\")\nend\n", "c = Crate.new; Box.new(c).reset; c.v", "::Crate", "v"],
  ["Q5 module ivs override", "module Fwd\n  def instance_variable_set(*) = @c.instance_variable_set(*)\nend\nclass Crate\n  def initialize = @x = 1\n  def v = @x\nend\nclass Box\n  include Fwd\n  def initialize(c) = @c = c\n  def reset = instance_variable_set(:@x, \"s\")\nend\n", "c = Crate.new; Box.new(c).reset; c.v", "::Crate", "v"],
  ["Q6 nested class same name", "class Box\n  def initialize = @x = 1\n  def v = @x\nend\nmodule M\n  class ::Box\n    def reset = instance_variable_set(:@x, \"s\")\n  end\nend\n", "b = Box.new; b.reset; b.v", "::Box", "v"],
  ["Q7 superclass reader", "class Base\n  def v = @x\nend\nclass Box < Base\n  def initialize = @x = 1\n  def reset = instance_variable_set(:@x, \"s\")\nend\n", "b = Box.new; b.reset; b.v", "::Base", "v"],
  ["Q8 const alias reopen", "class Crate\n  def initialize = @x = 1\n  def v = @x\nend\nBox = Crate\nclass Box\n  def reset = instance_variable_set(:@x, \"s\")\nend\n", "c = Crate.new; c.reset; c.v", "::Crate", "v"],
]
