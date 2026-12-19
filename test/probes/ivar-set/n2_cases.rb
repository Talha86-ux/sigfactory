# [name, source, run-time expression, target]: the type written for the target must hold the value.
CASES = [
  ["N27 direct static include", "class Box\n def initialize = @x = 1\n def v = @x\n def size = 1\nend\nclass Other\n def poke(box, which)\nbox.w\n end\nend\nmodule N\n  def w = @x = \"s\"\nend\nclass Box\n  include N\nend\n", "b = Box.new; Other.new.poke(b, :x); b.v", "Box#v"],
  ["N28 transitive in Box body", "class Box\n def initialize = @x = 1\n def v = @x\n def size = 1\nend\nclass Other\n def poke(box, which)\nbox.w\n end\nend\nmodule N\n  def w = @x = \"s\"\nend\nmodule M\n  include N\nend\nclass Box\n  include M\nend\n", "b = Box.new; Other.new.poke(b, :x); b.v", "Box#v"],
  ["N29 superclass module", "class Box\n def initialize = @x = 1\n def v = @x\n def size = 1\nend\nclass Other\n def poke(box, which)\nbox.w\n end\nend\nmodule N\n  def w = @x = \"s\"\nend\nclass Base\n  include N\nend\nclass Box2 < Base\nend\n", "b = Box.new; Other.new.poke(b, :x); b.v", "Box#v"],
]
