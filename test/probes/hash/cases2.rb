# [name, source, run-time expression]; Q#get must not be typed narrower than its value.
CASES = [
  ["k1 to_h alias", "class Q\n  def get\n    h = { \"a\" => 1 }\n    h.to_h[\"b\"] = \"s\"\n    h[\"b\"]\n  end\nend\n", "Q.new.get"],
  ["k2 tap alias", "class Q\n  def get\n    h = { \"a\" => 1 }\n    h.tap { |g| g[\"b\"] = \"s\" }\n    h[\"b\"]\n  end\nend\n", "Q.new.get"],
  ["k3 method object store", "class Q\n  def get\n    h = { \"a\" => 1 }\n    m = h.method(:store)\n    m.call(\"b\", \"s\")\n    h[\"b\"]\n  end\nend\n", "Q.new.get"],
  ["k4 public_send []=", "class Q\n  def get\n    h = { \"a\" => 1 }\n    h.public_send(:[]=, \"b\", \"s\")\n    h[\"b\"]\n  end\nend\n", "Q.new.get"],
  ["k5 closure later", "class Q\n  def get\n    h = { \"a\" => 1 }\n    f = -> { h[\"b\"] = \"s\" }\n    f.call\n    h[\"b\"]\n  end\nend\n", "Q.new.get"],
  ["k6 itself chain", "class Q\n  def get\n    h = { \"a\" => 1 }\n    h.itself.store(\"b\", \"s\")\n    h[\"b\"]\n  end\nend\n", "Q.new.get"],
  ["k7 each returns self", "class Q\n  def get\n    h = { \"a\" => 1 }\n    h.each { }.store(\"b\", \"s\")\n    h[\"b\"]\n  end\nend\n", "Q.new.get"],
  ["k8 ivar set from local", "class Q\n  def get\n    h = { \"a\" => 1 }\n    @keep = h\n    poke\n    h[\"b\"]\n  end\n  def poke = @keep[\"b\"] = \"s\"\nend\n", "Q.new.get"],
  ["k9 binding get", "class Q\n  def get\n    h = { \"a\" => 1 }\n    binding.local_variable_get(:h)[\"b\"] = \"s\"\n    h[\"b\"]\n  end\nend\n", "Q.new.get"],
  ["k10 default proc", "class Q\n  def get\n    h = { \"a\" => 1 }\n    h.default_proc = proc { |hh, k| hh[k] = \"s\" }\n    h[\"b\"]\n    h.fetch(\"b\")\n  end\nend\n", "Q.new.get"],
  ["k11 ivar hash returned", "class Q\n  def initialize = @h = { \"a\" => 1 }\n  def table = @h\n  def get = @h[\"b\"]\nend\n", "q = Q.new; q.table[\"b\"] = \"s\"; q.get"],
  ["k12 instance_variable_get", "class Q\n  def initialize = @h = { \"a\" => 1 }\n  def get = @h[\"b\"]\nend\n", "q = Q.new; q.instance_variable_get(:@h)[\"b\"] = \"s\"; q.get"],
  ["k13 merge! self chain", "class Q\n  def get\n    h = { \"a\" => 1 }\n    h.merge!({}).store(\"b\", \"s\")\n    h[\"b\"]\n  end\nend\n", "Q.new.get"],
  ["k14 values alias of nested", "class Q\n  def get\n    h = { \"a\" => { \"x\" => 1 } }\n    h.values.first[\"y\"] = \"s\"\n    h[\"a\"][\"y\"]\n  end\nend\n", "Q.new.get"],
  ["k15 fetch nested alias", "class Q\n  def get\n    h = { \"a\" => { \"x\" => 1 } }\n    inner = h.fetch(\"a\")\n    inner[\"y\"] = \"s\"\n    h[\"a\"][\"y\"]\n  end\nend\n", "Q.new.get"],
]
