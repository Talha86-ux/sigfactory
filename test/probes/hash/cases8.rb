Q0 = "class Q\n  def initialize = @h = { \"a\" => 1 }\n  def get = @h[\"b\"]\n  private def table = @h\nend\n"
P = ->(name, body, pre = "") { [name, Q0 + pre + "class Poke\n  def run(q)\n    #{body}\n  end\nend\n", "q = Q.new; Poke.new.run(q); q.get"] }
CASES = [
  P.("r1 named module def calling table, extend", "q.extend(M2)\n    q.t2[\"b\"] = \"s\"", "module M2\n  def t2 = table\nend\n"),
  P.("r2 named module, Q.include", "Q.include(M2)\n    q.t2[\"b\"] = \"s\"", "module M2\n  def t2 = table\nend\n"),
  P.("r3 Module.new no block, send define_method", "m = Module.new\n    m.send(:define_method, :t2) { table }\n    q.extend(m)\n    q.t2[\"b\"] = \"s\""),
  P.("r4 Module.new.tap", "m = Module.new.tap { _1.define_method(:t2) { table } }\n    q.extend(m)\n    q.t2[\"b\"] = \"s\""),
  P.("r5 named module define_method", "q.extend(M3)\n    q.t2[\"b\"] = \"s\"", "module M3\n  define_method(:t2) { table }\nend\n"),
  P.("r6 class Q reopened public via alias in string", "Q.class_eval(\"alias t2 table; public :t2\")\n    q.t2[\"b\"] = \"s\""),
  P.("r7 subclass def calls table", "R.new.t3[\"b\"] = \"s\"; q.instance_variable_set(:@h, R.last)", "class R < Q\n  def t3 = (R.last = table)\n  class << self\n    attr_accessor :last\n  end\nend\n"),
]
