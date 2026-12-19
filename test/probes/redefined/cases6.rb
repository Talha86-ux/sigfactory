# [name, source, run-time expression, target]: the type written for the target must hold the value.
CASES = [
  ["M1 module_function no arg", "module C\n  def self.x = 1\n  module_function\n  def x = \"s\"\nend\n", "C.x", "C.x"],
  ["M2 module_function :x", "module C\n  def self.x = 1\n  def x = \"s\"\n  module_function :x\nend\n", "C.x", "C.x"],
  ["M3 send(:module_function)", "module C\n  def self.x = 1\n  send(:module_function)\n  def x = \"s\"\nend\n", "C.x", "C.x"],
  ["M7 two names", "module C\n  def self.x = 1\n  def x = \"s\"\n  module_function :y, :x\n  def y = 2\nend\n", "C.x", "C.x"],
  ["M8 reopened", "module C\n  def self.x = 1\nend\nmodule C\n  module_function\n  def x = \"s\"\nend\n", "C.x", "C.x"],
  ["M11 string arg", "module C\n  def self.x = 1\n  def x = \"s\"\n  module_function \"x\"\nend\n", "C.x", "C.x"],
  ["M12 splat", "module C\n  def self.x = 1\n  def x = \"s\"\n  module_function(*[:x])\nend\n", "C.x", "C.x"],
  ["M13 outside receiver", "module C\n  def self.x = 1\n  def x = \"s\"\nend\nC.send(:module_function, :x)\n", "C.x", "C.x"],
  ["M14 module_eval block", "module C\n  def self.x = 1\n  def x = \"s\"\nend\nC.module_eval { module_function :x }\n", "C.x", "C.x"],
  ["M17 method object", "module C\n  def self.x = 1\n  def x = \"s\"\n  method(:module_function).call(:x)\nend\n", "C.x", "C.x"],
  ["M18 module_function(x-name computed)", "module C\n  def self.x = 1\n  def x = \"s\"\n  n = :x\n  module_function n\nend\n", "C.x", "C.x"],
  ["M19 in included hook", "module C\n  def self.x = 1\n  def x = \"s\"\nend\nmodule D\n  def self.included(b) = b.send(:module_function, :x)\nend\nmodule C\n  include D\nend\n", "C.x", "C.x"],
]
