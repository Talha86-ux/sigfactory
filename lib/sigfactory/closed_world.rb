# frozen_string_literal: true
# rbs_inline: enabled

module Sigfactory
  # The names of the calls that may replace a method or write an instance
  # variable where the text does not settle it, which every rule that asks
  # whether a method or a variable is closed reads from here. A rule that
  # keeps its own list answers the same question with another list, and
  # the place where the lists disagree is a hole in one of them, so each
  # list here is the union of what the rules read. It reads texts and knows
  # no checker and no file.
  #
  # For a method it answers through Redefined, which reads how the texts
  # define each name. No proof stands behind that answer yet: that the def
  # the texts show is the one that answers is a premise of every type
  # written from a def body (METHOD_PREMISE), recorded as such.
  module ClosedWorld
    # What a type from a def body takes for granted where the texts show no
    # other definition of the name on its owner.
    METHOD_PREMISE = "a def that no other definition in the checked texts may replace is the method a call reaches" #: String

    # Calls that run their first argument as a method name on the receiver.
    SENDS = %i[send public_send __send__].freeze #: Array[Symbol]
    # Calls that return a callable of the method they name, which may be
    # called or bound anywhere: Module#public_instance_method hands out
    # the same UnboundMethod as instance_method.
    METHOD_OBJECTS = %i[method public_method instance_method public_instance_method singleton_method].freeze #: Array[Symbol]
    # Whether a call of one of METHOD_OBJECTS with these arguments can hand
    # out a callable: each takes the name it holds as its one argument and
    # raises without it, so a call with none, as an HTTP request's own
    # `request.method`, is another method of the receiver or an error.
    # @rbs arguments: Array[Prism::Node]
    #: (Array[Prism::Node]) -> bool
    def self.method_object?(arguments) = !arguments.empty?

    # Calls whose block runs with the receiver as self, as a class body.
    BODIES = %i[class_eval module_eval class_exec module_exec instance_eval instance_exec].freeze #: Array[Symbol]
    # Calls that run a string as Ruby, with the receiver as self where
    # there is one.
    STRING_EVALS = %i[class_eval module_eval instance_eval eval].freeze #: Array[Symbol]

    # The defs of the texts that another definition may replace, by path and
    # line, each with the reason. A def not listed is closed under
    # METHOD_PREMISE.
    # With static, under the static hypothesis (Redefined.places).
    # @rbs texts: Hash[String, String]
    # @rbs static: bool
    #: (Hash[String, String], ?static: bool) -> Hash[[String, Integer], String]
    def self.replaceable_defs(texts, static: false) = Redefined.places(texts, static:)

    # Whether a definition of the texts, by a def or another way, on any
    # owner and either side, may give the name a body of the texts own,
    # as one of instance_variable_set may send a write elsewhere.
    # A caller that asks about many names hands the definitions it read once.
    # @rbs texts: Hash[String, String]
    # @rbs name: String
    # @rbs definitions: Array[Redefined::Definition]
    #: (Hash[String, String], String, ?definitions: Array[Redefined::Definition]) -> bool
    def self.may_define?(texts, name, definitions: Redefined.definitions(texts))
      definitions.any? do |definition|
        names = definition.names
        names.nil? || names.any? { |each| each.is_a?(Regexp) ? each.match?(name) : each == name }
      end
    end

    # For a plain project, whose skeleton comes from the texts alone, the
    # calls whose method a dynamic definition between the receiver and the
    # ancestor the checker chose may answer instead (PlainShadows#affected).
    # @rbs texts: Hash[String, String]
    # @rbs hierarchy: Receivers::Hierarchy
    #: (Hash[String, String], Receivers::Hierarchy) -> PlainShadows
    def self.shadowed_calls(texts, hierarchy) = PlainShadows.new(texts, hierarchy)
  end
end

# Redefined and PlainShadows read these lists at load, so they come after them.
require_relative "redefined"
require_relative "plain_shadows"
