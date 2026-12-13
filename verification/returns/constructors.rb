# frozen_string_literal: true

# Discover one stored positional parameter per plain class. These declarations
# describe direct construction and reads, not the app's intended input domain.
require "prism"
require "digest"
require_relative "readers"

module Constructors
  DYNAMIC = %i[instance_variable_set remove_instance_variable eval class_eval module_eval
               instance_eval define_method alias_method attr attr_accessor attr_writer].freeze

  def self.reject_reason(body, init, field, reader, declaration)
    body.breadth_first_search do |node|
      next false if node.equal?(init)
      if node.type.to_s.start_with?("instance_variable_") && !node.is_a?(Prism::InstanceVariableReadNode) &&
         node.name == field && !init.body.body.include?(node)
        return "another write to #{field}"
      end
      return "dynamic definition or write: #{node.name}" if node.is_a?(Prism::CallNode) && DYNAMIC.include?(node.name)
      return "custom constructor" if node.is_a?(Prism::DefNode) && node.receiver && node.name == :new
      return "reader redefined" if node.is_a?(Prism::DefNode) && node.name.to_s == reader && !node.equal?(declaration)
      false
    end
    nil
  end

  def self.inspect_class(node, selected_reader: nil, direct_reader: nil)
    return "not a plain class" if node.superclass || !node.constant_path.is_a?(Prism::ConstantReadNode)

    statements = node.body.body
    defs = statements.grep(Prism::DefNode).select { _1.name == :initialize && !_1.receiver }
    return "ambiguous constructor" unless defs.one?

    init = defs.first
    readers = reader_calls(statements)
    if direct_reader
      declaration, stored = direct_reader
      return "unsupported method" if declaration.equal?(init)
      reader = declaration.name.to_s
    elsif selected_reader
      declarations = readers.select { |call| call.arguments&.arguments&.any? { _1.is_a?(Prism::SymbolNode) && _1.unescaped == selected_reader } }
      return "ambiguous reader" unless declarations.one?
      declaration = declarations.first
      reader = selected_reader
    else
      return "expected one attr_reader" unless readers.one?
      declaration = readers.first
      args = declaration.arguments&.arguments
      return "expected one literal reader" unless args&.one? && args.first.is_a?(Prism::SymbolNode)
      reader = args.first.unescaped
    end
    return "unsupported reader name" unless reader.match?(/\A[a-z_]\w*[!?]?\z/)

    params = init.parameters
    return "unsupported parameters" unless params && params.compact_child_nodes.all? do |p|
      p.is_a?(Prism::RequiredParameterNode) ||
        (p.is_a?(Prism::OptionalParameterNode) && p.value.is_a?(Prism::StringNode)) ||
        (p.is_a?(Prism::OptionalKeywordParameterNode) && p.value.is_a?(Prism::FalseNode))
    end
    return "multiple defaults" if params.optionals.size > 1
    names = params.compact_child_nodes.map(&:name)
    return "ambiguous bindings" unless names.uniq == names
    return "unsupported constructor body" unless init.body.is_a?(Prism::StatementsNode) && init.body.body.all? do |stmt|
      next false unless stmt.is_a?(Prism::InstanceVariableWriteNode)
      value = stmt.value
      if value.is_a?(Prism::LocalVariableReadNode)
        value.depth.zero? && names.include?(value.name)
      else
        Readers::TYPES.key?(value.class) ||
          (value.is_a?(Prism::ArrayNode) || value.is_a?(Prism::HashNode)) && value.elements.empty?
      end
    end
    field = stored || :"@#{reader}"
    writes = init.body.body.select { _1.name == field }
    return "expected one assignment to #{field}" unless writes.one?
    return "no positional source" unless writes.first.value.is_a?(Prism::LocalVariableReadNode)

    pos = params.requireds + params.optionals
    slot = pos.index { _1.name == writes.first.value.name }
    return "no positional source" unless slot
    return "default on another argument" if params.optionals.any? && slot != params.requireds.size
    reason = reject_reason(node.body, init, field, reader, declaration)
    return reason if reason

    { owner: node.constant_path.name.to_s, reader:, at: declaration.location.start_line,
      constructor: init.location.start_line, assignment: writes.first.location.start_line, field: field.to_s, direct: !!direct_reader,
      positionals: pos.map { _1.name.to_s }, slot:, keywords: params.keywords.map { _1.name.to_s },
      default: params.optionals.first&.value&.unescaped,
      assumptions: ["ordinary Class#new", "no later write to #{field}", "no replacement of initialize or #{reader}"] }
  end

  def self.reader_calls(statements)
    statements.grep(Prism::CallNode).select do |call|
      call.name == :attr_reader && !call.receiver && !call.block
    end
  end

  def self.scan(files)
    candidates = []
    rejected = []
    definitions = Hash.new(0)
    files.each do |path, source|
      tree = Prism.parse(source)
      raise "Invalid source: #{path}" unless tree.success?

      tree.value.breadth_first_search do |node|
        next false unless node.is_a?(Prism::ClassNode)
        name = node.constant_path.slice
        definitions[name.delete_prefix("::")] += 1
        next false unless node.body.is_a?(Prism::StatementsNode)
        next false unless node.body.body.grep(Prism::DefNode).any? { _1.name == :initialize && !_1.receiver }
        result = inspect_class(node)
        if result.is_a?(String)
          rejected << { path:, owner: name, line: node.location.start_line, reason: result }
        elsif !tree.value.statements.body.include?(node)
          rejected << { path:, owner: name, reason: "nested or conditional class" }
        else
          candidates << result.merge(path:, sha256: Digest::SHA256.hexdigest(source))
        end
        false
      end
    end
    candidates.reject! do |item|
      next false if definitions[item[:owner]] == 1
      rejected << item.slice(:path, :owner).merge(reason: "reopened class")
      true
    end
    { candidates:, rejected: }
  end

  def self.signature(item)
    name = item.fetch(:owner)
    args = Array.new(item.fetch(:positionals).size, "top")
    args[item.fetch(:slot)] = "A"
    keywords = item.fetch(:keywords).map { "?#{_1}: top" }
    constructor = "[A] (#{(args + keywords).join(', ')}) -> ::#{name}[A]"
    if item[:default]
      omitted = (args.take(args.size - 1) + keywords).join(", ")
      constructor += "\n              | (#{omitted}) -> ::#{name}[::String]"
    end
    args[item[:slot]] = item[:default] ? "?T" : "T"
    initialize_type = "(#{(args + keywords).join(', ')}) -> void"
    "class ::#{name}[T]\n  def self.new: #{constructor}\n  private def initialize: #{initialize_type}\n  attr_reader #{item.fetch(:reader)}: T\nend\n"
  end
end
