D = "  def get = 1\n  def drop(k) = k.undef_method(:get)\n"
CASES = [
  ["U32 superclass OpenStruct written", "require \"ostruct\"\nclass Q < OpenStruct\n#{D}end\n", "q = Q.new; q.drop(Q); q.get", "::Q", "get"],
  ["U33 superclass DelegateClass call", "require \"delegate\"\nclass Q < DelegateClass(Struct.new(:get))\n#{D}end\n", "q = Q.new(Struct.new(:get).new(\"s\")); q.drop(Q); q.get", "::Q", "get"],
  ["U34 Class.new(OpenStruct) with block", "require \"ostruct\"\nQ = Class.new(OpenStruct) do\n#{D}end\n", "q = Q.new; q.drop(Q); q.get", "::Q", "get"],
  ["U35 refinement of Q adds method_missing", "class Q\n#{D}end\nmodule R\n  refine Q do\n    def method_missing(*) = \"s\"\n  end\nend\nusing R\n", "q = Q.new; q.drop(Q); q.get", "::Q", "get"],
  ["U36 include library module with method_missing", "require \"ostruct\"\nmodule MM\n  def self.included(b) = b.send(:define_method, :method_missing) { |*| \"s\" }\nend\nclass Q\n  include MM\n#{D}end\n", "q = Q.new; q.drop(Q); q.get", "::Q", "get"],
]
