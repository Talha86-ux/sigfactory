# frozen_string_literal: true

# The rule of a tally's maximum: in a private helper of a class the object
# contract typed, an early return on an empty input, then `tally` of that
# input, then `max_by` on the counts gives a key of the input's element
# type and its Integer count, never nil. The contract writes no signature:
# it puts a type assertion at the end of the `max_by` line of the checked
# file, and the checker of the stages after it reads that copy. README.md
# beside this file says what it stands on.
#
# Boundary: this file reads the checked files and the rows of the object
# contract, and puts notes in the checked files. It runs no code of the
# application; tally_conformance.rb runs tally and max_by on CRuby.

require "prism"
require_relative "../../contract"
require_relative "../../../models/portable_schema"
require_relative "../../../values/portable_objects"
require_relative "../../../values/portable_tally"

module Contracts
  class Tally < Contract
    about "After an early return on an empty input and a tally of that input, max_by on the counts gives a key of the input's element type and its Integer count."
    # It reads the rows of the object contract: the helpers and their inputs.
    after "objects"

    # It runs tally and max_by on CRuby with the keys the model prints.
    observed_by "tally_conformance"
    assumes "ordinary Array, Hash and Enumerable dispatch with a homogeneous input",
      "no external mutation between the guard and tally or on the fresh hash"

    ELEMENT = /\A::(?:String|Integer|Symbol)\z/

    def self.write(page)
      # The object contract notes its rows, an empty list where it typed no class.
      rows = page.report.dig(:contracts, :objects, :rows) || []
      facts = facts(page.checked, rows)
      facts.each { page.annotate(_1.fetch(:path), _1.fetch(:line), "#: #{_1.fetch(:type)}") }
      page.note(facts:)
    end

    # Each max_by line that can take the note, with what the contract read
    # there. A line that already ends in other text, such as a comment or
    # the note of an earlier row, takes none.
    def self.facts(checked, rows)
      noted = []
      rows.filter_map do |row|
        element = row[:input][/\A::Array\[(.+)\]\z/, 1]
        next unless element && ELEMENT.match?(element)
        path = row.fetch(:path)
        source = checked.fetch(path)
        klass = PortableSchema.parse(source).grep(Prism::ClassNode).find { _1.constant_path.slice == row[:owner] }
        helper = klass&.body&.body&.grep(Prism::DefNode)&.find { _1.name.to_s == row[:helper] }
        fact = extract(helper, element) or next
        line = source.lines.fetch(fact[:line] - 1)
        next unless line.byteslice(fact[:column]..).strip.empty? && !noted.include?([path, fact[:line]])
        noted << [path, fact[:line]]
        fact.merge(path:, owner: row[:owner], helper: row[:helper])
      end
    end

    def self.read_only_test?(node, arrays, hashes)
      case node
      when Prism::AndNode, Prism::OrNode
        read_only_test?(node.left, arrays, hashes) && read_only_test?(node.right, arrays, hashes)
      when Prism::CallNode
        receiver = node.receiver
        args = node.arguments&.arguments
        node.block.nil? && !node.safe_navigation? && %i[== > >= < <=].include?(node.name) &&
          args&.one? && args.first.is_a?(Prism::IntegerNode) && receiver.is_a?(Prism::CallNode) &&
          (arrays + hashes).any? { PortableTally.call?(receiver, _1, :size) && !receiver.arguments && !receiver.block }
      else
        false
      end
    end

    def self.harmless?(node, input, hash)
      if PortableTally.returns?(node)
        read_only_test?(node.predicate, [input], [hash])
      elsif node.is_a?(Prism::LocalVariableWriteNode)
        ![input, hash].include?(node.name) && node.value.is_a?(Prism::ArrayNode) && node.value.elements.empty?
      else
        false
      end
    end

    def self.max_by?(node, hash)
      return false unless node.is_a?(Prism::MultiWriteNode) && !node.rest && node.rights.empty? &&
                          node.lefts.size == 2 && node.lefts.all? { _1.is_a?(Prism::LocalVariableTargetNode) }
      value = node.value
      return false unless PortableTally.call?(value, hash, :max_by) && !value.arguments && value.block.is_a?(Prism::BlockNode)
      block = value.block
      params = block.parameters
      return false unless params.is_a?(Prism::BlockParametersNode) && params.locals.empty?
      args = params.parameters
      return false unless args&.requireds&.size == 2 && args.compact_child_nodes.all? { _1.is_a?(Prism::RequiredParameterNode) }
      read = block.body&.body&.first if block.body.is_a?(Prism::StatementsNode) && block.body.body.one?
      read.is_a?(Prism::LocalVariableReadNode) && read.name == args.requireds.last.name && read.depth.zero?
    end

    # In the supported prefix, every path to max_by follows the nonempty
    # branch and keeps the tally hash as it was.
    def self.extract(helper, element)
      return unless helper && helper.body.is_a?(Prism::StatementsNode)
      input = PortableObjects.parameter(helper)
      guard, tally, *tail = helper.body.body
      return unless input && PortableTally.returns?(guard) && PortableTally.call?(guard.predicate, input, :empty?) &&
                    !guard.predicate.arguments && !guard.predicate.block
      return unless tally.is_a?(Prism::LocalVariableWriteNode) && tally.name != input &&
                    PortableTally.call?(tally.value, input, :tally) && !tally.value.arguments && !tally.value.block
      tail.each do |statement|
        if max_by?(statement, tally.name)
          return { line: statement.location.end_line, column: statement.location.end_column,
                   guard: guard.location.start_line, tally: tally.location.start_line,
                   variables: statement.lefts.map { _1.name.to_s }, type: "[#{element}, ::Integer]" }
        end
        break unless harmless?(statement, input, tally.name)
      end
      nil
    end
  end
end
