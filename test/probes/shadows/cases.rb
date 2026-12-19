# [name, source, run-time expression, target]: the type written for the target must hold the value.
CASES = [
  ["P0 control def", "class A100\n  def title = \"t\"\n  def label = title\n  def num = 42\nend\nclass B100 < A100\nend\nclass B100\n  def title = 42\nend\n", "B100.new.label", "A100#label"],
  ["P1 alias dm define_method", "class A101\n  def title = \"t\"\n  def label = title\n  def num = 42\nend\nclass B101 < A101\nend\nclass Module\n  alias dm101 define_method\nend\nB101.dm101(:title) { 42 }\n", "B101.new.label", "A101#label"],
  ["P2 alias_method define_method", "class A102\n  def title = \"t\"\n  def label = title\n  def num = 42\nend\nclass B102 < A102\nend\nclass Module\n  alias_method :dm102, :define_method\nend\nB102.dm102(:title) { 42 }\n", "B102.new.label", "A102#label"],
  ["P3 alias class_eval string", "class A103\n  def title = \"t\"\n  def label = title\n  def num = 42\nend\nclass B103 < A103\nend\nclass Module\n  alias ce103 class_eval\nend\nB103.ce103(\"def title = 42\")\n", "B103.new.label", "A103#label"],
  ["P4 alias eval", "class A104\n  def title = \"t\"\n  def label = title\n  def num = 42\nend\nclass B104 < A104\nend\nmodule Kernel\n  alias ev104 eval\nend\nev104(\"class B104; def title = 42; end\")\n", "B104.new.label", "A104#label"],
  ["P5 alias keyword in class body", "class A105\n  def title = \"t\"\n  def label = title\n  def num = 42\nend\nclass B105 < A105\nend\nclass B105\n  alias title num\nend\n", "B105.new.label", "A105#label"],
  ["P6 alias keyword in class_eval", "class A106\n  def title = \"t\"\n  def label = title\n  def num = 42\nend\nclass B106 < A106\nend\nB106.class_eval do\n  alias title num\nend\n", "B106.new.label", "A106#label"],
  ["P7 alias_method on singleton then call", "class A107\n  def title = \"t\"\n  def label = title\n  def num = 42\nend\nclass B107 < A107\nend\nB107.singleton_class.alias_method(:dm107, :define_method)\nB107.dm107(:title) { 42 }\n", "B107.new.label", "A107#label"],
  ["P8 define_method via alias of send", "class A108\n  def title = \"t\"\n  def label = title\n  def num = 42\nend\nclass B108 < A108\nend\nclass Object\n  alias sd108 send\nend\nB108.sd108(:define_method, :title) { 42 }\n", "B108.new.label", "A108#label"],
  ["P9 Module#include of module with def", "class A109\n  def title = \"t\"\n  def label = title\n  def num = 42\nend\nclass B109 < A109\nend\nmodule N109\n  def title = 42\nend\nB109.include(N109)\n", "B109.new.label", "A109#label"],
  ["P10 prepend into B", "class A110\n  def title = \"t\"\n  def label = title\n  def num = 42\nend\nclass B110 < A110\nend\nmodule N110\n  def title = 42\nend\nB110.prepend(N110)\n", "B110.new.label", "A110#label"],
  ["P11 extend object", "class A111\n  def title = \"t\"\n  def label = title\n  def num = 42\nend\nclass B111 < A111\nend\nmodule N111\n  def title = 42\nend\nclass B111\n  def self.new(*) = super.extend(N111)\nend\n", "B111.new.label", "A111#label"],
]
