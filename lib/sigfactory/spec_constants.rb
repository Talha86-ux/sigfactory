# frozen_string_literal: true
# rbs_inline: enabled

require "prism"
require_relative "outline"

module Sigfactory
  # A root declaration in RBS is visible in every checked file. Give it
  # only to a name confined to one spec, after its unconditional write.
  # The spec never runs here, so this says nothing about the value.
  class SpecConstants
    # @rbs @uses: Hash[String, Integer]
    # @rbs @local: Hash[String, Integer]
    # @rbs @dynamic: bool

    #: () -> void
    def initialize
      @uses = Hash.new(0)
      @local = {} #: Hash[String, Integer]
      @dynamic = false
    end

    # Count even spellings we cannot resolve. A second write, a qualified
    # path or a reference in a different namespace must rule the name out.
    # @rbs path: String
    # @rbs text: String
    #: (String, String) -> void
    def read(path, text)
      @dynamic ||= text.match?(/\b(?:const_set|remove_const|autoload)\b/)
      text.scan(/\b[A-Z]\w*\b/).each { |word| @uses[word.to_s] += 1 }
      return unless path.start_with?("spec/") && path.end_with?("_spec.rb")

      parsed = Prism.parse(text)
      return unless parsed.success?

      program = parsed.value
      writes = {} #: Hash[String, Integer]
      program.statements.body.each do |node|
        next unless node.is_a?(Prism::ConstantWriteNode)
          # A record already has a class declaration. RBS rejects a
          # second declaration of the same name as a value.
          next if Outline.record_maker(node.value)

        writes[node.name.to_s] = node.location.end_offset
      end
      return if writes.empty?

      reads = Hash.new(0) #: Hash[String, Integer]
      queue = [program] #: Array[Prism::Node]
      while (node = queue.pop)
        case node
        when Prism::ClassNode, Prism::ModuleNode, Prism::SingletonClassNode, Prism::ConstantPathNode, Prism::PreExecutionNode
          next
        when Prism::ConstantReadNode
          name = node.name.to_s
          finish = writes[name]
          reads[name] += 1 if finish && node.location.start_offset >= finish
        end
        queue.concat(node.compact_child_nodes)
      end
      reads.each { |name, count| @local[name] = count + 1 }
    end

    #: () -> Array[String]
    def names
      return [] if @dynamic

      @local.filter_map { |name, count| name if count == @uses[name] }.sort
    end
  end
end
