# [name, source, run-time expression, target]: the type written for the target must hold the value.
CASES = [
  ["L50 store", "class Box\n  def m(x)\n    h = { \"b\" => 1 }\n    h.store(\"a\", x)\n    h\n  end\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L51 lossy local merge!", "class Box\n  def m(x)\n    h = { \"b\" => 1 }\n    l = { \"a\" => x }\n    h.merge!(l)\n    h\n  end\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L52 array push", "class Box\n  def m(x)\n    a = [1]\n    a.push(x)\n    a\n  end\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L53 array insert", "class Box\n  def m(x)\n    a = [1]\n    a.insert(0, x)\n    a\n  end\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L54 array unshift", "class Box\n  def m(x)\n    a = [1]\n    a.unshift(x)\n    a\n  end\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L55 array concat", "class Box\n  def m(x)\n    a = [1]\n    a.concat([x])\n    a\n  end\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L56 array index write", "class Box\n  def m(x)\n    a = [1]\n    a[1] = x\n    a\n  end\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L57 array fill", "class Box\n  def m(x)\n    a = [1]\n    a.fill(x)\n    a\n  end\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L58 transform_values!", "class Box\n  def m(x)\n    h = { \"b\" => 1 }\n    h.transform_values! { x }\n    h\n  end\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L59 each then []=", "class Box\n  def m(x)\n    h = { \"b\" => 1 }\n    h.each_key { |k| h[k] = x }\n    h\n  end\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L60 default=", "class Box\n  def m(x)\n    h = { \"b\" => 1 }\n    h.default = x\n    h[\"zz\"]\n  end\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L61 map! array", "class Box\n  def m(x)\n    a = [1]\n    a.map! { x }\n    a\n  end\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L62 replace array", "class Box\n  def m(x)\n    a = [1]\n    a.replace([x])\n    a\n  end\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
  ["L63 send store", "class Box\n  def m(x)\n    h = { \"b\" => 1 }\n    h.send(:store, \"a\", x)\n    h\n  end\nend\n", "Box.allocate.m(\"s\")", "::Box#m"],
]
