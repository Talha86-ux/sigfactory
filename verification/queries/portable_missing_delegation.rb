# frozen_string_literal: true

require_relative "portable_model_queries"

module PortableMissingDelegation
  def self.declaration(call)
    return unless call.name == :delegate_missing_to && !call.receiver && !call.block
    args = call.arguments&.arguments
    return unless args && (1..2).cover?(args.size) && args.first.is_a?(Prism::SymbolNode)
    reader = PortableSchema.literal(args.first) or return
    return { reader:, allow_nil: false } if args.one?
    keywords = args.last
    return unless keywords.is_a?(Prism::KeywordHashNode) && keywords.elements.one?
    option = keywords.elements.first
    return unless option.is_a?(Prism::AssocNode) && option.key.slice == "allow_nil:"
    return unless option.value.is_a?(Prism::TrueNode) || option.value.is_a?(Prism::FalseNode)
    { reader:, allow_nil: option.value.is_a?(Prism::TrueNode), explicit_nil_policy: true }
  end

  def self.owner_contract(model, statements)
    return unless statements.all? do |node|
      node.is_a?(Prism::DefNode) ||
        (node.is_a?(Prism::CallNode) && !node.receiver && %i[attribute belongs_to delegate_missing_to].include?(node.name))
    end
    methods = statements.grep(Prism::DefNode).reject(&:receiver).map { _1.name.to_s }
    return unless (methods & %w[method_missing respond_to_missing?]).empty?
    methods + (model.fetch(:columns) + model.fetch(:associations)).filter_map { _1[:name] }
  end

  def self.forwarded_types(model, target, groups, reserved, allow_nil)
    owner = groups.fetch(model.fetch(:owner)).first.last
    shadowed = owner_contract(model, owner.body&.body || [])
    return {} unless shadowed
    target_node = groups.fetch(target.fetch(:name)).first.last
    visible = (target_node.body&.body || []).grep(Prism::CallNode).none? do |call|
      %i[private protected private_class_method undef_method remove_method].include?(call.name)
    end
    return {} unless visible
    target.fetch(:pluck_types).except(*shadowed, *reserved, "marshal_dump", "_dump").transform_values do |type|
      allow_nil && !RBS::Parser.parse_type(type).is_a?(RBS::Types::Optional) ? "(#{type})?" : type
    end
  end

  def self.render(text, files, schema, model_report)
    evidence = model_report.dig(:observation, "delegation")
    return [text, []] unless evidence
    groups = PortableSchema.model_nodes(files.select { |path, _| path.start_with?("app/models/") }, true)
    models = model_report.fetch(:models).to_h { [_1.fetch(:name), _1] }
    declarations = schema.fetch(:models).filter_map do |model|
      owner = model.fetch(:owner)
      path, klass = groups.fetch(owner).first
      calls = (klass.body&.body || []).grep(Prism::CallNode).select { _1.name == :delegate_missing_to }
      next unless calls.one?
      call = calls.first
      contract = declaration(call) or next
      edge = model.fetch(:associations).find { _1[:name] == contract[:reader] && _1[:type] }
      next unless edge && %i[belongs_to has_one].include?(edge[:kind])
      target = models[edge[:target]]
      readers = target ? forwarded_types(model, target, groups, evidence.fetch("reserved"), contract.fetch(:allow_nil)) : {}
      reason = "open polymorphic target" if edge[:polymorphic]
      reason ||= "method lookup not established" if readers.empty?
      contract.merge(owner:, target: edge[:target], path:, line: call.location.start_line,
        sha256: Digest::SHA256.hexdigest(files.fetch(path)), readers:, reason:,
        assumptions: ["Ordinary public association readers and delegation", "No later method overrides or extra loading"])
    end
    additions = declarations.map do |row|
      argument = ":#{row.fetch(:reader)}"
      argument += ", allow_nil: #{row.fetch(:allow_nil)}" if row[:explicit_nil_policy]
      listeners = row.fetch(:readers).map { |name, type| "  def #{name}: () -> #{type}\n" }.join
      "class ::#{row.fetch(:owner)}\n  def self.delegate_missing_to: (#{argument}) -> void\n#{listeners}end\n"
    end
    [text + additions.join, declarations]
  end

  def self.probe(signature, rows)
    row = rows.find { _1.fetch(:readers).any? }
    return { accepted: 0, rejected: 0 } unless row
    owner = row.fetch(:owner)
    readers = row.fetch(:readers)
    reader = readers.key?("status") ? "status" : readers.keys.first
    ruby = <<~RUBY
      class SigfactoryMissingDelegationProbe
        def read(record) = record.#{reader}
        def wrong(record) = record.#{reader}
      end
    RUBY
    rbs = <<~RBS
      class SigfactoryMissingDelegationProbe
        def read: (::#{owner}) -> #{readers.fetch(reader)}
        def wrong: (::#{owner}) -> ::Array[::String]
      end
    RBS
    actual = Portable.measure({ "app/missing_delegation_probe.rb" => ruby }, signature + rbs)[:diagnostics]
    expected = [[3, "Ruby::MethodBodyTypeMismatch"]]
    raise "Unexpected missing delegation diagnostics #{actual}" unless actual.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: 1, rejected: expected.size }
  end
end
