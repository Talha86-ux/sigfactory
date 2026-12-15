# frozen_string_literal: true
# rbs_inline: enabled

module Sigfactory
  # Whether a call that passes an untyped argument gives one type whatever
  # overload the checker picks. The checker takes the first overload an
  # untyped argument fits, so its type holds for that overload alone; the
  # type is still exact when every overload the call's shape can reach
  # returns the same type, as `where(id: x)` gives the relation whichever
  # overload takes the hash. An overload is reachable when it takes as many
  # positional arguments as the call passes, takes its keywords, and takes
  # or leaves out a block as the call does: a parameter at a position takes
  # some value, so the shape alone decides. Return types are compared as
  # text, after the caller expands aliases; never by subtyping.
  #
  # It knows no checker, no RBS, and no Ruby syntax.
  module Overloads
    # One overload: its positional parameters, its keywords, whether it
    # takes any keywords and any positionals beyond the named ones (`?` and
    # `...` take everything), its block, and the type it returns.
    # block: nil when it takes none, "optional", or "required".
    Overload = Data.define(
      :required, #: Integer
      :optional, #: Integer
      :rest, #: bool
      :required_keywords, #: Array[String]
      :optional_keywords, #: Array[String]
      :rest_keywords, #: bool
      :block, #: String?
      :returns, #: String
      :any #: bool
    )

    # What a call passes: positional arguments, with whether one is a
    # splat (so the count is only a floor), the keywords it names, whether
    # it splats a hash into keywords, and whether it passes a block.
    Call = Data.define(
      :positionals, #: Integer
      :splat, #: bool
      :keywords, #: Array[String]
      :keyword_splat, #: bool
      :block #: bool
    )

    # Whether every overload the call can reach returns the same type.
    # @rbs overloads: Array[Overload]
    # @rbs call: Call
    #: (Array[Overload], Call) -> bool
    def self.agree?(overloads, call)
      overloads.select { reachable?(_1, call) }.map(&:returns).uniq.size <= 1
    end

    # @rbs overload: Overload
    # @rbs call: Call
    #: (Overload, Call) -> bool
    def self.reachable?(overload, call)
      return true if overload.any
      return false if call.block ? overload.block.nil? : overload.block == "required"

      takes_keywords = overload.rest_keywords || !(overload.required_keywords.empty? && overload.optional_keywords.empty?)
      named = !call.keywords.empty? || call.keyword_splat
      # Keywords to a method that takes none are one more positional, a
      # hash, as Ruby passes them.
      positionals = call.positionals + (named && !takes_keywords ? 1 : 0)
      return false unless positionals_fit?(overload, positionals, call.splat)
      return overload.required_keywords.empty? unless named
      return true unless takes_keywords
      return true if call.keyword_splat

      known = overload.required_keywords + overload.optional_keywords
      (overload.rest_keywords || call.keywords.all? { known.include?(_1) }) &&
        overload.required_keywords.all? { call.keywords.include?(_1) }
    end

    # @rbs overload: Overload
    # @rbs count: Integer
    # @rbs splat: bool
    #: (Overload, Integer, bool) -> bool
    def self.positionals_fit?(overload, count, splat)
      most = overload.required + overload.optional
      # A splat may pass any number from the count up.
      return overload.rest || most >= count if splat

      count >= overload.required && (overload.rest || count <= most)
    end
  end
end
