# frozen_string_literal: true
# rbs_inline: enabled

module Sigfactory
  # The names of the calls that may replace a method or write an instance
  # variable where the text does not settle it, which every rule that asks
  # whether a method or a variable is closed reads from here. A rule that
  # keeps its own list answers the same question with another list, and
  # the place where the lists disagree is a hole in one of them, so each
  # list here is the union of what the rules read. It knows no Prism, no
  # checker, and no file.
  module ClosedWorld
    # Calls that run their first argument as a method name on the receiver.
    SENDS = %i[send public_send __send__].freeze #: Array[Symbol]
    # Calls that return a callable of the method they name, which may be
    # called or bound anywhere: Module#public_instance_method hands out
    # the same UnboundMethod as instance_method.
    METHOD_OBJECTS = %i[method public_method instance_method public_instance_method singleton_method].freeze #: Array[Symbol]
    # Calls whose block runs with the receiver as self, as a class body.
    BODIES = %i[class_eval module_eval class_exec module_exec instance_eval instance_exec].freeze #: Array[Symbol]
    # Calls that run a string as Ruby, with the receiver as self where
    # there is one.
    STRING_EVALS = %i[class_eval module_eval instance_eval eval].freeze #: Array[Symbol]
  end
end
