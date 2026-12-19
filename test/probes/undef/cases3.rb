D = "  def get = 1\n  def drop(k) = k.undef_method(:get)\n"
B = ->(pre) { { "lib/hidden.rb" => "require \"ostruct\"\n#{pre}require_relative \"box/q\"\n", "lib/box/q.rb" => "module Box\n  class Q\n#{D}  end\nend\n" } }
CASES = [
  ["U20 Box.const_set", B.("module Box; end\nBox.const_set(:Q, Class.new(OpenStruct))\n"), "q = Box::Q.new; q.drop(Box::Q); q.get", "::Box::Q", "get"],
  ["U21 Object.const_get(:Box).const_set", B.("module Box; end\nObject.const_get(:Box).const_set(:Q, Class.new(OpenStruct))\n"), "q = Box::Q.new; q.drop(Box::Q); q.get", "::Box::Q", "get"],
  ["U22 Box::Q ||=", B.("module Box; end\nBox::Q ||= Class.new(OpenStruct)\n"), "q = Box::Q.new; q.drop(Box::Q); q.get", "::Box::Q", "get"],
  ["U23 multi-assign", B.("module Box\n  Q, R = Class.new(OpenStruct), 1\nend\n"), "q = Box::Q.new; q.drop(Box::Q); q.get", "::Box::Q", "get"],
  ["U24 Box.module_eval string", B.("module Box; end\nBox.module_eval(\"Q = Class.new(OpenStruct)\")\n"), "q = Box::Q.new; q.drop(Box::Q); q.get", "::Box::Q", "get"],
  ["U25 compact class Box::Q", { "lib/hidden.rb" => "require \"ostruct\"\nmodule Box\n  Q = Class.new(OpenStruct)\nend\nrequire_relative \"box/q\"\n", "lib/box/q.rb" => "class Box::Q\n#{D}end\n" }, "q = Box::Q.new; q.drop(Box::Q); q.get", "::Box::Q", "get"],
  ["U26 include of mm module in reopened own class", B.("module MM\n  def method_missing(*) = \"s\"\nend\nmodule Box; end\n").merge("lib/box/r.rb" => "Box::Q.include(MM)\n").tap { _1["lib/hidden.rb"] += "require_relative \"box/r\"\n" }, "q = Box::Q.new; q.drop(Box::Q); q.get", "::Box::Q", "get"],
]
