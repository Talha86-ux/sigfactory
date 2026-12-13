# frozen_string_literal: true

require_relative "../queries/portable_model_queries"

module PortablePolymorphicAssociations
  def self.belongs_to?(call)
    args = call.arguments&.arguments
    return false unless !call.block && args&.size == 2 && args.first.is_a?(Prism::SymbolNode)
    options = args.last
    return false unless options.is_a?(Prism::KeywordHashNode) && options.elements.one?
    entry = options.elements.first
    entry.is_a?(Prism::AssocNode) && entry.key.slice == "polymorphic:" && entry.value.is_a?(Prism::TrueNode)
  end

  def self.columns(model, name)
    key = "#{name}_id"
    discriminator = "#{name}_type"
    columns = model.fetch(:columns)
    key_column = columns.find { _1[:name] == key && _1[:type] == "::Integer?" }
    type_column = columns.find { _1[:name] == discriminator && _1[:type] == "::String?" }
    { foreign_key: key, foreign_type: discriminator } if key_column && type_column
  end

  def self.enrich(files, models, observation)
    return [] unless observation["polymorphic"]
    groups = PortableSchema.model_nodes(files.select { |path, _| path.start_with?("app/models/") }, true)
    statements = groups.transform_values { |definitions| definitions.first.last.body&.body || [] }
    rows = models.flat_map do |model|
      owner = model.fetch(:owner)
      calls = statements.fetch(owner).grep(Prism::CallNode)
      model.fetch(:associations).filter_map do |edge|
        next unless edge[:kind] == :belongs_to && edge[:reason] == "unsupported options"
        call = calls.find { _1.name == :belongs_to && _1.location.start_line == edge[:line] }
        next unless call && belongs_to?(call)
        keys = columns(model, edge.fetch(:name)) or next
        edge.merge!(**keys, type: "::ActiveRecord::Base?", polymorphic: true, reason: nil)
        { owner:, **edge }
      end
    end
    inverses = models.flat_map do |model|
      owner = model.fetch(:owner)
      calls = statements.fetch(owner).grep(Prism::CallNode)
      model.fetch(:associations).filter_map do |edge|
        next unless edge[:kind] == :has_many && edge[:reason] == "unsupported options"
        call = calls.find { _1.name == :has_many && _1.location.start_line == edge[:line] }
        declaration = call && PortableModelQueries.association_declaration(call)
        alias_name = declaration&.fetch(:options)&.match(/\Aas: :([a-z_][a-z_0-9]*)\z/)&.captures&.first
        next unless alias_name
        targets = models.select { _1[:table] == edge.fetch(:name) }
        next unless targets.one?
        target = targets.first.fetch(:owner)
        counterpart = rows.find { _1[:owner] == target && _1[:name] == alias_name }
        id = model.fetch(:columns).find { _1[:name] == "id" }
        next unless counterpart && id&.fetch(:type)
        keys = counterpart.slice(:foreign_type, :foreign_key)
        if id[:type] != "::Integer?"
          edge[:reason] = "unverified polymorphic key conversion"
          next({ owner:, owner_key_type: id.fetch(:type), **keys, **edge })
        end
        stem = edge.fetch(:name).split("_").map(&:capitalize).join
        interface = "::#{owner}::_#{stem}Polymorphic"
        edge.merge!(target:, polymorphic_as: alias_name, type: interface, reason: nil)
        { owner:, interface:, **keys, **edge }
      end
    end
    (rows + inverses).map do |row|
      path = groups.fetch(row.fetch(:owner)).first.first
      row.merge(path:, sha256: Digest::SHA256.hexdigest(files.fetch(path)),
        assumptions: ["Ordinary Active Record class resolution, keys and model construction",
          "Stored type and ID jointly identify an inverse association"])
    end
  end

  def self.signatures(rows)
    rows.filter_map do |row|
      next unless row[:polymorphic_as]
      "interface #{row.fetch(:interface)}\n#{PortableSchema.collection_readers(row.fetch(:target))}end\n"
    end.join
  end

  def self.probe(signature, rows)
    row = rows.find { _1[:polymorphic] }
    return { accepted: 0, rejected: 0 } unless row
    inverse = rows.find { _1[:polymorphic_as] }
    target, reader = row.values_at(:owner, :name)
    inverse_owner = (inverse || rows.find { _1[:owner_key_type] })&.fetch(:owner)
    narrow = inverse_owner ? "::#{inverse_owner}?" : "::String?"
    ruby = <<~RUBY
      class SigfactoryPolymorphicProbe
        def parent(note) = note.#{reader}
        def assumed(note) = note.#{reader}
      end
    RUBY
    rbs = <<~RBS
      class SigfactoryPolymorphicProbe
        def parent: (::#{target}) -> ::ActiveRecord::Base?
        def assumed: (::#{target}) -> #{narrow}
      end
    RBS
    expected = [[3, "Ruby::MethodBodyTypeMismatch"]]
    if inverse
      owner, name = inverse.values_at(:owner, :name)
      ruby << "class SigfactoryPolymorphicProbe\n  def inverse(owner) = owner.#{name}.map { |note| note }\nend\n"
      rbs << "class SigfactoryPolymorphicProbe\n  def inverse: (::#{owner}) -> ::Array[::#{inverse.fetch(:target)}]\nend\n"
    end
    actual = Portable.measure({ "app/polymorphic_probe.rb" => ruby }, signature + rbs)[:diagnostics]
    raise "Unexpected polymorphic diagnostics #{actual}" unless actual.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: inverse ? 2 : 1, rejected: expected.size }
  end
end
