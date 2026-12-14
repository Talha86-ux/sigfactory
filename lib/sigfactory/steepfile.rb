# frozen_string_literal: true
# rbs_inline: enabled

require "prism"

module Sigfactory
  # Names more libraries in a Steepfile's text, and is pure: a text in, a
  # text out, for a checker to read in place of the file. The Steepfile is
  # the app's, written once and never owned, so nothing here writes it.
  # It knows Prism and nothing of Steep: the caller says which targets set
  # their own libraries, since only Steep can say what a Steepfile means.
  module Steepfile
    # The text with a `library` call added for the names given: shared, at
    # the top level, which every target that sets no library options of its
    # own reads, and targets, by the name of a target that sets its own.
    # Each call goes on a line that is there, so no line of the text moves.
    # A target whose block the text does not show under its name, as one
    # made in a loop, gets none: a guess could name the libraries in a
    # target that must not read them.
    # @rbs text: String
    # @rbs shared: Array[String]
    # @rbs targets: Hash[String, Array[String]]
    #: (String, Array[String], Hash[String, Array[String]]) -> String
    def self.with_libraries(text, shared, targets)
      wanted = targets.reject { |_, names| names.empty? }
      return text if shared.empty? && wanted.empty?

      # Prism counts in bytes.
      bytes = text.b
      blocks(Prism.parse(text).value).select { |name, _| wanted.key?(name) }.sort_by(&:last).reverse_each do |name, offset|
        bytes.insert(offset, " #{call(wanted.fetch(name))};".b)
      end
      # Steep reads the top-level options once the whole file has run, so
      # the end is as good a place as any, and the one that moves no line.
      bytes << "\n#{call(shared)}\n".b unless shared.empty?
      bytes.force_encoding(text.encoding)
    end

    # @rbs names: Array[String]
    #: (Array[String]) -> String
    def self.call(names) = "library(#{names.map(&:inspect).join(", ")})"

    # Each `target` call with a literal name and a block, by its name, with
    # the place its block's body starts.
    # @rbs node: untyped
    #: (untyped) -> Array[[String, Integer]]
    def self.blocks(node)
      found = [] #: Array[[String, Integer]]
      queue = [node]
      while (current = queue.shift)
        queue.concat(current.compact_child_nodes)
        next unless current.is_a?(Prism::CallNode) && current.name == :target && current.receiver.nil?

        block = current.block
        name = current.arguments&.arguments&.first
        next unless block.is_a?(Prism::BlockNode) && (name.is_a?(Prism::SymbolNode) || name.is_a?(Prism::StringNode))

        found << [name.unescaped, (block.parameters&.location || block.opening_loc).end_offset]
      end
      found
    end
  end
end
