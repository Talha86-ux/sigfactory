D = "  def get = 1\n  def drop(k) = k.undef_method(:get)\n"
B = ->(pre) { { "lib/hidden.rb" => "require \"ostruct\"\n#{pre}require_relative \"box/q\"\n", "lib/box/q.rb" => "module Box\n  class Q\n#{D}  end\nend\n" } }
CASES = [
  ["U27 class_eval self::Q =", B.("module Box; end\nBox.class_eval { self::Q = Class.new(OpenStruct) }\n"), "q = Box::Q.new; q.drop(Box::Q); q.get", "::Box::Q", "get"],
  ["U28 const_set string name", B.("module Box; end\nBox.const_set(\"Q\", Class.new(OpenStruct))\n"), "q = Box::Q.new; q.drop(Box::Q); q.get", "::Box::Q", "get"],
  ["U29 method(:const_set).call", B.("module Box; end\nBox.method(:const_set).call(:Q, Class.new(OpenStruct))\n"), "q = Box::Q.new; q.drop(Box::Q); q.get", "::Box::Q", "get"],
  ["U30 alias of const_set", B.("class Module\n  alias cs const_set\nend\nmodule Box; end\nBox.cs(:Q, Class.new(OpenStruct))\n"), "q = Box::Q.new; q.drop(Box::Q); q.get", "::Box::Q", "get"],
  ["U31 Class.new(OpenStruct) then name via remove/const_set in ISeq", B.("module Box; end\nRubyVM::InstructionSequence.compile(\"Box::Q = Class.new(OpenStruct)\").eval\n"), "q = Box::Q.new; q.drop(Box::Q); q.get", "::Box::Q", "get"],
]
