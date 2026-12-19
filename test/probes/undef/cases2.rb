# Bypasses of "new only in its own file": the file is named after the
# class, yet the class already exists with a method_missing ancestor.
D = "  def get = 1\n  def drop(k) = k.undef_method(:get)\n"
CASES = [
  ["U14 OpenStruct in lib/open_struct.rb", { "lib/hidden.rb" => "require \"ostruct\"\nrequire_relative \"open_struct\"\n", "lib/open_struct.rb" => "class OpenStruct\n#{D}end\n" }, "q = OpenStruct.new; q.drop(OpenStruct); q.get", "::OpenStruct", "get"],
  ["U15 own file, class made by Class.new(OpenStruct) first", { "lib/hidden.rb" => "require \"ostruct\"\nQ = Class.new(OpenStruct)\nrequire_relative \"q\"\n", "lib/q.rb" => "class Q\n#{D}end\n" }, "q = Q.new; q.drop(Q); q.get", "::Q", "get"],
  ["U16 own file, superclass written in another file", { "lib/hidden.rb" => "require \"ostruct\"\nclass Q < OpenStruct\nend\nrequire_relative \"q\"\n", "lib/q.rb" => "class Q\n#{D}end\n" }, "q = Q.new; q.drop(Q); q.get", "::Q", "get"],
  ["U17 own file, Q = OpenStruct alias", { "lib/hidden.rb" => "require \"ostruct\"\nQ = OpenStruct\nrequire_relative \"q\"\n", "lib/q.rb" => "class Q\n#{D}end\n" }, "q = Q.new; q.drop(Q); q.get", "::Q", "get"],
  ["U18 own file, Struct.new constant", { "lib/hidden.rb" => "Q = Struct.new(:a) { def method_missing(*) = \"s\" }\nrequire_relative \"q\"\n", "lib/q.rb" => "class Q\n#{D}end\n" }, "q = Q.new(1); q.drop(Q); q.get", "::Q", "get"],
  ["U19 nested name in own file", { "lib/hidden.rb" => "require \"ostruct\"\nmodule Box\n  Q = Class.new(OpenStruct)\nend\nrequire_relative \"box/q\"\n", "lib/box/q.rb" => "module Box\n  class Q\n#{D}  end\nend\n" }, "q = Box::Q.new; q.drop(Box::Q); q.get", "::Box::Q", "get"],
]
