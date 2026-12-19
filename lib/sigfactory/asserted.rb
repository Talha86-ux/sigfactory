# frozen_string_literal: true
# rbs_inline: enabled

require "prism"

module Sigfactory
  # Pure: a Ruby text in, the defs whose body holds a type comment the
  # checker takes as given out, each with its first line and every line
  # of its body. A `#:` assertion and a `# @type` or `# @implements`
  # annotation are premises to the checker: it narrows a value or a
  # variable to what the comment says, and checks only that the two
  # types are related. In a plain project those comments are the
  # author's claims, which no one ran, so a def that holds one gets no
  # type from its body, and nothing on its lines passes a type on to a
  # call's argument or an instance variable. It knows Prism and nothing of
  # Steep, files, or Rails.
  #
  # A comment that opens a line above a def, as rbs-inline writes a
  # method's type, is outside the def's lines and counts for nothing: the
  # checker reads it from the generated signature, and the body is still
  # checked against that signature.
  module Asserted
    # One def that holds such a comment: the line it starts on, and every
    # line from there to its end.
    Found = Data.define(
      :line, #: Integer
      :lines #: Array[Integer]
    )

    # The comments the checker reads as premises.
    PREMISE = /\A#(?::|\s*@(?:type|implements)\b)/

    # @rbs text: String
    #: (String) -> Array[Found]
    def self.scan(text)
      return [] unless text.include?("#:") || text.include?("@type") || text.include?("@implements")

      result = Prism.parse(text)
      lines = result.comments.filter_map { |comment| comment.location.start_line if comment.location.slice.match?(PREMISE) }
      return [] if lines.empty?

      defs = [] #: Array[[Integer, Integer]]
      walk(result.value, defs)
      # The innermost def around a comment holds it: a def inside another
      # is a method of its own, whose body the outer one does not return.
      held = lines.filter_map { |line| defs.select { |first, last| first <= line && line <= last }.min_by { |first, last| last - first } }
      held.uniq.sort.map { |first, last| Found.new(line: first, lines: (first..last).to_a) }
    end

    # @rbs node: Prism::Node
    # @rbs defs: Array[[Integer, Integer]]
    #: (Prism::Node, Array[[Integer, Integer]]) -> void
    def self.walk(node, defs)
      defs << [node.location.start_line, node.location.end_line] if node.is_a?(Prism::DefNode)
      node.compact_child_nodes.each { walk(_1, defs) }
    end
  end
end
