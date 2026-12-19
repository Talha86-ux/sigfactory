# [name, source, run-time expression, target]: the type written for the target must hold the value.
CASES = [
  ["P12 include in class body", "class A200\n  def title = \"t\"\n  def label = title\n  def num = 42\nend\nclass B200 < A200\nend\nmodule N200\n  def title = 42\nend\nclass B200\n  include N200\nend\n", "B200.new.label", "A200#label"],
  ["P13 prepend in class body", "class A201\n  def title = \"t\"\n  def label = title\n  def num = 42\nend\nclass B201 < A201\nend\nmodule N201\n  def title = 42\nend\nclass B201\n  prepend N201\nend\n", "B201.new.label", "A201#label"],
  ["P14 attr_reader shadows", "class A202\n  def title = \"t\"\n  def label = title\n  def num = 42\nend\nclass B202 < A202\nend\nclass B202\n  attr_reader :title\n  def initialize = @title = 42\nend\n", "B202.new.label", "A202#label"],
  ["P15 define_method in body", "class A203\n  def title = \"t\"\n  def label = title\n  def num = 42\nend\nclass B203 < A203\nend\nclass B203\n  define_method(:title) { 42 }\nend\n", "B203.new.label", "A203#label"],
  ["P16 alias_method in body", "class A204\n  def title = \"t\"\n  def label = title\n  def num = 42\nend\nclass B204 < A204\nend\nclass B204\n  alias_method :title, :num\nend\n", "B204.new.label", "A204#label"],
  ["P17 delegate-like Forwardable", "class A205\n  def title = \"t\"\n  def label = title\n  def num = 42\nend\nclass B205 < A205\nend\nrequire \"forwardable\"\nclass B205\n  extend Forwardable\n  def_delegator :num, :to_i, :title\nend\n", "B205.new.label", "A205#label"],
  ["P18 Struct-like attr_accessor", "class A206\n  def title = \"t\"\n  def label = title\n  def num = 42\nend\nclass B206 < A206\nend\nclass B206\n  attr_accessor :title\n  def initialize = self.title = 42\nend\n", "B206.new.label", "A206#label"],
]
