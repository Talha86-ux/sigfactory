# [name, source, run-time expression, target]: the type written for the target must hold the value.
CASES = [
  ["PR3c control C.class_eval(&blk)", "class C\n  def x = 1\nend\nblk = proc { def x = 's' }\nC.class_eval(&blk)\n", "C.new.x", "C#x"],
  ["PR1c control D = C; def D#x via reopen", "class C\n  def x = 1\nend\nD = C\nclass D\n  def x = 's'\nend\n", "C.new.x", "C#x"],
  ["PR5c control ::Object::C.define_method", "class C\n  def x = 1\nend\n::Object::C.define_method(:x) { 's' }\n", "C.new.x", "C#x"],
]
