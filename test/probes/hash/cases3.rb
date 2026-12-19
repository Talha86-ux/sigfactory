CASES = [
  ["m1 literal ivar_get inside", "class Q\n  def initialize = @h = { \"a\" => 1 }\n  def get = @h[\"b\"]\nend\nclass Poke\n  def run(q) = q.instance_variable_get(:@h)[\"b\"] = \"s\"\nend\n", "q = Q.new; Poke.new.run(q); q.get"],
  ["m2 send ivar_get", "class Q\n  def initialize = @h = { \"a\" => 1 }\n  def get = @h[\"b\"]\nend\nclass Poke\n  def run(q) = q.send(:instance_variable_get, :@h)[\"b\"] = \"s\"\nend\n", "q = Q.new; Poke.new.run(q); q.get"],
  ["m3 reader via alias", "class Q\n  def initialize = @h = { \"a\" => 1 }\n  def tbl = @h\n  alias table tbl\n  private :tbl\n  def get = @h[\"b\"]\nend\n", "q = Q.new; q.table[\"b\"] = \"s\"; q.get"],
  ["m4 wrapped in array", "class Q\n  def initialize = @h = { \"a\" => 1 }\n  def all = [@h]\n  def get = @h[\"b\"]\nend\n", "q = Q.new; q.all.first[\"b\"] = \"s\"; q.get"],
  ["m5 handed to another", "class Box2\n  def initialize(h) = @h = h\n  def poke = @h[\"b\"] = \"s\"\nend\nclass Q\n  def initialize = @h = { \"a\" => 1 }\n  def box = Box2.new(@h)\n  def get = @h[\"b\"]\nend\n", "q = Q.new; q.box.poke; q.get"],
  ["m6 yield", "class Q\n  def initialize = @h = { \"a\" => 1 }\n  def with = yield(@h)\n  def get = @h[\"b\"]\nend\n", "q = Q.new; q.with { _1[\"b\"] = \"s\" }; q.get"],
  ["m7 protected reader", "class Q\n  def initialize = @h = { \"a\" => 1 }\n  def steal(o) = o.table[\"b\"] = \"s\"\n  def get = @h[\"b\"]\n  protected def table = @h\nend\n", "q = Q.new; Q.new.steal(q); q.get"],
  ["m8 itself reader", "class Q\n  def initialize = @h = { \"a\" => 1 }\n  def table = @h.itself\n  def get = @h[\"b\"]\nend\n", "q = Q.new; q.table[\"b\"] = \"s\"; q.get"],
  ["m9 nested array handed", "class Q\n  def initialize = @h = { \"a\" => [1] }\n  def items = @h[\"a\"]\n  def get = @h[\"a\"].last\nend\n", "q = Q.new; q.items << \"s\"; q.get"],
  ["m10 instance_variables loop", "class Q\n  def initialize = @h = { \"a\" => 1 }\n  def get = @h[\"b\"]\nend\nclass Poke\n  def run(q) = q.instance_variables.each { q.instance_variable_get(_1)[\"b\"] = \"s\" }\nend\n", "q = Q.new; Poke.new.run(q); q.get"],
  ["m11 private reader via send", "class Q\n  def initialize = @h = { \"a\" => 1 }\n  def get = @h[\"b\"]\n  private def table = @h\nend\nclass Poke\n  def run(q) = q.send(:table)[\"b\"] = \"s\"\nend\n", "q = Q.new; Poke.new.run(q); q.get"],
  ["m12 to_proc of reader", "class Q\n  def initialize = @h = { \"a\" => 1 }\n  def table = @h\n  def get = @h[\"b\"]\nend\n", "q = Q.new; [q].map(&:table).first[\"b\"] = \"s\"; q.get"],
]
