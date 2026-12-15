# frozen_string_literal: true

# Infer conditional readers from conventional model names and a literal
# schema dump. Neither the target's bundle nor its Ruby code is loaded.
require "prism"
require "digest"

module PortableSchema
  TYPES = { integer: "::Integer?", bigint: "::Integer?", string: "::String?", text: "::String?", boolean: "bool?" }.freeze
  IDENT = /\A[a-z_][a-z_0-9]*\z/
  ASSOC = %i[belongs_to has_many has_one].freeze

  # The class that opens at a line, at the top level or inside a module.
  def self.class_at(text, line)
    parse(text).flat_map { _1.is_a?(Prism::ModuleNode) ? [_1, *(_1.body&.body || []).grep(Prism::ClassNode)] : [_1] }
      .find { _1.is_a?(Prism::ClassNode) && _1.location.start_line == line }
  end

  def self.parse(text)
    result = Prism.parse(text)
    raise "Unparseable Ruby input" unless result.success?
    result.value.statements.body
  end

  def self.literal(node)
    node.unescaped if (node.is_a?(Prism::SymbolNode) || node.is_a?(Prism::StringNode)) && IDENT.match?(node.unescaped)
  end

  def self.tables(source)
    root = parse(source).first
    raise "Expected schema dump" unless root.is_a?(Prism::CallNode) && root.name == :define &&
      root.receiver&.slice&.match?(/\AActiveRecord::Schema(?:\[[\d.]+\])?\z/)
    tables = {}
    keys = []
    root.block.body.body.each do |call|
      keys << [call, literal(call.arguments.arguments.first), 1] if call.is_a?(Prism::CallNode) && call.name == :add_foreign_key && !call.receiver && call.arguments
      next unless call.is_a?(Prism::CallNode) && call.name == :create_table && !call.receiver
      name = literal(call.arguments.arguments.first) or next
      raise "Duplicate table" if tables.key?(name)
      block = call.block
      next unless block.is_a?(Prism::BlockNode) && block.parameters&.slice == "|t|"
      columns = {}
      args = call.arguments.arguments.drop(1)
      if args.empty? || args.map(&:slice) == ["force: :cascade"]
        columns["id"] = { line: call.location.start_line, kind: :bigint, implicit: true, required: true }
      end
      (block.body&.body || []).each do |column|
        next unless column.is_a?(Prism::CallNode) && column.receiver&.slice == "t"
        keys << [column, name, 0] if column.name == :foreign_key && column.arguments
        next if %i[index foreign_key check_constraint].include?(column.name)
        names = if column.name == :timestamps
                  %w[created_at updated_at]
                else
                  (column.arguments&.arguments || []).filter_map { literal(_1) }
                end
        names.each do |field|
          raise "Duplicate column" if columns.key?(field)
          kind = column.slice.match?(/\barray:\s*true/) ? :array : column.name
          opts = column.arguments&.arguments&.last
          required = opts.is_a?(Prism::KeywordHashNode) && opts.elements.any? do |kv|
            kv.is_a?(Prism::AssocNode) && kv.key.slice == "null:" && kv.value.is_a?(Prism::FalseNode)
          end
          columns[field] = { kind:, line: column.location.start_line, required: }
          columns[field][:datetime_literal] = true if kind == :datetime && datetime_literal?(column)
        end
      end
      tables[name] = columns
    end
    keys.each do |call, from, at|
      to, column = foreign_key(call, at)
      evidence = tables.dig(from, column) if from && to
      evidence&.merge!(references: to, references_line: call.location.start_line)
    end
    tables
  end

  # The table a foreign key points to and the column it is on, or nil.
  # A column that another table's key points to is the referenced row's
  # id only when the key names no other primary key; a key that is not
  # validated or is deferred can leave a dangling value in the column, so
  # those, and any option not read here, give no fact. With no `column:`,
  # the column is the singular of the table under the conventional
  # inflection the scan assumes for every table.
  def self.foreign_key(call, at)
    arguments = call.arguments.arguments
    to = literal(arguments[at])
    rest = arguments.drop(at + 1)
    return unless to && rest.size <= 1
    options = {}
    if (hash = rest.first)
      return unless hash.is_a?(Prism::KeywordHashNode)
      hash.elements.each do |entry|
        return unless entry.is_a?(Prism::AssocNode) && entry.key.is_a?(Prism::SymbolNode)
        options[entry.key.unescaped] = entry.value
      end
    end
    return unless (options.keys - %w[column name on_delete on_update primary_key]).empty?
    return if options["primary_key"] && literal(options["primary_key"]) != "id"
    column = options["column"] ? literal(options["column"]) : ("#{to.delete_suffix('s')}_id" if to.end_with?("s") && !to.end_with?("ss"))
    [to, column] if column
  end

  def self.datetime_literal?(column)
    field, options, extra = column.arguments&.arguments || []
    return false if extra || !field.is_a?(Prism::StringNode) || !literal(field)
    return true unless options
    options.is_a?(Prism::KeywordHashNode) && options.elements.all? do |option|
      next false unless option.is_a?(Prism::AssocNode)
      case option.key.slice
      when "null:" then option.value.is_a?(Prism::TrueNode) || option.value.is_a?(Prism::FalseNode)
      when "precision:" then option.value.is_a?(Prism::IntegerNode) || option.value.is_a?(Prism::NilNode)
      else false
      end
    end
  end

  # namespaced also keeps a class written as `Outer::Name`, for callers that
  # look up the models scan found. scan
  # keeps such a class only where a booted copy reported its table.
  def self.model_nodes(files, namespaced = false)
    groups = Hash.new { |h, k| h[k] = [] }
    files.each do |path, text|
      parse(text).grep(Prism::ClassNode).each do |node|
        name = node.constant_path.slice
        next unless name.match?(namespaced ? /\A[A-Z][a-zA-Z0-9]*(::[A-Z][a-zA-Z0-9]*)*\z/ : /\A[A-Z][a-zA-Z0-9]*\z/)
        groups[name] << [path, node]
      end
    end
    groups
  end

  # Restrict the exception to a single string argument and a pure
  # chain of ordinary String calls. A custom codec remains unresolved.
  def self.string_normalizer?(call)
    return false unless call.name == :normalizes && !call.receiver && !call.block
    fields = call.arguments&.arguments
    return false unless fields&.size == 2 && fields.first.is_a?(Prism::SymbolNode)
    opts = fields.last
    return false unless opts.is_a?(Prism::KeywordHashNode) && opts.elements.one?
    key = opts.elements.first
    return false unless key.is_a?(Prism::AssocNode) && key.key.slice == "with:"
    fn = key.value
    return false unless fn.is_a?(Prism::LambdaNode) && fn.body.is_a?(Prism::StatementsNode) && fn.body.body.one?
    # A lambda that reads `it` has no parameter list; it stays unresolved.
    return false unless fn.parameters.is_a?(Prism::BlockParametersNode)
    params = fn.parameters.parameters
    return false unless params && params.compact_child_nodes.one? && params.requireds.first.is_a?(Prism::RequiredParameterNode)
    value = fn.body.body.first
    while value.is_a?(Prism::CallNode)
      return false unless %i[strip downcase upcase lstrip rstrip].include?(value.name) && !value.arguments && !value.block
      value = value.receiver
    end
    value.is_a?(Prism::LocalVariableReadNode) && value.name == params.requireds.first.name
  end

  # booted gives the table name a booted copy of the app reported for the
  # model, where the conventional `s` does not spell it (leaves, or a
  # namespaced model's oauth_clients).
  def self.model(name, path, node, tables, base = "ApplicationRecord", booted = nil)
    return unless node.superclass&.slice&.delete_prefix("::") == base
    stem = name.gsub(/([a-z0-9])([A-Z])/, '\1_\2').downcase
    table = booted || "#{stem}s"
    return unless tables.key?(table)
    statements = node.body&.body || []
    calls = statements.grep(Prism::CallNode)
    return if calls.any? { %i[table_name= primary_key= abstract_class= ignored_columns=].include?(_1.name) }
    blocked = statements.grep(Prism::DefNode).reject(&:receiver).map { _1.name.to_s }
    normalizers = {}
    calls.each do |call|
      next unless %i[attribute enum serialize store normalizes encrypts attr_reader attr_accessor].include?(call.name)
      names = (call.arguments&.arguments || []).filter_map { literal(_1) }
      return if names.empty?
      if string_normalizer?(call) && %i[string text].include?(tables[table].dig(names.first, :kind))
        normalizers[names.first] = call.location.start_line
      else
        blocked.concat(names)
      end
    end
    cols = tables.fetch(table).map do |field, evidence|
      reason = if blocked.include?(field)
                 "explicit model definition"
               elsif !TYPES.key?(evidence[:kind])
                 "unsupported storage"
               end
      evidence.merge(name: field, normalization: normalizers[field], type: reason ? nil : TYPES.fetch(evidence[:kind]), reason:)
    end
    { owner: name, table:, stem:, path:, line: node.location.start_line, columns: cols, blocked:,
      calls: calls.select { ASSOC.include?(_1.name) && !_1.receiver } }
  end

  def self.association_options(node, extension: nil, class_name: nil, polymorphic: false, belongs_to: false)
    return {} unless node
    return unless node.is_a?(Prism::KeywordHashNode)
    options = {}
    node.elements.each do |entry|
      return unless entry.is_a?(Prism::AssocNode) && entry.key.is_a?(Prism::SymbolNode)
      key = entry.key.unescaped
      return if options.key?(key)
      options[key] = case key
                     when "dependent" then ":destroy" if entry.value.slice == ":destroy"
                     when "optional" then "true" if entry.value.is_a?(Prism::TrueNode)
                     # A counter or a touch writes the parent when the record changes;
                     # neither changes what the reader returns.
                     when "counter_cache", "touch"
                       if belongs_to && entry.value.is_a?(Prism::TrueNode) then "true"
                       elsif belongs_to && entry.value.is_a?(Prism::SymbolNode) && literal(entry.value) then ":#{literal(entry.value)}"
                       end
                     when "extend" then "singleton(::#{extension})" if extension && entry.value.slice == extension
                     when "polymorphic" then "true" if polymorphic && entry.value.is_a?(Prism::TrueNode)
                     when "class_name"
                       class_name.dump if class_name && entry.value.is_a?(Prism::StringNode) && entry.value.unescaped == class_name
                     end
      return unless options[key]
    end
    options
  end

  def self.edge(row, call, models, tables, extension: nil, block_extension: false, singular: nil)
    name = literal(call.arguments&.arguments&.first)
    result = { kind: call.name, name:, line: call.location.start_line }
    return result.merge(reason: "dynamic or overridden") unless name && !row[:blocked].include?(name)
    return result.merge(reason: "unsupported options") if call.name == :has_one && !singular
    args = call.arguments.arguments.drop(1)
    # A scope narrows what the reader finds; a belongs_to edge says so, for the
    # contracts that read what the reader gives.
    scoped = args.shift if args.first.is_a?(Prism::LambdaNode)
    return result.merge(reason: "unsupported options") if (call.block && !block_extension) || args.size > 1 ||
      !association_options(args.first, extension:, class_name: singular && singular[:class_name], belongs_to: call.name == :belongs_to)
    many = call.name == :has_many
    class_name = singular && singular[:class_name]
    matches = models.select do |model|
      class_name ? model[:owner] == class_name : (many ? model[:table] : model[:stem]) == name
    end
    return result.merge(reason: "no unique model") unless matches.one?
    target = matches.first
    from, to = call.name == :belongs_to ? [row, target] : [target, row]
    fk = "#{to[:stem]}_id"
    return result.merge(reason: "no matching keys") unless tables[from[:table]][fk] && tables[to[:table]]["id"]
    result.merge(target: target[:owner], foreign_key: fk, key_table: from[:table],
                 type: many ? "::#{target[:owner]}::_Rows" : "::#{target[:owner]}?", **(scoped && call.name == :belongs_to ? { scoped: true } : {}))
  end

  # The class the models inherit: ApplicationRecord where the app defines it
  # once on Active Record, or Active Record itself where the app has no
  # ApplicationRecord, as older apps do.
  def self.base_class(groups)
    base = groups.fetch("ApplicationRecord", [])
    return "ActiveRecord::Base" if base.empty?
    "ApplicationRecord" if base.one? && base.first.last.superclass&.slice&.delete_prefix("::") == "ActiveRecord::Base"
  end

  # The line that declares a generated model, whichever class it inherits.
  def self.header(text, name)
    text[/^class #{Regexp.escape(name)} < ::[A-Z][\w:]*$/] or raise "Missing generated declaration #{name}"
  end

  def self.scan(files, schema, booted = {})
    tables = tables(schema)
    # A namespaced model counts when the booted copy named its table and the
    # app writes each outer name as a module, which render then declares.
    modules = files.flat_map { |_, text| parse(text).grep(Prism::ModuleNode).map { _1.constant_path.slice } }
    groups = model_nodes(files, true).select do |name, _|
      outer = name.split("::")[0...-1]
      outer.empty? || (booted.key?(name) && (1..outer.size).all? { modules.include?(outer.first(_1).join("::")) })
    end
    base = base_class(groups)
    raise "No conventional base" unless base
    models = groups.filter_map { |name, defs| model(name, *defs.first, tables, base, booted[name]) if defs.one? }
    models.each do |row|
      calls = row.delete(:calls)
      row[:associations] = calls.map { edge(row, _1, models, tables) }
      duplicates = (row[:columns] + row[:associations]).group_by { _1[:name] }.values.select { _1.size > 1 }
      duplicates.flatten.each { _1.merge!(reason: "name collision", type: nil) }
    end
    rows = models.flat_map { _1[:columns] + _1[:associations] }
    { base:, models:, unmatched_tables: tables.keys - models.map { _1[:table] },
      summary: { models: models.size, columns: models.sum { _1[:columns].count { |c| c[:type] } },
                 associations: models.sum { _1[:associations].count { |c| c[:type] } },
                 unresolved: rows.filter_map { _1[:reason] }.tally },
      assumptions: ["Conventional inflection and primary keys", "Standard Rails decoders and collection dispatch",
                    "No later overrides, extensions changing dispatch or schema drift", "Complete model records"] }
  end

  def self.render(report)
    base = report.fetch(:base, "ApplicationRecord")
    text = +"module ::ActiveRecord\nend\nclass ::ActiveRecord::Base\nend\n"
    text << "class ::ApplicationRecord < ::ActiveRecord::Base\nend\n" if base == "ApplicationRecord"
    targets = []
    namespaces = report[:models].flat_map { |row| parts = row[:owner].split("::"); (1...parts.size).map { parts.first(_1).join("::") } }
    namespaces.uniq.each { text << "module ::#{_1}\nend\n" }
    report[:models].each do |row|
      text << "class ::#{row[:owner]} < ::#{base}\n"
      (row[:columns] + row[:associations]).each do |reader|
        next unless reader[:type]
        text << "  def #{reader[:name]}: () -> #{reader[:type]}\n"
        targets << reader[:target] if direct_collection?(reader)
      end
      text << "end\n"
    end
    targets.uniq.each do |target|
      text << "interface ::#{target}::_Rows\n#{collection_readers(target)}end\n"
    end
    text
  end

  def self.direct_collection?(edge)
    edge[:type] && edge[:kind].to_s == "has_many" && !edge[:through] && !edge[:polymorphic_as]
  end

  def self.collection_readers(target)
    <<~RBS.lines.map { "  #{_1}" }.join
      def find: () { (::#{target}) -> boolish } -> ::#{target}?
      def any?: () { (::#{target}) -> boolish } -> bool
              | () -> bool
      def map: [A] () { (::#{target}) -> A } -> ::Array[A]
      def count: () -> ::Integer
    RBS
  end
end
