# frozen_string_literal: true

# Compare caller reads and writes across an old and a new schema and model
# definition. Uses the schema reader and the keyword sets of the update contract to emit RBS for both
# versions, runs the configured checker on the same caller files, returns the
# newly broken calls with their locations, and emits a Lean certificate against
# verification/lean/Migration.lean.
require_relative "../contracts/contract"
require "digest"
require "json"
require "open3"
require "tmpdir"
require_relative "../readers/schema"
require_relative "../application/portable_models"
require_relative "../contracts/gems/activerecord/updates/update_keyword_sets"
require_relative "../application/portable"

module MigrationCompatibility
  SCALAR_TYPES = %i[integer bigint string text boolean].freeze

  # Scan conventional models and schema, including plain has_one and literal
  # class_name on belongs_to / has_one so association cardinality and target
  # changes produce typed signatures for comparison.
  def self.scan(model_files, schema)
    report = Schema.scan(model_files, schema)
    tables = Schema.tables(schema)
    groups = Schema.model_nodes(model_files)
    models = report.fetch(:models)
    models.each do |owner|
      _, klass = groups.fetch(owner.fetch(:owner)).first
      calls = (klass.body&.body || []).grep(Prism::CallNode)
      owner.fetch(:associations).each do |edge|
        next unless edge[:reason] == "unsupported options" && %i[belongs_to has_one].include?(edge[:kind])
        call = calls.find { _1.name == edge[:kind] && _1.location.start_line == edge[:line] }
        next unless call
        options = singular_options(call)
        next unless options
        verified = Schema.edge(owner, call, models, tables, singular: options)
        edge.replace(verified) if verified[:type]
      end
    end
    report.merge(tables:)
  end

  def self.singular_options(call)
    return if call.block
    args = call.arguments.arguments.drop(1)
    args.shift if args.first.is_a?(Prism::LambdaNode)
    return if args.size > 1
    return {} if args.empty?
    opts = args.first
    return unless opts.is_a?(Prism::KeywordHashNode)
    class_name = nil
    opts.elements.each do |entry|
      return unless entry.is_a?(Prism::AssocNode) && entry.key.is_a?(Prism::SymbolNode)
      case entry.key.unescaped
      when "optional"
        return unless entry.value.is_a?(Prism::TrueNode)
      when "class_name"
        return unless entry.value.is_a?(Prism::StringNode) && entry.value.unescaped.match?(/\A[A-Z][a-zA-Z0-9]*\z/)
        class_name = entry.value.unescaped
      else
        return
      end
    end
    class_name ? { class_name: } : {}
  end

  def self.signatures(model_files, schema, callers, caller_rbs: "")
    report = scan(model_files, schema)
    base = PortableModels.render(report)
    base += "module ::ActiveSupport\nend\n" unless base.include?("module ::ActiveSupport")
    with_updates, = UpdateKeywordSets.render(callers, report, base)
    [report, with_updates + caller_rbs]
  end

  def self.errors(diagnostics)
    diagnostics.select { _1[:severity] == "error" }.uniq.sort_by { [_1[:path], _1[:line], _1[:column], _1[:id], _1[:message]] }
  end

  def self.schema_changes(old_report, new_report)
    changes = []
    old_models = old_report.fetch(:models).to_h { [_1[:owner], _1] }
    new_models = new_report.fetch(:models).to_h { [_1[:owner], _1] }
    new_tables = new_report.fetch(:tables)

    old_models.each do |owner, old_model|
      new_model = new_models[owner]
      unless new_model
        changes << { kind: :model_removed, model: owner }
        next
      end

      old_cols = old_model.fetch(:columns).to_h { [_1[:name], _1] }
      new_cols = new_model.fetch(:columns).to_h { [_1[:name], _1] }

      old_cols.each do |name, old_col|
        new_col = new_cols[name]
        unless new_col
          changes << { kind: :column_removed, model: owner, column: name }
          next
        end
        if old_col[:kind] != new_col[:kind]
          changes << { kind: :column_type_changed, model: owner, column: name, from: old_col[:kind], to: new_col[:kind] }
        end
        if !old_col[:required] && new_col[:required]
          changes << { kind: :null_tightened, model: owner, column: name }
        elsif old_col[:required] && !new_col[:required]
          changes << { kind: :null_relaxed, model: owner, column: name }
        end
      end

      (new_cols.keys - old_cols.keys).sort.each do |name|
        changes << { kind: :column_added, model: owner, column: name }
      end

      old_assocs = old_model.fetch(:associations).to_h { [_1[:name], _1] }
      new_assocs = new_model.fetch(:associations).to_h { [_1[:name], _1] }

      old_assocs.each do |name, old_assoc|
        next unless old_assoc[:type]
        new_assoc = new_assocs[name]
        unless new_assoc
          changes << { kind: :association_removed, model: owner, association: name }
          next
        end
        if new_assoc[:reason] == "no matching keys"
          fk = old_assoc[:foreign_key]
          key_table = old_assoc[:key_table]
          if fk && key_table && !new_tables.dig(key_table, fk)
            changes << { kind: :foreign_key_removed, model: owner, association: name, foreign_key: fk }
          else
            changes << { kind: :association_removed, model: owner, association: name }
          end
          next
        end
        if old_assoc[:kind] != new_assoc[:kind]
          changes << { kind: :association_kind_changed, model: owner, association: name, from: old_assoc[:kind], to: new_assoc[:kind] }
        end
        if old_assoc[:target] != new_assoc[:target]
          changes << { kind: :association_target_changed, model: owner, association: name, from: old_assoc[:target], to: new_assoc[:target] }
        end
      end
    end
    changes
  end

  def self.compare(old_models:, old_schema:, new_models:, new_schema:, callers:, caller_rbs: "")
    old_report, old_rbs = signatures(old_models, old_schema, callers, caller_rbs:)
    new_report, new_rbs = signatures(new_models, new_schema, callers, caller_rbs:)
    old_measure = Portable.measure(callers, old_rbs)
    new_measure = Portable.measure(callers, new_rbs)
    old_errors = errors(old_measure.fetch(:diagnostics))
    new_errors = errors(new_measure.fetch(:diagnostics))
    {
      old_report:,
      new_report:,
      old_rbs:,
      new_rbs:,
      changes: schema_changes(old_report, new_report),
      old_errors:,
      new_errors:,
      broken_calls: new_errors - old_errors,
      resolved_calls: old_errors - new_errors
    }
  end

  def self.lean_string(value)
    value.to_s.inspect
  end

  def self.lean_scalar(kind)
    raise "Unsupported scalar type #{kind.inspect}" unless SCALAR_TYPES.include?(kind.to_sym)
    ".#{kind}"
  end

  def self.lean_assoc_kind(kind)
    case kind.to_sym
    when :belongs_to then ".belongsTo"
    when :has_one then ".hasOne"
    when :has_many then ".hasMany"
    else raise "Unsupported association kind #{kind.inspect}"
    end
  end

  def self.lean_column(name, col)
    return unless SCALAR_TYPES.include?(col[:kind].to_sym)
    "{ name := #{lean_string(name)}, scalar := #{lean_scalar(col[:kind])}, required := #{col[:required] ? "true" : "false"} }"
  end

  def self.lean_association(edge, old_edges = {})
    name = edge[:name]
    kind = edge[:kind]
    target = edge[:target]
    fk = edge[:foreign_key]
    key_table = edge[:key_table]
    if edge[:reason] == "no matching keys" && (prev = old_edges[name])
      target = prev[:target]
      fk = prev[:foreign_key]
      key_table = prev[:key_table]
    end
    return unless name && kind && target && fk && key_table
    "{ name := #{lean_string(name)}, kind := #{lean_assoc_kind(kind)}, target := #{lean_string(target)}, foreignKey := #{lean_string(fk)}, keyTable := #{lean_string(key_table)} }"
  end

  def self.lean_schema(report, reference_report: nil)
    tables = report.fetch(:tables).sort.map do |table, cols|
      list = cols.sort.filter_map { |name, col| lean_column(name, col) }.join(", ")
      "(#{lean_string(table)}, [#{list}])"
    end.join(", ")

    ref_models = reference_report ? reference_report.fetch(:models).to_h { [_1[:owner], _1] } : {}
    models = report.fetch(:models).sort_by { _1[:owner] }.map do |model|
      cols = model.fetch(:columns).sort_by { _1[:name] }.filter_map { lean_column(_1[:name], _1) }.join(", ")
      old_edges = ref_models.dig(model[:owner], :associations)&.to_h { [_1[:name], _1] } || {}
      assocs = model.fetch(:associations).sort_by { _1[:name].to_s }.filter_map { lean_association(_1, old_edges) }.join(", ")
      "{ owner := #{lean_string(model[:owner])}, table := #{lean_string(model[:table])}, columns := [#{cols}], associations := [#{assocs}] }"
    end.join(", ")

    "{ tables := [#{tables}], models := [#{models}] }"
  end

  def self.lean_operation(op)
    case op.fetch(:kind)
    when :read_column
      ".readColumn #{lean_string(op.fetch(:model))} #{lean_string(op.fetch(:column))} #{op.fetch(:expects_non_nil) ? "true" : "false"}"
    when :write_column
      ".writeColumn #{lean_string(op.fetch(:model))} #{lean_string(op.fetch(:column))} #{lean_scalar(op.fetch(:value_type))} #{op.fetch(:passes_nil) ? "true" : "false"}"
    when :read_association
      ".readAssociation #{lean_string(op.fetch(:model))} #{lean_string(op.fetch(:association))} #{lean_assoc_kind(op.fetch(:expected_kind))} #{lean_string(op.fetch(:expected_target))}"
    else
      raise "Unknown operation #{op.inspect}"
    end
  end

  def self.lean_breakage(expected)
    return "none" if expected.nil?
    case expected.fetch(:kind)
    when :model_removed
      "some (.modelRemoved #{lean_string(expected.fetch(:model))})"
    when :column_removed
      "some (.columnRemoved #{lean_string(expected.fetch(:model))} #{lean_string(expected.fetch(:column))})"
    when :column_type_changed
      "some (.columnTypeChanged #{lean_string(expected.fetch(:model))} #{lean_string(expected.fetch(:column))} #{lean_scalar(expected.fetch(:from))} #{lean_scalar(expected.fetch(:to))})"
    when :column_became_nullable
      "some (.columnBecameNullable #{lean_string(expected.fetch(:model))} #{lean_string(expected.fetch(:column))})"
    when :column_became_required
      "some (.columnBecameRequired #{lean_string(expected.fetch(:model))} #{lean_string(expected.fetch(:column))})"
    when :association_removed
      "some (.associationRemoved #{lean_string(expected.fetch(:model))} #{lean_string(expected.fetch(:association))})"
    when :foreign_key_removed
      "some (.foreignKeyRemoved #{lean_string(expected.fetch(:model))} #{lean_string(expected.fetch(:association))} #{lean_string(expected.fetch(:foreign_key))})"
    when :association_kind_changed
      "some (.associationKindChanged #{lean_string(expected.fetch(:model))} #{lean_string(expected.fetch(:association))} #{lean_assoc_kind(expected.fetch(:from))} #{lean_assoc_kind(expected.fetch(:to))})"
    when :association_target_changed
      "some (.associationTargetChanged #{lean_string(expected.fetch(:model))} #{lean_string(expected.fetch(:association))} #{lean_string(expected.fetch(:from))} #{lean_string(expected.fetch(:to))})"
    else
      raise "Unknown breakage #{expected.inspect}"
    end
  end

  def self.certificate(old_report, new_report, checks)
    lines = [
      "import Migration",
      "open Sigfactory.Migration",
      "def oldSchema : Schema := #{lean_schema(old_report)}",
      "def newSchema : Schema := #{lean_schema(new_report, reference_report: old_report)}"
    ]
    checks.each_with_index do |check, index|
      lines << "example : checkCompatibility oldSchema newSchema (#{lean_operation(check.fetch(:op))}) = #{lean_breakage(check.fetch(:expected))} := #{Contracts::Lean::DECIDED} -- check #{index + 1}"
    end
    lines.join("\n") + "\n"
  end

  def self.verify_certificate(lean_source)
    root = File.expand_path("../..", __dir__)
    Dir.mktmpdir("sigfactory-migration-") do |dir|
      olean = File.join(dir, "Migration.olean")
      cert = File.join(dir, "MigrationChecks.lean")
      File.write(cert, lean_source)
      _, err, status = Open3.capture3("lean", "-o", olean, File.join(root, "verification/lean/Migration.lean"))
      raise "Migration.lean failed: #{err}" unless status.success?
      _, err, status = Open3.capture3({ "LEAN_PATH" => dir }, "lean", cert)
      raise "Migration certificate failed: #{err}" unless status.success?
    end
    true
  end
end
