# [name, source, run-time expression, target]: the type written for the target must hold the value.
# An extend on an instance puts the module's methods ahead of the class's own for that object.
MS = "module M\n  def x = 's'\nend\n"
CASES = [
  ["PS1 C.new extends each instance", "class C\n  def x = 1\n  def self.new(*) = super.extend(M)\nend\n" + MS, "C.new.x", "C#x"],
  ["PS11 initialize extends self", "class C\n  def initialize = extend(M)\n  def x = 1\nend\n" + MS, "C.new.x", "C#x"],
  ["PS12 initialize extends self through send", "class C\n  def initialize = send(:extend, M)\n  def x = 1\nend\n" + MS, "C.new.x", "C#x"],
]
