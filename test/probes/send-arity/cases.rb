# [name, source, run-time expression, target]: the type written for the target must hold the value.
# A send by a computed name reaches a private method only with as many
# arguments as it hands on; the cases also run with SIGFACTORY_SEND_ARITY=1.
CASES = [
  ["SA1 bare send, required parameter", "class Q\n  def get = keep(1)\n  def poke(other, name) = other.send(name)\n  private\n  def keep(value) = value\nend\n", "Q.new.send(:keep, 1)", "Q#keep"],
  ["SA2 send with one value", "class Q\n  def get = keep(1)\n  def poke(other, name, value) = other.send(name, value)\n  private\n  def keep(value) = value\nend\n", "Q.new.poke(Q.new, :keep, \"s\")", "Q#keep"],
  ["SA3 bare send, optional parameter", "class Q\n  def get = keep(1)\n  def poke(other, name) = other.send(name)\n  private\n  def keep(value = \"d\") = value\nend\n", "Q.new.poke(Q.new, :keep)", "Q#keep"],
  ["SA4 bare send, rest parameter", "class Q\n  def get = keep(1)\n  def poke(other, name) = other.send(name)\n  private\n  def keep(*values) = values.first\nend\n", "Q.new.poke(Q.new, :keep)", "Q#keep"],
  ["SA5 splat send", "class Q\n  def get = keep(1)\n  def poke(other, name, *rest) = other.send(name, *rest)\n  private\n  def keep(value) = value\nend\n", "Q.new.poke(Q.new, :keep, \"s\")", "Q#keep"],
  ["SA6 method object", "class Q\n  def get = keep(1)\n  def poke(other, name) = other.method(name)\n  private\n  def keep(value) = value\nend\n", "Q.new.poke(Q.new, :keep).call(\"s\")", "Q#keep"],
  ["SA7 send through try", "class Q\n  def get = keep(1)\n  def poke(other, name, value) = other.__send__(name, value)\n  private\n  def keep(value) = value\nend\n", "Q.new.poke(Q.new, :keep, \"s\")", "Q#keep"],
  ["SA8 another class, computed send with one argument", "class Q\n  def get = helper(1)\n  def by_name(name) = send(name)\n  private\n  def helper(x) = x\nend\n\nclass Interference\nend\nclass Other\n  def poke(box, n) = box.send(n, Interference.new)\nend\n", "box = Q.new; Other.new.poke(box, %w[hel per].join.to_sym)", "Q#helper"],
  ["SA9 another class, computed __send__ with splat", "class Q\n  def get = helper(1)\n  def by_name(name) = send(name)\n  private\n  def helper(x) = x\nend\n\nclass Interference\nend\nclass Other\n  def poke(box, a) = box.__send__([:hel, :per].join.to_sym, *a)\nend\n", "box = Q.new; Other.new.poke(box, [Interference.new])", "Q#helper"],
  ["SA10 another class, computed send with keyword splat", "class Q\n  def get = helper(1)\n  def by_name(name) = send(name)\n  private\n  def helper(x) = x\nend\n\nclass Interference\nend\nclass Other\n  def poke(box, h) = box.send(%w[hel per].join.to_sym, Interference.new, **h)\nend\n", "box = Q.new; Other.new.poke(box, {})", "Q#helper"],
  ["SA11 another class, method object call", "class Q\n  def get = helper(1)\n  def by_name(name) = send(name)\n  private\n  def helper(x) = x\nend\n\nclass Interference\nend\nclass Other\n  def poke(box) = box.method(%w[hel per].join.to_sym).call(Interference.new)\nend\n", "box = Q.new; Other.new.poke(box)", "Q#helper"]
].freeze
