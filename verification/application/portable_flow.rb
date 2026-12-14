# frozen_string_literal: true

# Model normal returns of single-key finders and literal fixture access
# in tests. Do not evaluate YAML tags, ERB, helpers or callbacks.
require "psych"
require_relative "../models/portable_schema"
require_relative "../dependencies/inventory"
require_relative "portable_returns"
require_relative "../dependencies/method_digests"

module PortableFlow
  def self.rails(lock, cache)
    gem = Inventory.packages(lock, cache).find { _1[:name] == "activerecord" }
    raise unless gem && gem[:sha256]
    expected = {
      "lib/active_record/test_fixtures.rb" => ["return_single_record = fixture_names.size == 1",
                                               "fixture_names = @loaded_fixtures[fs_name].fixtures.keys if fixture_names.empty?",
                                               "return_single_record ? instances.first : instances"],
      "lib/active_record/persistence.rb" => ["def reload(options = nil)", "@attributes = fresh_object.instance_variable_get(:@attributes)"],
      "lib/active_record/core.rb" => ["cached_find_by(hash.keys, hash.values)",
                                      "find_by(*args) || where(*args).raise_record_not_found_exception!"],
      "lib/active_record/relation/finder_methods.rb" => ["where(arg, *args).take", "where(arg, *args).take!"]
    }
    evidence = {}
    Inventory.sources(File.join(cache, "#{gem.fetch(:id)}.gem")) do |path, entry|
      patterns = expected.delete(path) or next
      source = entry.read
      lines = patterns.map { MethodDigests.find(source, _1)&.succ }
      raise "premise stopped: #{path} lacks a marker or holds an unreviewed body" unless
        lines.all? && MethodDigests.reviewed?(gem.fetch(:id), path, source, patterns, lines)
      evidence[path] = { digest: Digest::SHA256.hexdigest(source), lines: }
    end
    raise unless expected.empty?
    evidence
  end

  def self.labels(bytes)
    # Ordinary inline ERB values remain opaque. Assume they do not emit
    # YAML structure. Skip dynamic keys, conditionals and custom mappings.
    return [] if bytes.lines.any? { _1.include?("<%") && !_1.match?(/\A +\w+: +<%=[^%]+%>\s*\z/) }
    docs = Psych.parse_stream(bytes).children
    return [] unless docs.one? && docs.first.root.is_a?(Psych::Nodes::Mapping)
    pairs = docs.first.root.children.each_slice(2).to_a
    return [] unless pairs.all? do |k, v|
      k.is_a?(Psych::Nodes::Scalar) && k.value.match?(PortableSchema::IDENT) &&
        !%w[_fixture DEFAULTS].include?(k.value) && v.is_a?(Psych::Nodes::Mapping)
    end
    keys = pairs.map { |k, _| k.value }
    keys.uniq == keys ? keys : []
  rescue Psych::SyntaxError
    []
  end

  # Either spelling of the test case class: nested in `module ActiveSupport`,
  # or `class ActiveSupport::TestCase` at the top (CodeTriage).
  def self.all_fixtures?(text)
    declares = lambda do |klass, name|
      klass.is_a?(Prism::ClassNode) && klass.constant_path.slice == name &&
        klass.body&.body&.any? { _1.is_a?(Prism::CallNode) && _1.slice == "fixtures :all" }
    end
    PortableSchema.parse(text).any? do |node|
      next true if declares.(node, "ActiveSupport::TestCase")
      next false unless node.is_a?(Prism::ModuleNode) && node.constant_path.slice == "ActiveSupport"
      node.body&.body&.any? { declares.(_1, "TestCase") }
    end
  end

  def self.fixtures(root, files, models)
    return {} unless all_fixtures?(files.fetch("test/test_helper.rb", ""))
    models.filter_map do |model|
      name = model.fetch(:table)
      path = "test/fixtures/#{name}.yml"
      file = File.join(root, path)
      next unless File.file?(file) && File.realpath(file).start_with?(root + "/")
      source = File.binread(file)
      names = labels(source)
      next if names.empty?
      [name, { labels: names, owner: model.fetch(:owner), path:, digest: Digest::SHA256.hexdigest(source) }]
    end.to_h
  end

  # The other fixture sets `fixtures :all` loads, each file under
  # test/fixtures by its accessor: the path with `/` as `_`. Their model
  # is not settled, so their records stay untyped.
  def self.loose_fixtures(root, files, known)
    return {} unless all_fixtures?(files.fetch("test/test_helper.rb", ""))
    base = File.join(root, "test/fixtures")
    Dir.glob("**/*.yml", base:).sort.filter_map do |relative|
      name = relative.delete_suffix(".yml").tr("/", "_")
      file = File.join(base, relative)
      next if known.key?(name) || !name.match?(/\A[a-z_][a-z0-9_]*\z/) || !File.realpath(file).start_with?(root + "/")
      [name, labels(File.binread(file))]
    end.to_h
  end

  def self.result(call, fixtures, bindings, models)
    return unless call.is_a?(Prism::CallNode) && !call.block && !call.safe_navigation?
    args = call.arguments&.arguments
    return unless args&.one?
    if !call.receiver && (fixture = fixtures[call.name.to_s])
      key = args.first
      return unless key.is_a?(Prism::SymbolNode) && fixture.fetch(:labels).include?(key.unescaped)
      return { via: "fixture", table: call.name.to_s, key: key.unescaped, owner: fixture.fetch(:owner), optional: false }
    end
    return unless %i[find_by find_by!].include?(call.name)
    return unless args.first.is_a?(Prism::KeywordHashNode) && args.first.elements.one?
    kv = args.first.elements.first
    return unless kv.is_a?(Prism::AssocNode) && kv.key.is_a?(Prism::SymbolNode)
    key = kv.key.unescaped
    receiver = call.receiver
    if receiver.is_a?(Prism::ConstantReadNode)
      model = models[receiver.name.to_s]
    elsif receiver.is_a?(Prism::CallNode) && !receiver.arguments && !receiver.block &&
          !receiver.safe_navigation? && receiver.receiver.is_a?(Prism::InstanceVariableReadNode)
      prior = bindings[receiver.receiver.name]
      return unless prior && !prior[:optional]
      edge = models.fetch(prior[:owner])[:associations].find do |candidate|
        candidate[:name] == receiver.name.to_s && PortableSchema.direct_collection?(candidate)
      end
      model = models[edge[:target]] if edge
    end
    return unless model && model[:columns].any? { _1[:name] == key && _1[:type] }
    { via: call.name.to_s, owner: model[:owner], optional: call.name == :find_by, key: }
  end

  def self.setup(klass, fixtures, models)
    return {} unless klass.body.is_a?(Prism::StatementsNode)
    writes = Hash.new(0)
    klass.breadth_first_search do |n|
      if n.type.to_s.start_with?("instance_variable_") && !n.is_a?(Prism::InstanceVariableReadNode)
        writes[n.name] += 1
      end
      false
    end
    calls = klass.body.body.select { _1.is_a?(Prism::CallNode) && !_1.receiver && _1.name == :setup }
    return {} unless calls.one? && !calls.first.arguments && calls.first.block.is_a?(Prism::BlockNode)
    body = calls.first.block.body
    return {} unless body.is_a?(Prism::StatementsNode)
    return {} if body.breadth_first_search { |n| %i[next_node break_node return_node].include?(n.type) }
    bindings = {}
    body.body.each do |node|
      next unless node.is_a?(Prism::InstanceVariableWriteNode) && writes[node.name] == 1
      next unless node.name.match?(/\A@[a-z_]\w*\z/)
      value = result(node.value, fixtures, bindings, models) or next
      bindings[node.name] = value.merge(line: node.location.start_line)
    end
    bindings
  end

  def self.finders(model, singleton)
    fields = model[:columns].select { _1[:type] }
    return "" if fields.empty?
    %w[find_by find_by!].map do |name|
      arms = fields.map { "(#{_1[:name]}: #{_1.fetch(:input_type, _1[:type])}) -> ::#{model[:owner]}#{'?' if name == 'find_by'}" }
      "  def #{'self.' if singleton}#{name}: #{arms.join("\n    | ")}\n"
    end.join
  end

  def self.render(root, files, report, text)
    models = report.fetch(:models).to_h { [_1[:owner], _1] }
    fixtures = fixtures(root, files, models.values)
    returns = {}
    groups = PortableSchema.model_nodes(files.select { |path, _| path.start_with?("app/") }, true)
    targets = models.values.flat_map do |model|
      model[:associations].filter_map { _1[:target] if PortableSchema.direct_collection?(_1) }
    end
    models.each_value do |model|
      node = groups.fetch(model[:owner]).first.last
      methods = (node.body&.body || []).grep(Prism::DefNode)
      raise "Overridden finder" if methods.any? { _1.receiver && %i[find_by find_by!].include?(_1.name) }
      rows = PortableReturns.scan(node, model, models)
      returns[model[:owner]] = rows
      members = rows.map { "  def #{_1[:name]}: () -> #{_1[:type]}\n" }.join
      members << "  def reload: () -> self\n" unless model[:blocked].include?("reload")
      head = PortableSchema.header(text, "::#{model[:owner]}") + "\n"
      text = text.sub(head, head + members + finders(model, true))
      head = "interface ::#{model[:owner]}::_Rows\n"
      if targets.include?(model[:owner])
        filters = %w[select reject].map { "  def #{_1}: () { (::#{model[:owner]}) -> boolish } -> ::Array[::#{model[:owner]}]\n" }.join
        # select with columns, not a block, is a query of those columns only, whose
        # records lack the rest; that stays untyped.
        filters = filters.sub(/(def select: .*)\n/) { "#{$1}\n    | (*untyped) -> untyped\n" }
        text = text.sub(head, head + filters + finders(model, false))
      end
    end
    loose = loose_fixtures(root, files, fixtures)
    unless fixtures.empty? && loose.empty?
      text << "class ::ActiveSupport::TestCase\n"
      loose.each do |name, labels|
        label = labels.empty? ? "(::Symbol | ::String)" : "(#{labels.map { ":#{_1}" }.join(' | ')} | ::String)"
        text << "  def #{name}: (#{label}) -> untyped\n    | () -> ::Array[untyped]\n" \
                "    | (#{label}, #{label}, *#{label}) -> ::Array[untyped]\n"
      end
      fixtures.each do |name, set|
        label = "(#{set[:labels].map { ":#{_1}" }.join(' | ')} | ::String)"
        # A label is one of the set's or any String: Rails reads a String
        # label the same way, and raises on any label the set lacks.
        # One label gives its record; none gives every record of the set,
        # and two or more give theirs in order.
        text << "  def #{name}: (#{label}) -> ::#{set[:owner]}\n" \
                "    | () -> ::Array[::#{set[:owner]}]\n" \
                "    | (#{label}, #{label}, *#{label}) -> ::Array[::#{set[:owner]}]\n"
      end
      text << "end\n"
    end
    bindings = {}
    report.fetch(:assertions).fetch(:classes).each do |row|
      klass = PortableSchema.class_at(files.fetch(row[:path]), row[:line])
      vars = setup(klass, fixtures, models)
      next if vars.empty?
      bindings[row[:name]] = vars
      text << "class ::#{row[:name]}\n"
      vars.each { |var, type| text << "  #{var}: ::#{type[:owner]}#{'?' if type[:optional]}\n" }
      text << "end\n"
    end
    [text, { fixtures:, loose_fixtures: loose.keys, bindings:, returns:, assumptions: ["Standard Rails finders and fixture naming",
      "Inline ERB values preserve YAML structure", "Test body follows successful setup with no intervening writes"] }]
  end
end
