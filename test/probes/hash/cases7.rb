Q0 = "class Q\n  def initialize = @h = { \"a\" => 1 }\n  def get = @h[\"b\"]\n  private def table = @h\nend\n"
P = ->(name, body) { [name, Q0 + "class Poke\n  def run(q)\n    #{body}\n  end\nend\n", "q = Q.new; Poke.new.run(q); q.get"] }
CASES = [
  P.("p1 send define_singleton_method", "q.send(:define_singleton_method, :t2) { table }\n    q.t2[\"b\"] = \"s\""),
  P.("p2 public_send define_singleton_method", "q.public_send(:define_singleton_method, :t2) { table }\n    q.t2[\"b\"] = \"s\""),
  P.("p3 singleton_class.define_method", "q.singleton_class.define_method(:t2) { table }\n    q.t2[\"b\"] = \"s\""),
  P.("p4 Q.define_method", "Q.define_method(:t2) { table }\n    q.t2[\"b\"] = \"s\""),
  P.("p5 computed send", "dm = :define_singleton_method\n    q.send(dm, :t2) { table }\n    q.t2[\"b\"] = \"s\""),
  P.("p6 method(:table)", "q.method(:table).call[\"b\"] = \"s\""),
  P.("p7 method(:table).to_proc", "q.method(:table).to_proc.()[\"b\"] = \"s\""),
  P.("p8 instance_method bind_call", "Q.instance_method(:table).bind_call(q)[\"b\"] = \"s\""),
  P.("p9 define_method with method obj", "q.define_singleton_method(:t2, q.method(:table))\n    q.t2[\"b\"] = \"s\""),
  P.("p10 Q.class_exec def", "Q.class_exec { def t2 = table }\n    q.t2[\"b\"] = \"s\""),
  P.("p11 alias_method via send", "Q.send(:alias_method, :t2, :table)\n    Q.send(:public, :t2)\n    q.t2[\"b\"] = \"s\""),
  P.("p12 extend module calling table", "m = Module.new { def t2 = table }\n    q.extend(m)\n    q.t2[\"b\"] = \"s\""),
  P.("p13 __send__", "q.__send__(:table)[\"b\"] = \"s\""),
  P.("p14 define_singleton_method alias", "Q.send(:alias_method, :dsm, :define_singleton_method) rescue Object.send(:alias_method, :dsm, :define_singleton_method)\n    q.dsm(:t2) { table }\n    q.t2[\"b\"] = \"s\""),
]
