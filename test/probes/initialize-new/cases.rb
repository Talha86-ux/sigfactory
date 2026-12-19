# [name, source, run-time expression, target]: the type written for the target must hold the value.
# A subclass's own new, or a module extended into the class or a subclass,
# hands initialize what it passes to super, not what the caller of new passes.
CASES = [
  ["IN1 subclass new passes a literal", "class C\n  def initialize(v)\n    @v = v\n  end\n  def v = @v\nend\nclass S < C\n  def self.new(x) = super(\"s\")\nend\nclass U\n  def go = [C.new(1), S.new(2)]\nend\n", "S.new(2).v", "C#v"],
  ["IN2 subclass new converts the value", "class C\n  def initialize(v)\n    @v = v\n  end\n  def v = @v\nend\nclass S < C\n  def self.new(x) = super(x.to_s)\nend\nclass U\n  def go = [C.new(1), S.new(2)]\nend\n", "S.new(2).v", "C#v"],
  ["IN3 extended module new on the class", "module Maker\n  def new(x) = super(x.to_s)\nend\nclass C\n  extend Maker\n  def initialize(v)\n    @v = v\n  end\n  def v = @v\nend\nclass U\n  def go = C.new(1)\nend\n", "C.new(2).v", "C#v"],
  ["IN4 extended module new on a subclass", "module Maker\n  def new(x) = super(x.to_s)\nend\nclass C\n  def initialize(v)\n    @v = v\n  end\n  def v = @v\nend\nclass S < C\n  extend Maker\nend\nclass U\n  def go = [C.new(1), S.new(2)]\nend\n", "S.new(2).v", "C#v"],
  ["IN5 singleton class of a subclass reopened with new", "class C\n  def initialize(v)\n    @v = v\n  end\n  def v = @v\nend\nclass S < C\n  class << self\n    def new(x) = super(x.to_s)\n  end\nend\nclass U\n  def go = [C.new(1), S.new(2)]\nend\n", "S.new(2).v", "C#v"],
  ["IN6 control: plain subclass", "class C\n  def initialize(v)\n    @v = v\n  end\n  def v = @v\nend\nclass S < C\nend\nclass U\n  def go = [C.new(1), S.new(2)]\nend\n", "S.new(2).v", "C#v"]
].freeze
