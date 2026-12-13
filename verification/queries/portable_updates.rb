# frozen_string_literal: true

# Restrict update calls to nonempty keyword sets seen in the source
# and supported by one model. Never infer an input type from its value.
require_relative "../models/portable_schema"
require_relative "../dependencies/inventory"

module PortableUpdates
  def self.sources(lock, cache)
    patterns = {
      "activerecord" => {
        "lib/active_record/persistence.rb" => ["def update(attributes)", "def update!(attributes)", "assign_attributes(attributes)"],
        "lib/active_record/transactions.rb" => ["status = nil", "status = yield", "raise ActiveRecord::Rollback unless status"]
      },
      "activesupport" => {
        "lib/active_support/core_ext/time/calculations.rb" => ["::Time.zone ? ::Time.zone.now : ::Time.now"]
      }
    }
    packages = Inventory.packages(lock, cache)
    evidence = {}
    patterns.each do |name, expected|
      gem = packages.find { _1[:name] == name }
      raise unless gem && gem[:sha256]
      Inventory.sources(File.join(cache, "#{gem.fetch(:id)}.gem")) do |path, entry|
        requirements = expected.delete(path) or next
        source = entry.read
        lines = source.lines.map(&:strip)
        evidence[path] = { digest: Digest::SHA256.hexdigest(source), lines: requirements.map { lines.index(_1).succ } }
      end
      raise unless expected.empty?
    end
    evidence
  end

  def self.calls(files)
    rows = []
    files.each do |path, source|
      Prism.parse(source).value.breadth_first_search do |node|
        next false unless node.is_a?(Prism::CallNode) && %i[update update!].include?(node.name)
        args = node.arguments&.arguments
        next false unless args&.one? && args.first.is_a?(Prism::KeywordHashNode) && !node.block
        keys = args.first.elements.map do |kv|
          PortableSchema.literal(kv.key) if kv.is_a?(Prism::AssocNode) && kv.key.is_a?(Prism::SymbolNode)
        end
        next false if keys.empty? || keys.include?(nil) || keys.uniq != keys
        rows << { path:, line: node.location.start_line, name: node.name.to_s, keys: keys.sort }
        false
      end
    end
    rows
  end

  def self.arguments(model, keys, datetime = false)
    fields = model[:columns].to_h { [_1[:name], _1] }
    keys.map do |key|
      col = fields[key]
      return unless col && !model[:blocked].include?("#{key}=")
      type = col.fetch(:input_type, col[:type])&.delete_suffix("?")
      if col[:kind] == :datetime && (col[:reason] == "unsupported storage" || col[:codec] == :datetime)
        type = datetime ? "(::Time | ::ActiveSupport::TimeWithZone | ::DateTime)" : "(::Time | ::ActiveSupport::TimeWithZone)"
      end
      return unless type
      "#{key}: #{type}#{'?' unless col[:required]}"
    end
  end

  # A datetime column also takes a DateTime where the model query replay
  # wrote one and read the same instant back.
  def self.render(files, report, flow, datetime: false)
    rows = calls(files)
    evidence = []
    flow += <<~RBS
      class ::ActiveSupport::TimeWithZone
      end
      class ::Time
        def self.current: () -> (::Time | ::ActiveSupport::TimeWithZone)
      end
    RBS
    flow += "class ::Date\nend\nclass ::DateTime < ::Date\nend\n" if datetime
    report[:models].each do |model|
      owner = model[:owner]
      methods = []
      rows.group_by { _1[:name] }.each do |name, sites|
        next if model[:blocked].include?(name)
        status = name == "update!" ? "true?" : "bool?"
        arms = sites.map { _1[:keys] }.uniq.filter_map do |keys|
          args = arguments(model, keys, datetime) or next
          evidence << { owner:, name:, keys:, args:, status:, sites: sites.select { _1[:keys] == keys } }
          "(#{args.join(', ')}) -> #{status}"
        end
        methods << "  def #{name}: #{arms.join("\n    | ")}" if arms.any?
      end
      flow += "class ::#{owner}\n#{methods.join("\n")}\nend\n" unless methods.empty?
    end
    [flow, { calls: rows, signatures: evidence, assumptions: [
      "The syntax identifies keyword sets only, not the actual receiver",
      "Standard setters, validated primitive inputs and ordinary Rails save behavior",
      "No enclosing transaction or application overrides"
    ] }]
  end
end
