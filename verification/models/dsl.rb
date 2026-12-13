# frozen_string_literal: true

# Specialize command overloads to observed direct declarations. A missing
# overload is an uncovered call, not proof that Rails rejects it.
require_relative "../dependencies/inventory"
require "json"

module DSL
  ROOT = File.expand_path("../../test/fixture/shop", __dir__)

  def self.match_source!(row, gem, hashes)
    raise "Source changed" unless hashes.fetch(row["path"]) == row["digest"]
    matches = gem.fetch("methods").select do |m|
      !m["singleton"] && m["visibility"] == "public" &&
        m.values_at("owner", "path", "name", "parameters") == row.values_at("owner", "path", "name", "parameters")
    end
    raise "Ambiguous or changed definition" unless matches.one?
  end

  def self.site!(row)
    path = File.join(ROOT, row.fetch("site"))
    raise unless Digest::SHA256.file(path).hexdigest == row["site_digest"]
    tree = Prism.parse_file(path)
    raise unless tree.success?
    calls = tree.value.statements.body.grep(Prism::ClassNode).flat_map do |node|
      next [] unless node.constant_path.slice == row["receiver"]
      node.body.body.grep(Prism::CallNode).select do |call|
        !call.receiver && call.name.to_s == row["name"] && call.location.start_line == row["at"]
      end
    end
    raise "Expected one direct command" unless calls.one?
    call = calls.first
    pos = (call.arguments&.arguments || []).dup
    keys = pos.last.is_a?(Prism::KeywordHashNode) ? pos.pop.elements : []
    raise "Call changed" unless pos.size == row["args"].size && !!call.block == row["block"]
    raise "Different keywords" unless keys.map { _1.key.unescaped } == row["keywords"].keys
    values = pos + keys.map(&:value)
    values.zip(row["args"] + row["keywords"].values).each do |node, arg|
      raise "Different literal" if arg["literal"] && node.slice != arg["literal"]
    end
  end

  def self.spell(arg)
    if (literal = arg["literal"])
      raise unless literal.match?(/\A(:[a-z_]\w*|true|false)\z/)
      literal
    else
      type = arg.fetch("type")
      raise unless type.match?(/\A[A-Z]\w*(::[A-Z]\w*)*\z/)
      if (factory = arg["factory"])
        key = factory.fetch("owner")
        raise unless key.match?(/\A[A-Z]\w*(::[A-Z]\w*)*\z/)
        "::#{type}[singleton(::#{key})]"
      else
        "::#{type}"
      end
    end
  end

  def self.specialize(row)
    return "missing effect" unless row["effect"] && row["returned"]
    return "extension block" if row["block"]
    return "unsupported argument or scope" if (row["args"] + row["keywords"].values).any? { _1["unsupported"] }

    slots = row["args"].map { spell(_1) }
    row["keywords"].each do |key, arg|
      raise unless key.match?(/\A[a-z_]\w*\z/)
      slots << "#{key}: #{spell(arg)}"
    end
    # Command expressions intentionally expose no result to callers.
    row["signature"] = "(#{slots.join(', ')}) -> void"
    nil
  end

  def self.render(rows)
    parents = {}
    storage = {}
    groups = Hash.new { |h, k| h[k] = {} }
    rows.each do |row|
      next unless row["signature"]
      owner = row.fetch("receiver")
      parents[owner] = row.fetch("parent")
      (groups[owner][row.fetch("name")] ||= []) << row.fetch("signature")
      row["args"].each do |arg|
        next unless arg["type"]
        parents[arg["type"]] = arg.fetch("parent")
        next unless (factory = arg["factory"])
        raise unless Digest::SHA256.file(File.join(ROOT, factory["source"])).hexdigest == factory["digest"]
        source = File.readlines(File.join(ROOT, factory["source"]))
        info = arg.fetch("storage")
        raise unless source.fetch(info["reader"] - 1).strip == "attr_reader :id_class"
        raise unless source.slice(info["init"] - 1, 4).map(&:strip) ==
                     ["def initialize(id_class)", "@id_class = id_class", "super()", "end"]
        raise unless source.fetch(factory.fetch("line") - 1).strip == "def self.type = @type ||= Type.new(self)"
        storage[arg["type"]] = info
        groups[factory["owner"]]["type"] = ["() -> #{spell(arg)}"]
      end
    end
    (groups.keys | parents.keys).sort.map do |name|
      parent = parents[name]
      generic = storage.key?(name) ? "[K < ::Class]" : ""
      header = "class ::#{name}#{generic}" + (parent ? " < ::#{parent}" : "")
      methods = groups[name].sort.map do |method, overloads|
        "  def self.#{method}: #{overloads.uniq.join("\n    | ")}"
      end
      if storage.key?(name)
        methods << "  private def initialize: (K) -> void"
        methods << "  attr_reader id_class: K"
      end
      [header, *methods, "end\n"].join("\n")
    end.join("\n")
  end

  def self.generate(output, cache)
    source = JSON.parse(File.read("#{output}/source.json"))
    raise unless source.fetch("lock") == Digest::SHA256.file("#{ROOT}/Gemfile.lock").hexdigest
    rows = JSON.parse(File.read("#{output}/dsl_trace.json"))
    rows.group_by { _1.fetch("gem") }.each do |id, group|
      gem = source["gems"].find { _1["id"] == id }
      archive = File.join(cache, "#{id}.gem")
      raise unless Digest::SHA256.file(archive).hexdigest == gem.fetch("sha256")
      hashes = {}
      paths = group.map { _1["path"] }
      Inventory.sources(archive) do |path, entry|
        hashes[path] = Digest::SHA256.hexdigest(entry.read) if paths.include?(path)
      end
      group.each do |row|
        match_source!(row, gem, hashes)
        site!(row)
        row["unresolved"] = specialize(row)
      end
    end
    rbs = render(rows)
    raise if rbs.include?("untyped")
    summary = { calls: rows.size, emitted: rows.count { _1["signature"] },
                unresolved: rows.filter_map { _1["unresolved"] }.tally }
    report = { summary:, rows:, sha256: Digest::SHA256.hexdigest(rbs),
               assumptions: ["Stable model definitions and type factories", "Only direct class-body commands",
                             "Typed id factories retain their original id class and cache"] }
    File.write("#{output}/app/dsl.rbs", rbs)
    File.write("#{output}/app/dsl.json", JSON.pretty_generate(report))
    puts summary.inspect
  end
end

DSL.generate(*ARGV) if $PROGRAM_NAME == __FILE__
