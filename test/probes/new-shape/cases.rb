# [name, source, run-time expression, target]: the type written for the target must hold the value.
# A new the checker cannot resolve, on a receiver that may hold any class,
# runs an initialize only if its arguments bind to its parameters; the
# cases also run with SIGFACTORY_NEW_SHAPE=1.
CASES = [
  ["NS1 one value cannot fill two", "class C\n  def initialize(a, b)\n    @a = a\n  end\n  def a = @a\nend\nclass U\n  def go = C.new(1, 2)\n  def any(k) = k.new(\"s\")\nend\n", "C.new(1, 2).a", "C#a"],
  ["NS2 two values fill two", "class C\n  def initialize(a, b)\n    @a = a\n  end\n  def a = @a\nend\nclass U\n  def go = C.new(1, 2)\n  def any(k) = k.new(\"s\", 3)\nend\n", "U.new.any(C).a", "C#a"],
  ["NS3 keywords to a method with none fill one", "class C\n  def initialize(a)\n    @a = a\n  end\n  def a = @a\nend\nclass U\n  def go = C.new(1)\n  def any(k) = k.new(x: 2)\nend\n", "U.new.any(C).a", "C#a"],
  ["NS4 a splat may fill any", "class C\n  def initialize(a, b)\n    @a = a\n  end\n  def a = @a\nend\nclass U\n  def go = C.new(1, 2)\n  def any(k, args) = k.new(*args)\nend\n", "U.new.any(C, [\"s\", 3]).a", "C#a"],
  ["NS5 keyword splat may fill keywords", "class C\n  def initialize(a:)\n    @a = a\n  end\n  def a = @a\nend\nclass U\n  def go = C.new(a: 1)\n  def any(k, h) = k.new(**h)\nend\n", "U.new.any(C, { a: \"s\" }).a", "C#a"],
  ["NS6 the keyword it names", "class C\n  def initialize(a:)\n    @a = a\n  end\n  def a = @a\nend\nclass U\n  def go = C.new(a: 1)\n  def any(k) = k.new(a: \"s\")\nend\n", "U.new.any(C).a", "C#a"],
  ["NS7 a keyword rest takes another name", "class C\n  def initialize(a, **rest)\n    @a = a\n  end\n  def a = @a\nend\nclass U\n  def go = C.new(1)\n  def any(k) = k.new(\"s\", z: 1)\nend\n", "U.new.any(C).a", "C#a"],
  ["NS8 an optional one takes a second value", "class C\n  def initialize(a, b = 0)\n    @a = a\n  end\n  def a = @a\nend\nclass U\n  def go = C.new(1)\n  def any(k) = k.new(\"s\", 2)\nend\n", "U.new.any(C).a", "C#a"],
  ["NS9 a subclass's new passes the right count", "class C\n  def initialize(a, b)\n    @a = a\n  end\n  def a = @a\nend\nclass S < C\n  def self.new(x) = super(x, 0)\nend\nclass U\n  def go = C.new(1, 2)\n  def any(k) = k.new(\"s\")\nend\n", "U.new.any(S).a", "C#a"],
  ["NS10 a hash value written as keywords in braces", "class C\n  def initialize(a, b)\n    @a = a\n  end\n  def a = @a\nend\nclass U\n  def go = C.new(1, 2)\n  def any(k) = k.new({ x: 1 }, \"s\")\nend\n", "U.new.any(C).a", "C#a"]
].freeze
