Q0 = "class Q\n  def initialize = @h = { \"a\" => 1 }\n  def get = @h[\"b\"]\n  private def table = @h\nend\n"
P = ->(name, body, pre = "") { [name, Q0 + pre + "class Poke\n  def run(q)\n    #{body}\n  end\nend\n", "q = Q.new; Poke.new.run(q); q.get"] }
CASES = [
  P.("s1 public lambda leak", "q.leak.()[\"b\"] = \"s\"", "class Q\n  def leak = -> { table }\nend\n"),
  P.("s2 public method object leak", "q.leak.call[\"b\"] = \"s\"", "class Q\n  def leak = method(:tab#{}le)\nend\n"),
  P.("s3 instance_exec forwarder", "q.leak { table }[\"b\"] = \"s\"", "class Q\n  def leak(&b) = instance_exec(&b)\nend\n"),
  P.("s4 yield self private via send in block", "q.each_self { |o| o.send(:table)[\"b\"] = \"s\" }", "class Q\n  def each_self = yield(self)\nend\n"),
]
