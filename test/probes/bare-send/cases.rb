# [name, source, run-time expression, target]: the type written for the target must hold the value.
# A send that passes only a computed name reaches no definer itself, but
# what it returns, or a method_missing it reaches, may define one.
BARE_SEND_SOURCE = "class A\n  def title = \"t\"\n  def label = title\nend\nclass B < A\nend\n"
CASES = [
  ["BS1 control", "#{BARE_SEND_SOURCE}B.send([:name].first)\n", "B.new.label", "::A#label"],
  ["BS2 singleton class returned", "#{BARE_SEND_SOURCE}$o = B.new\n$o.send([:singleton_class].first).send(:define_method, :title) { 1 }\n", "$o.label", "::A#label"],
  ["BS3 superclass returned", "#{BARE_SEND_SOURCE}class C < B\nend\nC.send([:superclass].first).class_eval { def title = 1 }\n", "C.new.label", "::A#label"],
  ["BS4 binding returned", "#{BARE_SEND_SOURCE}B.send([:binding].first).eval(\"class B; def title = 1; end\")\n", "B.new.label", "::A#label"],
  ["BS5 method_missing defines", "#{BARE_SEND_SOURCE}class B\n  def method_missing(name) = self.class.define_method(:title) { 1 }\n  def respond_to_missing?(*) = true\nend\nB.new.send([:zz].first)\n", "B.new.label", "::A#label"],
  ["BS6 class returned", "#{BARE_SEND_SOURCE}B.new.send([:class].first).define_method(:title) { 1 }\n", "B.new.label", "::A#label"],
["BS8 foreign affix", "#{BARE_SEND_SOURCE}B.new.send(\"#{[:x].first}=\", 1) rescue nil\n", "B.new.label", "::A#label"],
["BS9 runner affix", "#{BARE_SEND_SOURCE}B.send(\"define_#{[:method].first}\", :title) { 1 }\n", "B.new.label", "::A#label"],
["BS10 setter defines", "#{BARE_SEND_SOURCE}class B\n  def x=(v)\n    self.class.define_method(:title) { v }\n  end\nend\nB.new.send(\"#{[:x].first}=\", 1)\n", "B.new.label", "::A#label"],
["BS11 eval affix", "#{BARE_SEND_SOURCE}B.send(:\"#{[:class].first}_eval\", \"def title = 1\")\n", "B.new.label", "::A#label"],
["BS12 passed-on control", "#{BARE_SEND_SOURCE}class Wrap < BasicObject\n  def initialize(t) = @t = t\n  def method_missing(name, *args, **kw, &blk) = @t.send(name, *args, **kw, &blk)\nend\n", "B.new.label", "::A#label"],
["BS13 passed-on definer", "#{BARE_SEND_SOURCE}class Wrap < BasicObject\n  def initialize(t) = @t = t\n  def method_missing(name, *args, **kw, &blk) = @t.send(name, *args, **kw, &blk)\nend\nWrap.new(B).define_method(:title) { 1 }\n", "B.new.label", "::A#label"],
["BS14 passed-on computed definer", "#{BARE_SEND_SOURCE}class Wrap < BasicObject\n  def initialize(t) = @t = t\n  def method_missing(name, *args, **kw, &blk) = @t.send(name, *args, **kw, &blk)\nend\nWrap.new(B).send([:define_method].first, :title) { 1 }\n", "B.new.label", "::A#label"],
  ["BS7 raised definer", "#{BARE_SEND_SOURCE}begin\n  B.send([:define_method].first)\nrescue ArgumentError\nend\n", "B.new.label", "::A#label"]
].freeze
