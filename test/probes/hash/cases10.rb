# Attacks on the hash-escape allowlist: the variable holds a
# literal hash touched only through reads, yet another path changes it.
QN = "class Q\n  def initialize = @h = { \"a\" => { \"x\" => 1 } }\n  def get = @h[\"a\"][\"y\"]\nend\n"
Q0 = "class Q\n  def initialize = @h = { \"a\" => 1 }\n  def get = @h[\"b\"]\nend\n"
T = "q = Q.new; Poke.new.run(q); q.get"
P = ->(name, q, body, pre = "") { [name, q + pre + "class Poke\n  def run(q)\n    #{body}\n  end\nend\n", T] }
CASES = [
  P.("t1 nested literal element mutated", QN, "q.inner[\"y\"] = \"s\"", "class Q\n  def inner = @h[\"a\"]\nend\n"),
  P.("t2 nested via values", QN, "q.vals.first[\"y\"] = \"s\"", "class Q\n  def vals = @h.values\nend\n"),
  P.("t3 ObjectSpace each_object", Q0, "ObjectSpace.each_object(Hash) { |h| h[\"b\"] = \"s\" if h.size == 1 && h[\"a\"] == 1 }"),
  P.("t4 subclass writes other literal", Q0, "nil", "class R < Q\n  def initialize = @h = { \"b\" => \"s\" }\nend\n").then { |n, s, _| [n, s, "R.new.get"] },
  P.("t5 dig into nested", QN, "q.dg[\"y\"] = \"s\"", "class Q\n  def dg = @h.dig(\"a\")\nend\n"),
]
