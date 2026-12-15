# frozen_string_literal: true

require "digest"
require "rbs"
require "yaml"

# Reading generated node fields requires both the schema and its locked implementation.
module DependencyPrismNodes
  OBSERVED_BY = %w[dependency_prism_nodes_conformance].freeze

  RUN_TIME_VALUES = {
    "Prism node classes and field readers" => "guarded: each class, reader owner, source file and parameter list must match the locked schema",
    "Prism::Reflection.fields_for" => "guarded: the loaded field names and kinds must match the schema for every node"
  }.freeze

  SOURCES = {
    "config.yml" => "d7dd546696d90202ac0582df61683130b029a39bece540f6ad1b4530e9a673f0",
    "ext/prism/api_node.c" => "44ee56bb759283bb575706605145d51ab9d7647b04509c968266607a49723375",
    "lib/prism/node.rb" => "9a65c5cbaedace941b2a1a765c55c3cb4f01318c33b1e6282e9d685899ab17c9",
    "lib/prism/reflection.rb" => "4dc938c61fbddabbf909e417571f80708bf5278cb7027cf1fd1f5d087f1ea3df"
  }.freeze
  TYPES = {
    "node" => ["::Prism::Node", "NodeField"], "node?" => ["::Prism::Node?", "OptionalNodeField"],
    "node[]" => ["::Array[::Prism::Node]", "NodeListField"],
    "location" => ["::Prism::Location", "LocationField"], "location?" => ["::Prism::Location?", "OptionalLocationField"],
    "constant" => ["::Symbol", "ConstantField"], "constant?" => ["::Symbol?", "OptionalConstantField"],
    "constant[]" => ["::Array[::Symbol]", "ConstantListField"], "string" => ["::String", "StringField"],
    "integer" => ["::Integer", "IntegerField"], "uint32" => ["::Integer", "IntegerField"],
    "uint8" => ["::Integer", "IntegerField"], "double" => ["::Float", "FloatField"]
  }.freeze
  # Ruby texts parsed to see each reader answer on a real tree. They are no
  # lines of Prism's source, so their name keeps them out of the markers.
  EXAMPLES = [
    "module Fixture; class Main < Object; def action(value = 1, out: nil); [value, out, 2.25]; end; end; end",
    "thing&.read(1, count: 2) { |item| item.to_s }; data = { title: 'text', enabled: true }; data[:title]",
    "case value; in [head, *tail]; head; else; nil; end",
    "module Broken; def"
  ].freeze

  def self.scan(sources)
    hashes = sources.slice(*SOURCES.keys).transform_values { Digest::SHA256.hexdigest(_1) }
    return unless hashes == SOURCES
    { sources: hashes, nodes: fields(sources.fetch("config.yml")) }
  end

  def self.fields(config)
    YAML.safe_load(config).fetch("nodes").to_h do |definition|
      name = definition.fetch("name")
      raise "Invalid Prism node name" unless name.match?(/\A[A-Z]\w*Node\z/)
      fields = definition.fetch("fields", []).to_h do |field|
        member = field.fetch("name")
        kind = field.fetch("type")
        raise "Unknown Prism field" unless member.match?(/\A[a-z][a-z0-9_]*\z/) && TYPES.key?(kind)
        [member, kind]
      end
      [name, fields]
    end
  end

  def self.observe(root, plan)
    node_file = File.join(root, "lib/prism/node.rb")
    reflection_file = File.join(root, "lib/prism/reflection.rb")
    [node_file, reflection_file].each do |path|
      return { unresolved: "loaded Prism node source differs from archive" } unless File.file?(path) &&
        Digest::SHA256.file(path).hexdigest == plan.fetch("sources").fetch(path.delete_prefix(root))
    end
    return { unresolved: "Prism node reflection is unavailable" } unless defined?(Prism::Reflection) &&
      Prism::Reflection.method(:fields_for).source_location&.first == reflection_file
    check_readers(plan.fetch("nodes"), node_file)
  end

  def self.check_readers(nodes, node_file)
    nodes.each do |name, fields|
      klass = Prism.const_get(name, false)
      raise "Different Prism node class #{name}" unless klass.superclass == Prism::Node
      reflected = Prism::Reflection.fields_for(klass.allocate).reject { _1.is_a?(Prism::Reflection::FlagsField) }
      actual = reflected.to_h { [_1.name.to_s, _1.class.name.delete_prefix("Prism::Reflection::")] }
      expected = fields.transform_values { TYPES.fetch(_1).last }
      raise "Different Prism node fields #{name}" unless actual == expected
      fields.each_key do |field|
        method = klass.public_instance_method(field)
        unless method.owner == klass && method.parameters.empty? && method.source_location&.first == node_file
          raise "Different Prism getter #{name}##{field}"
        end
      end
    end
    sampled = EXAMPLES.flat_map do |source|
      [Prism.parse(source).value].tap do |queue|
        queue.each { queue.concat(_1.compact_child_nodes) }
      end
    end
    observed = sampled.flat_map do |node|
      name = node.class.name.delete_prefix("Prism::")
      nodes.fetch(name).map do |field, kind|
        raise "Unexpected parsed Prism field #{name}##{field}" unless kind?(kind, node.public_send(field))
        [name, field]
      end
    end.uniq.sort
    { classes: nodes.size, fields: nodes.values.sum(&:size), sampled_fields: observed }
  end

  def self.kind?(kind, value)
    return value.nil? || kind?(kind.delete_suffix("?"), value) if kind.end_with?("?")
    return value.is_a?(Array) && value.all? { kind?(kind.delete_suffix("[]"), _1) } if kind.end_with?("[]")
    classes = { "node" => Prism::Node, "location" => Prism::Location, "constant" => Symbol,
      "string" => String, "integer" => Integer, "uint8" => Integer, "uint32" => Integer, "double" => Float }
    value.is_a?(classes.fetch(kind))
  end

  def self.render(directory, selected, boot)
    evidence = boot.dig("native_prism", "nodes")
    return ["", []] unless evidence && !evidence["unresolved"]
    nodes = selected.fetch("gems").find { _1.fetch("name") == "prism" }.fetch("native_prism").fetch("nodes").fetch("nodes")
    unless evidence.values_at("classes", "fields") == [nodes.size, nodes.values.sum(&:size)] &&
        evidence.fetch("sampled_fields").all? { |owner, field| nodes.fetch(owner).key?(field) }
      raise "Different Prism node conformance evidence"
    end
    base = %w[readers.rbs dependency_storage.rbs].map { File.binread(File.join(directory, "sig", _1)) }.join("\n")
    existing = RBS::Parser.parse_signature(base).last.each_with_object({}) do |declaration, keys|
      next unless declaration.respond_to?(:members)
      declaration.members.each do |member|
        if member.is_a?(RBS::AST::Members::MethodDefinition) && member.kind == :instance
          keys[[declaration.name.to_s, member.name.to_s]] = true
        end
      end
    end
    rows = []
    output = nodes.filter_map do |name, fields|
      owner = "::Prism::#{name}"
      methods = fields.except(*fields.keys.select { existing[[owner, _1]] })
      next if methods.empty?
      lines = methods.map do |field, kind|
        type = TYPES.fetch(kind).first
        rows << { owner:, field:, kind:, type: }
        "  def #{field}: () -> #{type}\n"
      end
      "class #{owner} < ::Prism::Node\n#{lines.join}end\n"
    end
    ["class ::Prism::Node\nend\nclass ::Prism::Location\nend\n" + output.join, rows]
  end

  def self.read(directory, selected, boot)
    expected, rows = render(directory, selected, boot)
    path = File.join(directory, "sig/prism_nodes.rbs")
    text = File.file?(path) ? File.binread(path) : ""
    raise "Changed Prism node signatures" unless text == expected
    [text, rows]
  end
end
