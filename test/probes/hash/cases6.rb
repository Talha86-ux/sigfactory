Q0 = "class Q\n  def initialize = @h = { \"a\" => 1 }\n  def get = @h[\"b\"]\n  private def table = @h\nend\n"
P = ->(name, body) { [name, Q0 + "class Poke\n  def run(q)\n    #{body}\n  end\nend\n", "q = Q.new; Poke.new.run(q); q.get"] }
CASES = [
  P.("o1 instance_exec block", "q.instance_exec { table }[\"b\"] = \"s\""),
  P.("o2 Q.send public", "Q.send(:public, :table)\n    q.table[\"b\"] = \"s\""),
  P.("o3 Q.class_eval public", "Q.class_eval { public :table }\n    q.table[\"b\"] = \"s\""),
  P.("o4 singleton public", "q.singleton_class.send(:public, :table)\n    q.table[\"b\"] = \"s\""),
  P.("o5 method(:send).call", "q.method(:send).call(:table)[\"b\"] = \"s\""),
  P.("o6 public_send after module_eval public", "Q.module_eval(\"public :table\")\n    q.public_send(:table)[\"b\"] = \"s\""),
  P.("o7 instance_eval string", "q.instance_eval(\"table\")[\"b\"] = \"s\""),
  P.("o8 define_singleton reader", "q.define_singleton_method(:t2) { table }\n    q.t2[\"b\"] = \"s\""),
]
