# [name, source, run-time expression, target]: the type written for the target must hold the value.
CASES = [
  ["J0", "class Box\n def initialize = @x = 1\n def v = @x\n def size = 1\nend\nclass Other\n def poke(box, which)\nbox.size\n end\nend\nmodule M\n  def w = @x = \"s\"\nend\n", "b = Box.new; Other.new.poke(b, :x); b.v", "Box#v"],
  ["J2", "class Box\n def initialize = @x = 1\n def v = @x\n def size = 1\nend\nclass Other\n def poke(box, which)\nBox.include(M)\nbox.w\n end\nend\nmodule M\n  def w = @x = \"s\"\nend\n", "b = Box.new; Other.new.poke(b, :x); b.v", "Box#v"],
  ["J3", "class Box\n def initialize = @x = 1\n def v = @x\n def size = 1\nend\nclass Other\n def poke(box, which)\nbox.extend(M)\nbox.w\n end\nend\nmodule M\n  def w = @x = \"s\"\nend\n", "b = Box.new; Other.new.poke(b, :x); b.v", "Box#v"],
  ["J4", "class Box\n def initialize = @x = 1\n def v = @x\n def size = 1\nend\nclass Other\n def poke(box, which)\nBox.class_eval(\"include M\")\nbox.w\n end\nend\nmodule M\n  def w = @x = \"s\"\nend\n", "b = Box.new; Other.new.poke(b, :x); b.v", "Box#v"],
  ["J5", "class Box\n def initialize = @x = 1\n def v = @x\n def size = 1\nend\nclass Other\n def poke(box, which)\nBox.send(:include, M)\nbox.w\n end\nend\nmodule M\n  def w = @x = \"s\"\nend\n", "b = Box.new; Other.new.poke(b, :x); b.v", "Box#v"],
  ["J7", "class Box\n def initialize = @x = 1\n def v = @x\n def size = 1\nend\nclass Other\n def poke(box, which)\nBox.define_method(:w, M.instance_method(:w))\nbox.w\n end\nend\nmodule M\n  def w = @x = \"s\"\nend\n", "b = Box.new; Other.new.poke(b, :x); b.v", "Box#v"],
  ["J8", "class Box\n def initialize = @x = 1\n def v = @x\n def size = 1\nend\nclass Other\n def poke(box, which)\nM.instance_method(:w).bind_call(box)\n end\nend\nmodule M\n  def w = @x = \"s\"\nend\n", "b = Box.new; Other.new.poke(b, :x); b.v", "Box#v"],
  ["J9", "class Box\n def initialize = @x = 1\n def v = @x\n def size = 1\nend\nclass Other\n def poke(box, which)\nbox.singleton_class.include(M)\nbox.w\n end\nend\nmodule M\n  def w = @x = \"s\"\nend\n", "b = Box.new; Other.new.poke(b, :x); b.v", "Box#v"],
  ["J10", "class Box\n def initialize = @x = 1\n def v = @x\n def size = 1\nend\nclass Other\n def poke(box, which)\nM.instance_method(:w).bind(box).call\n end\nend\nmodule M\n  def w = @x = \"s\"\nend\n", "b = Box.new; Other.new.poke(b, :x); b.v", "Box#v"],
]
