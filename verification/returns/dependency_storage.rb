# frozen_string_literal: true

require_relative "constructors"

module DependencyStorage
  def self.find(program, path, source)
    candidates = []
    structural = Hash.new(0)
    visit(program.statements, [], candidates, structural, module_scope: true)
    digest = Digest::SHA256.hexdigest(source) unless candidates.empty?
    rows = candidates.map { _1.merge(path:, sha256: digest) }
    [rows, structural]
  end

  def self.state(node)
    single = Constructors.inspect_class(node)
    return single if single.is_a?(Hash) && single[:default]

    names = Constructors.reader_calls(node.body.body).flat_map do |call|
      args = call.arguments&.arguments
      return single if !args || !args.all? { _1.is_a?(Prism::SymbolNode) }
      args.map(&:unescaped)
    end
    return single unless names.uniq == names
    facts = names.filter_map do |name|
      fact = Constructors.inspect_class(node, selected_reader: name)
      fact if fact.is_a?(Hash) && !fact[:default]
    end
    direct_readers(node.body.body).each do |candidate|
      fact = Constructors.inspect_class(node, direct_reader: candidate)
      facts << fact if fact.is_a?(Hash) && !fact[:default]
    end
    return single if facts.empty? || (single.is_a?(Hash) && facts.size == 1)

    common = facts.first.except(:reader, :at, :assignment, :field, :direct, :slot, :assumptions)
    common.merge(readers: facts.map { _1.slice(:reader, :at, :assignment, :field, :direct, :slot, :assumptions) })
  end

  def self.direct_readers(statements)
    public_scope = true
    statements.filter_map do |node|
      if node.is_a?(Prism::CallNode) && !node.receiver && !node.arguments && !node.block
        public_scope = false if %i[private protected].include?(node.name)
        public_scope = true if node.name == :public
      end
      next unless public_scope && node.is_a?(Prism::DefNode) && !node.receiver && !node.parameters
      next unless node.body.is_a?(Prism::StatementsNode) && node.body.body.one?
      expression = node.body.body.first
      if expression.is_a?(Prism::ReturnNode) && expression.arguments&.arguments&.one?
        expression = expression.arguments.arguments.first
      end
      [node, expression.name] if expression.is_a?(Prism::InstanceVariableReadNode)
    end
  end

  def self.multi_signature(row)
    name = "::#{row.fetch('owner')}"
    readers = row.fetch("readers")
    slots = readers.map { _1.fetch("slot") }.uniq.sort
    declared = slots.each_with_index.to_h { |slot, index| [slot, "T#{index}"] }
    generic = slots.each_with_index.to_h { |slot, index| [slot, "A#{index}"] }
    positional = row.fetch("positionals").each_index.to_a
    keywords = row.fetch("keywords").map { "?#{_1}: top" }
    constructor = (positional.map { generic.fetch(_1, "top") } + keywords).join(", ")
    initializer = (positional.map { declared.fetch(_1, "top") } + keywords).join(", ")
    members = readers.map do |reader|
      type = declared.fetch(reader.fetch("slot"))
      reader_name = reader.fetch("reader")
      reader["direct"] ? "  def #{reader_name}: () -> #{type}" : "  attr_reader #{reader_name}: #{type}"
    end
    ["class #{name}[#{declared.values.join(', ')}]",
     "  def self.new: [#{generic.values.join(', ')}] (#{constructor}) -> #{name}[#{generic.values.join(', ')}]",
     "  private def initialize: (#{initializer}) -> void", *members, "end", ""].join("\n")
  end

  def self.visit(statements, scope, candidates, structural, module_scope:)
    return unless statements.is_a?(Prism::StatementsNode)
    statements.body.each do |node|
      next unless node.is_a?(Prism::ClassNode) || node.is_a?(Prism::ModuleNode)
      path = node.constant_path.slice
      next unless path.match?(/\A(?:::)?[A-Z]\w*(?:::[A-Z]\w*)*\z/)
      explicit = path.start_with?("::")
      names = path.delete_prefix("::").split("::")
      nesting = explicit ? names : scope + names
      owner = nesting.join("::")
      structural[owner] += 1
      if !explicit && names.size > 1 && !scope.empty?
        structural[names.join("::")] += 1
      end
      if module_scope && node.constant_path.is_a?(Prism::ConstantReadNode) &&
         node.is_a?(Prism::ClassNode) && node.body.is_a?(Prism::StatementsNode) &&
         node.body.body.grep(Prism::DefNode).any? { _1.name == :initialize }
        fact = state(node)
        if fact.is_a?(Hash)
          candidates << fact.merge(owner:, lexical: scope)
        end
      end
      visit(node.body, nesting, candidates, structural,
            module_scope: module_scope && node.is_a?(Prism::ModuleNode) && node.constant_path.is_a?(Prism::ConstantReadNode))
    end
  end
end
