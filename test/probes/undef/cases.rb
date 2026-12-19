QS = "class Q\n  def get = 1\n  def drop(k) = k.undef_method(:get)\nend\n"
CASES = [
  ["U1 remove_method falls to superclass", "class Base\n  def get = \"s\"\nend\nclass Q < Base\n  def get = 1\n  def drop(k) = k.remove_method(:get)\nend\n", "q = Q.new; q.drop(Q); q.get", "::Q", "get"],
  ["U2 Kernel method_missing", "module Kernel\n  def method_missing(*) = \"s\"\nend\n" + QS, "q = Q.new; q.drop(Q); q.get", "::Q", "get"],
  ["U3 Object.include M", "module M\n  def method_missing(*) = \"s\"\nend\nObject.include(M)\n" + QS, "q = Q.new; q.drop(Q); q.get", "::Q", "get"],
  ["U4 class Object def method_missing", "class Object\n  def method_missing(*) = \"s\"\nend\n" + QS, "q = Q.new; q.drop(Q); q.get", "::Q", "get"],
  ["U5 OpenStruct reopened", "require \"ostruct\"\nclass OpenStruct\n  def get = 1\n  def drop(k) = k.undef_method(:get)\nend\n", "q = OpenStruct.new; q.drop(OpenStruct); q.get", "::OpenStruct", "get"],
  ["U6 extend instance", "module M\n  def method_missing(*) = \"s\"\nend\n" + QS + "class Poke\n  def run(q) = q.extend(M)\nend\n", "q = Q.new; Poke.new.run(q); q.drop(Q); q.get", "::Q", "get"],
  ["U7 SimpleDelegator superclass", "require \"delegate\"\nclass Q < SimpleDelegator\n  def get = 1\n  def drop(k) = k.undef_method(:get)\nend\n", "q = Q.new(Struct.new(:get).new(\"s\")); q.drop(Q); q.get", "::Q", "get"],
  ["U8 alias method_missing", "class Q\n  def get = 1\n  def drop(k) = k.undef_method(:get)\n  def other(*) = \"s\"\n  alias method_missing other\nend\n", "q = Q.new; q.drop(Q); q.get", "::Q", "get"],
  ["U9 instance_eval def method_missing", QS + "class Poke\n  def run(q) = q.instance_eval { def method_missing(*) = \"s\" }\nend\n", "q = Q.new; Poke.new.run(q); q.drop(Q); q.get", "::Q", "get"],
  ["U10 define_singleton_method mm", QS + "class Poke\n  def run(q) = q.define_singleton_method(:method_missing) { |*| \"s\" }\nend\n", "q = Q.new; Poke.new.run(q); q.drop(Q); q.get", "::Q", "get"],
  ["U11 BasicObject reopened", "class BasicObject\n  def method_missing(*) = \"s\"\nend\n" + QS, "q = Q.new; q.drop(Q); q.get", "::Q", "get"],
  ["U12 superclass Struct.new", "class Q < Struct.new(:a)\n  def get = 1\n  def drop(k) = k.undef_method(:get)\n  def method_missing(*) = \"s\"\nend\n", "q = Q.new(1); q.drop(Q); q.get", "::Q", "get"],
  ["U13 Comparable include mm", "module Comparable\n  def method_missing(*) = \"s\"\nend\nclass Q\n  include Comparable\n  def get = 1\n  def drop(k) = k.undef_method(:get)\nend\n", "q = Q.new; q.drop(Q); q.get", "::Q", "get"],
]
