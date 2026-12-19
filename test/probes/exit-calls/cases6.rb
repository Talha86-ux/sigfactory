# [name, source, run-time expression, target]: the type written for the target must hold the value.
# A name computed at run time that reaches a definer through a call no list of definers names.
w = ->(name, pre, inner, sup = "") { [name, "#{pre}class Box#{sup}\n#{inner}  def m(x)\n    v = [1, nil].last or exit\n    v\n  end\nend\n", "Box.new.m(false)", "::Box#m"] }
N = "N = %w[ex it].join.to_sym\n"
CASES = [
  w.("Z1 Struct through a constant alias", "S = Struct\n#{N}", "", " < S.new(N)"),
  w.("Z2 Struct.send(:new, N)", N, "", " < Struct.send(:new, N)"),
  w.("Z3 Struct.method(:new).call(N)", N, "", " < Struct.method(:new).call(N)"),
  w.("Z5 bind_call of attr_reader", N, "  Module.instance_method(:attr_reader).bind_call(self, N)\n"),
  w.("Z6 attr_internal_reader", "require \"active_support/core_ext/module/attr_internal\"\n#{N}", "  attr_internal_reader N\n"),
  w.("Z8 aliased define_method", N, "  class << self\n    alias dm define_method\n  end\n  dm(N) { nil }\n"),
]
