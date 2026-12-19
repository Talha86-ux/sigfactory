# [name, source, run-time expression, target]: the type written for the target must hold the value.
CASES = [
  ["R0", "module N\n  def w = @x = \"s\"\nend\nclass Box\n  def initialize = @x = 1\n  def v = @x\nend\n", "Box.new.v", "Box#v"],
  ["R2 module via superclass", "module N\n  def w = @x = \"s\"\nend\nclass Base\n  include N\nend\nclass Box < Base\n  def initialize = @x = 1\n  def v = @x\nend\n", "b = Box.new; b.w; b.v", "Box#v"],
  ["R3 module in subclass", "module N\n  def w = @x = \"s\"\nend\nclass Box\n  def initialize = @x = 1\n  def v = @x\nend\nclass Sub < Box\n  include N\nend\n", "b = Sub.new; b.w; b.v", "Box#v"],
  ["R4 subclass def writes", "class Box\n  def initialize = @x = 1\n  def v = @x\nend\nclass Sub < Box\n  def w = @x = \"s\"\nend\n", "b = Sub.new; b.w; b.v", "Box#v"],
  ["R5 Base reopened later", "module N\n  def w = @x = \"s\"\nend\nclass Base\nend\nclass Box < Base\n  def initialize = @x = 1\n  def v = @x\nend\nclass Base\n  include N\nend\n", "b = Box.new; b.w; b.v", "Box#v"],
]
