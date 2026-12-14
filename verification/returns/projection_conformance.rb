# frozen_string_literal: true

# Check a parameter read in the installed Ruby file. Resolve its
# binding again from the live method and Prism, independently of the emitter.
require "prism"
require "digest"
require "json"
require_relative "local_returns"

module ProjectionConformance
  def self.selection(node)
    return unless node.parameters && node.body.is_a?(Prism::StatementsNode)
    slots = node.parameters.requireds
    return unless slots == node.parameters.compact_child_nodes
    return unless slots.all? { _1.is_a?(Prism::RequiredParameterNode) }
    return unless node.body.body.size == 1

    result = node.body.body.first
    if result.is_a?(Prism::ReturnNode)
      return unless result.arguments&.arguments&.size == 1
      result = result.arguments.arguments.first
    end
    return unless result.is_a?(Prism::LocalVariableReadNode) && result.depth.zero?

    names = slots.map(&:name)
    return unless names.uniq == names && names.include?(result.name)

    [names, names.index(result.name)]
  end

  def self.resolve(key, entry, scopes)
    gem, relative, owner, singleton, name = key
    scope = scopes.fetch([owner, singleton])
    method = Module.instance_method(:public_instance_method).bind_call(scope, name)
    path, line = method.source_location
    raise "Changed method" unless method.owner == scope && path == File.join(Gem.loaded_specs.fetch(gem).full_gem_path, relative)

    digest, methods = source_index(path)
    raise "Changed file" unless digest == entry.fetch("source_sha256")
    candidates = methods.fetch([name, line], [])
    raise "Ambiguous method" unless candidates.one?
    [method, candidates.first]
  end

  def self.source_index(path)
    stat = File.stat(path)
    revision = [stat.dev, stat.ino, stat.size, stat.mtime, stat.ctime]
    @source_indexes ||= {}
    cached = @source_indexes[path]
    return cached[1] if cached && cached.first == revision

    bytes = File.binread(path)
    tree = Prism.parse(bytes)
    raise "Invalid source" unless tree.success?
    methods = Hash.new { |hash, key| hash[key] = [] }
    tree.value.breadth_first_search do |node|
      methods[[node.name.to_s, node.location.start_line]] << node if node.is_a?(Prism::DefNode)
      false
    end
    result = [Digest::SHA256.hexdigest(bytes), methods]
    @source_indexes[path] = [revision, result]
    result
  end

  def self.receiver(key, scopes, scope)
    _, _, owner, singleton, = key
    if singleton
      scopes.fetch([owner, false])
    elsif Class === scope
      Class.instance_method(:allocate).bind_call(scope)
    else
      Object.new
    end
  end

  def self.verify(key, entry, scopes)
    method, node = resolve(key, entry, scopes)
    flow = nil
    if entry["flow"]
      names = entry.fetch("formals").map(&:to_sym)
      flow = LocalReturns.infer(node, names.map(&:to_s))
      raise "Changed local bindings" unless flow && JSON.parse(JSON.generate(flow)) == entry.fetch("flow")
      index = flow.fetch(:result).fetch(:slot)
    else
      names, index = selection(node)
    end
    raise "Unexpected binding" unless index && method.parameters == names.map { [:req, _1] }
    receiver = receiver(key, scopes, method.owner)
    inputs = [nil, false, 42, +"text", Object.new]
    inputs.each do |value|
      args = Array.new(names.size) { Object.new }
      args[index] = value
      actual = method.bind_call(receiver, *args)
      raise "Wrong projection #{key}" unless BasicObject.instance_method(:equal?).bind_call(actual, value)
    end
    row = { key:, arity: names.size, slot: index, cases: inputs.size }
    flow ? row.merge(formals: names, flow:) : row
  end
end
