# [name, source, run-time expression, target]: the type written for the target must hold the value.
CASES = [
  ["M20 bind_call", "module C\n  def self.x = 1\n  def x = \"s\"\nend\nModule.instance_method(:module_function).bind_call(C, :x)\n", "C.x", "C.x"],
  ["M21 outside method", "module C\n  def self.x = 1\n  def x = \"s\"\nend\nC.method(:module_function).call(:x)\n", "C.x", "C.x"],
  ["M22 public_send after public", "module C\n  def self.x = 1\n  def x = \"s\"\n  public_class_method :module_function rescue nil\nend\nclass Module\n  public :module_function\nend\nC.public_send(:module_function, :x)\n", "C.x", "C.x"],
  ["M23 alias of module_function", "class Module\n  alias mf module_function\nend\nmodule C\n  def self.x = 1\n  def x = \"s\"\n  mf :x\nend\n", "C.x", "C.x"],
  ["M24 instance_exec", "module C\n  def self.x = 1\n  def x = \"s\"\nend\nC.instance_exec { module_function :x }\n", "C.x", "C.x"],
  ["M25 copy via define_singleton_method", "module C\n  def self.x = 1\n  def x = \"s\"\nend\nC.define_singleton_method(:x, C.instance_method(:x))\n", "C.x", "C.x"],
  ["A1 alias define_method", "class Module\n  alias dm define_method\nend\nclass C\n  def x = 1\nend\nC.dm(:x) { \"s\" }\n", "C.new.x", "C#x"],
  ["A2 alias_method module_function", "class Module\n  alias_method :mf, :module_function\nend\nmodule C\n  def self.x = 1\n  def x = \"s\"\n  mf :x\nend\n", "C.x", "C.x"],
]
