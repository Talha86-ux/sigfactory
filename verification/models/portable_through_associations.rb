# frozen_string_literal: true

require_relative "portable_association_extensions"
require_relative "../queries/portable_model_queries"

module PortableThroughAssociations
  def self.direct(model, name, models, groups)
    edge = model.fetch(:associations).find { _1[:name] == name && _1[:kind] == :has_many && _1[:type] && !_1[:through] }
    return unless edge && !edge[:block_extension]
    klass = groups.fetch(model.fetch(:owner)).first.last
    call = (klass.body&.body || []).grep(Prism::CallNode).find do |node|
      node.name == :has_many && node.location.start_line == edge.fetch(:line)
    end
    remote = models.fetch(edge.fetch(:target))
    edge if call && PortableModelQueries.association_contract(edge, call, PortableModelQueries.attributes(remote).keys)
  end

  def self.enrich(files, models, observation)
    return [] unless observation["through"]
    groups = PortableSchema.model_nodes(files.select { |path, _| path.start_with?("app/models/") }, true)
    models = models.to_h { [_1.fetch(:owner), _1] }
    models.values.flat_map do |owner|
      owner_name = owner.fetch(:owner)
      path, klass = groups.fetch(owner_name).first
      calls = (klass.body&.body || []).grep(Prism::CallNode)
      owner.fetch(:associations).filter_map do |edge|
        next unless edge[:kind] == :has_many && edge[:reason] == "unsupported options"
        call = calls.find { _1.name == :has_many && _1.location.start_line == edge[:line] }
        declaration = call && PortableModelQueries.association_declaration(call)
        through = declaration&.fetch(:options)&.match(/\Athrough: :([a-z_][a-z_0-9]*)\z/)&.captures&.first
        next unless through
        bridge_edge = direct(owner, through, models, groups) or next
        bridge = models.fetch(bridge_edge.fetch(:target))
        name = edge.fetch(:name)
        source = direct(bridge, name, models, groups) or next
        target = models.fetch(source.fetch(:target))
        next if bridge.fetch(:associations).any? { _1[:name] == target.fetch(:stem) && _1[:name] != name }
        stem = name.split("_").map(&:capitalize).join
        interface = "::#{owner_name}::_#{stem}Through"
        edge.merge!(target: target.fetch(:owner), through:, type: interface, reason: nil)
        { owner: owner_name, name:, path:, line: edge.fetch(:line), sha256: Digest::SHA256.hexdigest(files.fetch(path)),
          bridge: bridge.fetch(:owner), target: target.fetch(:owner), through:, interface:,
          bridge_foreign_key: bridge_edge.fetch(:foreign_key), source_foreign_key: source.fetch(:foreign_key),
          delete_all: observation.dig("through", "deleted") == true,
          assumptions: ["Conventional inflection and foreign keys", "Direct, unambiguous source and intermediate associations",
            "Ordinary Active Record query and association dispatch"] }
      end
    end
  end

  def self.initial(row)
    "interface #{row.fetch(:interface)}\n#{PortableSchema.collection_readers(row.fetch(:target))}end\n"
  end

  def self.specialize(signature, rows, models)
    return signature if rows.empty?
    declarations = RBS::Parser.parse_signature(signature).last.grep(RBS::AST::Declarations::Interface).to_h { [_1.name.to_s, _1] }
    rows.each do |row|
      name = row.fetch(:target)
      next unless models.any? { _1.fetch(:name) == name && _1.fetch(:collection) }
      target = "::#{name}"
      collection = row.fetch(:interface)
      query = "#{collection}Query"
      chain = "#{collection}WhereChain"
      replacements = { "#{target}::_Query" => query, "#{target}::_WhereChain" => chain }
      collection_methods = PortableAssociationExtensions.members(declarations.fetch("#{target}::_Rows"), replacements, %i[where order],
        excluding: [:create!])
      query_methods = PortableAssociationExtensions.members(declarations.fetch("#{target}::_Query"), replacements,
        %i[where order limit includes], excluding: [:destroy_all])
      chain_methods = PortableAssociationExtensions.members(declarations.fetch("#{target}::_WhereChain"), replacements, [:not])
      signature.sub!(initial(row), "interface #{collection}\n#{collection_methods}  def first!: () -> #{target}\nend\n") or
        raise "Missing through association interface"
      query_methods += "  def delete_all: () -> ::Integer\n" if row[:delete_all]
      signature << "interface #{query}\n#{query_methods}end\ninterface #{chain}\n#{chain_methods}end\n"
      row[:refined] = true
    end
    signature
  end

  def self.probe(signature, rows)
    row = rows.find { _1[:refined] }
    return { accepted: 0, rejected: 0 } unless row
    owner, name, bridge, target = row.values_at(:owner, :name, :bridge, :target)
    ruby = <<~RUBY
      class SigfactoryThroughProbe
        def target(owner) = owner.#{name}.first!
        def filtered(owner) = owner.#{name}.where.not(id: 0).order(:id).limit(1).first!
        def created(bridge) = bridge.#{name}.create!
        def unsupported(owner) = owner.#{name}.create!
        def destructive(owner) = owner.#{name}.where(id: 1).destroy_all
        def cleared(owner) = owner.#{name}.where(id: 1).delete_all
      end
    RUBY
    rbs = <<~RBS
      class SigfactoryThroughProbe
        def target: (::#{owner}) -> ::#{target}
        def filtered: (::#{owner}) -> ::#{target}
        def created: (::#{bridge}) -> ::#{target}
        def unsupported: (::#{owner}) -> ::#{target}
        def destructive: (::#{owner}) -> ::Array[::#{target}]
        def cleared: (::#{owner}) -> ::Integer
      end
    RBS
    observed = Portable.measure({ "app/through_probe.rb" => ruby }, signature + rbs)[:diagnostics]
    expected = [[5, "Ruby::NoMethod"], [6, "Ruby::NoMethod"]]
    expected << [7, "Ruby::NoMethod"] unless row[:delete_all]
    raise "Unexpected through association diagnostics #{observed}" unless observed.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: 6 - expected.size, rejected: expected.size }
  end
end
