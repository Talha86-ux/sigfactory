# [name, source, run-time expression, target]: the type written for the target must hold the value.
# A method-object call with no argument raises, so it hands out no
# callable; a method of that name the texts define is read where it is.
METHOD_OBJECT_SOURCE = "class A\n  def title = \"t\"\n  def label = title\nend\nclass B < A\nend\n"
CASES = [
  ["MO1 reader named method", "#{METHOD_OBJECT_SOURCE}class Request\n  def method = \"GET\"\nend\nclass Router\n  def verb(request) = request.method\n  alias_method :name, :verb\nend\n", "B.new.label", "::A#label"],
  ["MO2 own method returns a definer", "#{METHOD_OBJECT_SOURCE}class Maker\n  def method = Module.instance_method(:define_method)\nend\nMaker.new.method.bind_call(B, :title) { 1 }\n", "B.new.label", "::A#label"],
  ["MO3 computed method object", "#{METHOD_OBJECT_SOURCE}Module.instance_method([:define_method].first).bind_call(B, :title) { 1 }\n", "B.new.label", "::A#label"],
  ["MO4 bare method raises", "#{METHOD_OBJECT_SOURCE}begin\n  B.method\nrescue ArgumentError\nend\n", "B.new.label", "::A#label"],
  ["MO5 alias of method, bare", "#{METHOD_OBJECT_SOURCE}class B\n  alias_method :grab, :method\nend\nbegin\n  B.new.grab\nrescue ArgumentError\nend\n", "B.new.label", "::A#label"],
  ["MO6 alias of method, computed", "#{METHOD_OBJECT_SOURCE}class Module\n  alias_method :grab, :instance_method\nend\nModule.grab([:define_method].first).bind_call(B, :title) { 1 }\n", "B.new.label", "::A#label"],
  ["MO7 send of method with a name", "#{METHOD_OBJECT_SOURCE}Module.send(:instance_method, [:define_method].first).bind_call(B, :title) { 1 }\n", "B.new.label", "::A#label"]
].freeze
