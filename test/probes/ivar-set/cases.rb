# [name, source, run-time expression, target]: the type written for the target must hold the value.
CASES = [
  ["E0", "class Box\n def initialize = @x = 1\n def v = @x\n def size = 1\nend\nclass Other\n def poke(box, which)\nbox.instance_variable_set(:@x, \"s\")\n end\nend\n", "b = Box.new; Other.new.poke(b, :x); b.v", "Box#v"],
  ["E1", "class Box\n def initialize = @x = 1\n def v = @x\n def size = 1\nend\nclass Other\n def poke(box, which)\nm = \"instance_\" + \"variable_set\"\nbox.method(:send).call(m, :@x, \"s\")\n end\nend\n", "b = Box.new; Other.new.poke(b, :x); b.v", "Box#v"],
  ["E2", "class Box\n def initialize = @x = 1\n def v = @x\n def size = 1\nend\nclass Other\n def poke(box, which)\nm = \"instance_\" + \"variable_set\"\nbox.public_send(:send, m, :@x, \"s\")\n end\nend\n", "b = Box.new; Other.new.poke(b, :x); b.v", "Box#v"],
  ["E3", "class Box\n def initialize = @x = 1\n def v = @x\n def size = 1\nend\nclass Other\n def poke(box, which)\nm = \"instance_\" + \"variable_set\"\n:send.to_proc.call(box, m, :@x, \"s\")\n end\nend\n", "b = Box.new; Other.new.poke(b, :x); b.v", "Box#v"],
  ["E4", "class Box\n def initialize = @x = 1\n def v = @x\n def size = 1\nend\nclass Other\n def poke(box, which)\nbox.instance_eval(\"@x = 's'\")\n end\nend\n", "b = Box.new; Other.new.poke(b, :x); b.v", "Box#v"],
  ["E5", "class Box\n def initialize = @x = 1\n def v = @x\n def size = 1\nend\nclass Other\n def poke(box, which)\nbox.instance_eval { binding }.eval(\"@x = 's'\")\n end\nend\n", "b = Box.new; Other.new.poke(b, :x); b.v", "Box#v"],
  ["E6", "class Box\n def initialize = @x = 1\n def v = @x\n def size = 1\nend\nclass Other\n def poke(box, which)\nbox.bad\n end\nend\n", "b = Box.new; Other.new.poke(b, :x); b.v", "Box#v"],
  ["E7", "class Box\n def initialize = @x = 1\n def v = @x\n def size = 1\nend\nclass Other\n def poke(box, which)\nbox.instance_eval { @x = \"s\" }\n end\nend\n", "b = Box.new; Other.new.poke(b, :x); b.v", "Box#v"],
  ["E8", "class Box\n def initialize = @x = 1\n def v = @x\n def size = 1\nend\nclass Other\n def poke(box, which)\nbox.instance_exec(\"s\") { |s| @x = s }\n end\nend\n", "b = Box.new; Other.new.poke(b, :x); b.v", "Box#v"],
  ["E9", "class Box\n def initialize = @x = 1\n def v = @x\n def size = 1\nend\nclass Other\n def poke(box, which)\nm = \"instance_\" + \"variable_set\"\nbox.send(:__send__, m, :@x, \"s\")\n end\nend\n", "b = Box.new; Other.new.poke(b, :x); b.v", "Box#v"],
  ["E10", "class Box\n def initialize = @x = 1\n def v = @x\n def size = 1\nend\nclass Other\n def poke(box, which)\nBox.class_eval(\"def z = @x = 's'\")\nbox.z\n end\nend\n", "b = Box.new; Other.new.poke(b, :x); b.v", "Box#v"],
  ["E11", "class Box\n def initialize = @x = 1\n def v = @x\n def size = 1\nend\nclass Other\n def poke(box, which)\nbox.instance_eval(\"instance_\" + \"variable_set(:@x, 's')\")\n end\nend\n", "b = Box.new; Other.new.poke(b, :x); b.v", "Box#v"],
]
