# frozen_string_literal: true

require_relative "portable_association_extensions"
require_relative "portable_enum"

module PortableAssociationBlocks
  def self.aggregate(call)
    return unless call.is_a?(Prism::CallNode) && call.name == :sum && !call.block
    arguments = call.arguments&.arguments
    return unless arguments&.one? && arguments.first.is_a?(Prism::SymbolNode)
    column = PortableSchema.literal(arguments.first) or return
    filter = call.receiver
    return unless filter.is_a?(Prism::CallNode) && filter.name == :where && !filter.receiver && !filter.block
    filters = filter.arguments&.arguments
    return unless filters&.one? && filters.first.is_a?(Prism::KeywordHashNode) && filters.first.elements.one?
    entry = filters.first.elements.first
    return unless entry.is_a?(Prism::AssocNode) && entry.key.is_a?(Prism::SymbolNode) && entry.value.is_a?(Prism::StringNode)
    field = PortableSchema.literal(entry.key) or return
    { column:, field:, value: entry.value.unescaped }
  end

  def self.method_contract(block, reserved)
    return unless block.is_a?(Prism::BlockNode) && !block.parameters && block.body&.body&.one?
    method = block.body.body.first
    return unless method.is_a?(Prism::DefNode) && !method.receiver && !method.parameters && method.body&.body&.one?
    name = method.name.to_s
    return unless name.match?(/\A[a-z_]\w*[!?]?\z/) && !reserved.include?(name)
    result = aggregate(method.body.body.first) or return
    result.merge(name:, type: "(::Money | 0)", line: method.location.start_line)
  end

  def self.enrich(files, models, schema, observation)
    return [] unless observation["block_extension"]
    groups = PortableSchema.model_nodes(files.select { |path, _| path.start_with?("app/models/") }, true)
    tables = PortableSchema.tables(schema)
    models.flat_map do |owner|
      name = owner.fetch(:owner)
      path, klass = groups.fetch(name).first
      source = files.fetch(path)
      statements = klass.body&.body || []
      owner.fetch(:associations).filter_map do |edge|
        next unless edge[:kind] == :has_many && edge[:reason] == "unsupported options"
        association = edge.fetch(:name)
        next unless association.match?(/\A[a-z][a-z0-9]*(?:_[a-z][a-z0-9]*)*\z/)
        line = edge.fetch(:line)
        next unless source.lines.fetch(line - 1).rstrip.match?(/\A\s*has_many :#{association} do\z/)
        call = statements.grep(Prism::CallNode).find { _1.name == :has_many && _1.location.start_line == line }
        next unless call && call.arguments&.arguments&.one?
        method = method_contract(call.block, observation.fetch("reserved_relation_methods"))
        next unless method
        verified = PortableSchema.edge(owner, call, models, tables, block_extension: true)
        next unless verified[:type]
        target = models.find { _1[:owner] == verified[:target] }
        next unless target.fetch(:columns).any? { _1[:name] == method[:column] && _1[:codec] == :money }
        target_class = groups.fetch(target.fetch(:owner)).first.last
        enums = PortableEnum.contracts(target_class, target)
        next unless enums.any? { _1[:name] == method[:field] && _1[:mapping].key?(method[:value]) }
        stem = association.split("_").map(&:capitalize).join
        constant = "#{stem}AssociationExtension"
        next if source.match?(/\b#{constant}\b/)
        module_name = "#{name}::#{constant}"
        interface = "::#{name}::_#{stem}"
        edge.merge!(verified, reason: nil, block_extension: module_name, type: "(#{interface} & ::#{module_name})")
        { owner: name, association:, module: module_name, interface:, target: verified.fetch(:target),
          line:, path:, sha256: Digest::SHA256.hexdigest(source), methods: [method], block: true }
      end
    end
  end

  def self.annotate(files, rows)
    copies = files.dup
    rows.select { _1[:refined] }.group_by { _1.fetch(:path) }.each do |path, entries|
      lines = copies.fetch(path).lines
      entries.each do |row|
        lines.fetch(row.fetch(:line) - 1).sub!(/(?=\r?\n|\z)/, " # @implements ::#{row.fetch(:module)}")
      end
      copies[path] = lines.join
    end
    copies
  end
end
