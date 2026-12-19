Q0 = "class Q\n  def initialize = @h = { \"a\" => 1 }\n  def get = @h[\"b\"]\n"
CASES = [
  ["n1 public later", Q0 + "  private def table = @h\n  public :table\nend\n", "q = Q.new; q.table[\"b\"] = \"s\"; q.get"],
  ["n2 instance_method bind_call", Q0 + "  private def table = @h\nend\n", "q = Q.new; Q.instance_method(:table).bind_call(q)[\"b\"] = \"s\"; q.get"],
  ["n3 define_method from private", Q0 + "  private def table = @h\n  define_method(:open_table, instance_method(:table))\nend\n", "q = Q.new; q.open_table[\"b\"] = \"s\"; q.get"],
  ["n4 __send__ literal", Q0 + "  private def table = @h\nend\n", "q = Q.new; q.__send__(:table)[\"b\"] = \"s\"; q.get"],
  ["n5 instance_eval block", Q0 + "  private def table = @h\nend\n", "q = Q.new; q.instance_eval { table }[\"b\"] = \"s\"; q.get"],
  ["n6 private self-call return", Q0 + "  def give = table\n  private def table = @h\nend\n", "q = Q.new; q.give[\"b\"] = \"s\"; q.get"],
  ["n7 public_send after public_class", Q0 + "  private def table = @h\n  public(*private_instance_methods(false))\nend\n", "q = Q.new; q.table[\"b\"] = \"s\"; q.get"],
  ["n8 protected reader from other Q", Q0 + "  def steal(o) = o.table\n  protected def table = @h\nend\n", "q = Q.new; Q.new.steal(q)[\"b\"] = \"s\"; q.get"],
  ["n9 instance_variable_get", Q0 + "end\n", "q = Q.new; q.instance_variable_get(:@h)[\"b\"] = \"s\"; q.get"],
  ["n10 method object to_proc", Q0 + "  private def table = @h\nend\n", "q = Q.new; q.method(:table).to_proc.call[\"b\"] = \"s\"; q.get"],
  ["n11 private yield", Q0 + "  def each_table = yield(@h)\nend\n", "q = Q.new; q.each_table { _1[\"b\"] = \"s\" }; q.get"],
  ["n12 attr private", Q0 + "  attr_reader :h\n  private :h\nend\n", "q = Q.new; q.send(\"h\")[\"b\"] = \"s\"; q.get"],
]
