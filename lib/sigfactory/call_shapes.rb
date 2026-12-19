# frozen_string_literal: true
# rbs_inline: enabled

require "prism"

module Sigfactory
  # Pure: a Ruby text in, the defs whose one exit is a call written in a
  # shape whose result a shipped contract settles, out. Each comes with the
  # line of the call the shape starts on, whose receiver the checker must
  # type as Parameters. It knows Prism and nothing of Steep, files, or Rails.
  #
  # Two shapes return Parameters whatever the request holds:
  # - `require(:key).permit(...)`: among the classes a parameter value can
  #   be, only Parameters answers permit, and permit builds a new one.
  # - `expect(key: [:a, :b])`: with one key and a flat list of names,
  #   permit_hash keeps the key only when its value is Parameters, and expect
  #   returns the one value it required.
  # Either may be followed by merge or reverse_merge, which build a new
  # Parameters as permit does.
  # require with an array, expect with several keys, and expect with an
  # array of hashes or a nested hash return other things, and stay untyped.
  module CallShapes
    MERGES = %i[merge reverse_merge].freeze #: Array[Symbol]

    # @rbs line: Integer -- the line of the def
    # @rbs call: Integer -- the line of the require or expect call
    # @rbs name: String -- require or expect
    Found = Data.define(:line, :call, :name)

    # @rbs text: String
    #: (String) -> Array[Found]
    def self.scan(text)
      found = [] #: Array[Found]
      nodes = [Prism.parse(text).value] #: Array[Prism::Node]
      nodes.each do |node|
        nodes.concat(node.compact_child_nodes)
        next unless node.is_a?(Prism::DefNode)

        start = shaped(exit_of(node)) or next
        found << Found.new(line: node.location.start_line, call: start.location.start_line, name: start.name.to_s)
      end
      found
    end

    # The one value a def ends with, through statements alone: nil when a
    # return, a rescue, or an ensure gives it another way out.
    # @rbs fn: Prism::DefNode
    #: (Prism::DefNode) -> Prism::Node?
    def self.exit_of(fn)
      body = fn.body
      return unless body.is_a?(Prism::StatementsNode)
      return if fn.breadth_first_search { _1.is_a?(Prism::ReturnNode) }

      body.body.last
    end

    # The require or expect call that starts a shape, or nil.
    # @rbs node: Prism::Node?
    #: (Prism::Node?) -> Prism::CallNode?
    def self.shaped(node)
      return unless node.is_a?(Prism::CallNode) && !node.block && !node.safe_navigation?
      # merge and reverse_merge build a new Parameters from one, so a shape
      # may end in any number of them.
      return shaped(node.receiver) if MERGES.include?(node.name) && one_argument(node)

      if node.name == :permit
        inner = node.receiver
        return unless inner.is_a?(Prism::CallNode) && inner.name == :require && !inner.block && !inner.safe_navigation?
        return unless inner.receiver && one_argument(inner).then { _1.is_a?(Prism::SymbolNode) || _1.is_a?(Prism::StringNode) }

        inner
      elsif node.name == :expect
        return unless node.receiver

        hash = one_argument(node)
        return unless hash.is_a?(Prism::KeywordHashNode) || hash.is_a?(Prism::HashNode)
        return unless hash.elements.one?

        pair = hash.elements.first
        return unless pair.is_a?(Prism::AssocNode) && (pair.key.is_a?(Prism::SymbolNode) || pair.key.is_a?(Prism::StringNode))

        list = pair.value
        return unless list.is_a?(Prism::ArrayNode) && !list.elements.empty?
        return unless list.elements.all? { _1.is_a?(Prism::SymbolNode) || _1.is_a?(Prism::StringNode) }

        node
      end
    end

    # @rbs call: Prism::CallNode
    #: (Prism::CallNode) -> Prism::Node?
    def self.one_argument(call)
      args = call.arguments&.arguments || []
      args.first if args.one?
    end
  end
end
