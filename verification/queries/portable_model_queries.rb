# frozen_string_literal: true

require_relative "../dependencies/locked_files"
require_relative "../readers/schema"
require_relative "../application/portable_models"
require_relative "../models/portable_enum"
require_relative "../models/portable_nested_attributes"
require_relative "../models/portable_model_writers"
require_relative "portable_model_sheet"
require_relative "../web/portable_application"

module PortableModelQueries
  RUN_TIME_VALUES = {
    "ActiveRecord::Querying::QUERYING_METHODS and CollectionProxy delegate methods" => "assumed: the model and collection still forward the query methods to their relations",
    "model.scope_registry and ignore_default_scope?" => "free: the current scope changes the rows selected, not the model of the relation",
    "Relation#extending_values" => "assumed: extensions leave the query methods and their results intact",
    "Relation and model method tables" => "assumed: a named scope does not conflict with an existing method",
    "model.inheritance_column, descendants, sti_name and type_for_attribute" => "assumed: the discriminator casts to the name of the model or one of its descendants",
    "model.arel_table and predicate_builder" => "assumed: the type condition compares the inheritance column with those names",
    "model reflections and association builder options" => "assumed: the registered associations match the declarations read from the model",
    "model.nested_attributes_options" => "assumed: the writer uses the options registered for that association",
    "ActiveRecord::NestedAttributes::ClassMethods::REJECT_ALL_BLANK_PROC" => "free: rejection changes which records are built, not the writer input",
    "ActiveRecord::NestedAttributes::UNASSIGNABLE_KEYS" => "assumed: id and _destroy are reserved for record selection and destruction",
    "association target, loaded state, primary key and scope" => "free: these decide which existing record is found or whether the writer raises",
    "@new_record_before_save, reflection autosave and validation options, record state" => "free: these decide which records are saved or destroyed, not the accepted keys",
    "time precision and default timezone" => "free: rounding and zone conversion preserve the time input type"
  }.freeze

  OBSERVED_BY = %w[model_query_conformance].freeze
  MARKERS = { "activerecord" => {
    "lib/active_record/associations.rb" => [
      "def has_many(name, scope = nil, **options, &extension)", "def belongs_to(name, scope = nil, **options)",
      "Reflection.add_reflection(self, name, reflection)"
    ],
    "lib/active_record/relation/calculations.rb" => ["value.to_i"],
    "lib/active_record/scoping/named.rb" => [["extension = Module.new(&block) if block", "extension = Module.new(&block).freeze if block"],
      ["scope = all._exec_scope(*args, &body)", "scope = all._exec_scope(*args, **kwargs, &scope_body)"], "scope = scope.extending(extension) if extension"],
    "lib/active_record/relation/spawn_methods.rb" => ["already_in_scope?(model.scope_registry) ? model.all : clone"],
    "lib/active_record/associations/builder/belongs_to.rb" => ["valid = super + [:polymorphic, :counter_cache, :optional, :default]"],
    "lib/active_record/associations/builder/singular_association.rb" => ["super + [:required, :touch]"],
    "lib/active_record/associations/builder/has_many.rb" => [["valid = super + [:counter_cache, :join_table, :index_errors, :as, :through]", "valid = super + [:counter_cache, :join_table, :index_errors, :fallback_order, :as, :through]"]],
    "lib/active_record/querying.rb" => ["delegate(*QUERYING_METHODS, to: :all)"],
    "lib/active_record/associations/collection_proxy.rb" => ["delegate(*delegate_methods, to: :scope)"],
    "lib/active_record/relation/query_methods.rb" => [["spawn.order!(*args)", "spawn._order!(preprocess_order_args(args))"],
      "extend(*extending_values) if extending_values.any?"],
    "lib/active_record/relation.rb" => ["_scoping(nil, registry) { instance_exec(...) || self }"],
  }, "activemodel" => {
    "lib/active_model/type/helpers/time_value.rb" => ["if value.acts_like?(:time)"]
  }, "activesupport" => {
    "lib/active_support/time_with_zone.rb" => ["def acts_like_time?"]
  } }.freeze
  STI_MARKERS = { "activerecord" => {
    "lib/active_record/core.rb" => ["if finder_needs_type_condition? && !ignore_default_scope?", ["relation.where!(type_condition)", "relation._where!(type_condition)"]],
    "lib/active_record/inheritance.rb" => ["sti_names  = ([self] + descendants).map(&:sti_name)",
      "predicate_builder.build(sti_column, sti_names)", "if using_single_table_inheritance?(record)",
      ["unless subclass == self || descendants.include?(subclass)", "unless subclass <= self"]],
    "lib/active_record/persistence.rb" => ["klass = discriminate_class_for_record(attributes)"]
  } }.freeze
  NESTED_ATTRIBUTE_MARKERS = { "activerecord" => {
    "lib/active_record/nested_attributes.rb" => [
      "def accepts_nested_attributes_for(*attr_names)", "reflection.autosave = true",
      "def assign_nested_attributes_for_collection_association(association_name, attributes_collection)",
      "association.reader.build(attributes.except(*UNASSIGNABLE_KEYS))",
      "assign_to_or_mark_for_destruction(existing_record, attributes, options[:allow_destroy])",
      'raise_nested_attributes_record_not_found!(association_name, attributes["id"])'
    ],
    "lib/active_record/autosave_association.rb" => ["def save_collection_association(reflection)"]
  } }.freeze
  TIME_FIELDS = %i[datetime timestamp].freeze
  TIME_INPUT = "::Time | ::ActiveSupport::TimeWithZone | ::String | nil"

  def self.plan(lock, cache)
    sources = LockedFiles.evidence(lock, cache, files: MARKERS)
    return { unresolved: "missing matching Active Record query sources" } unless sources
    optional_markers = [STI_MARKERS, NESTED_ATTRIBUTE_MARKERS]
    optional_markers.each do |markers|
      sources.merge!(LockedFiles.evidence(lock, cache, files: markers) || {})
    end
    { lock: Digest::SHA256.hexdigest(lock), sources: }
  end

  # A range's endpoints are bound as the column, including a nil end.
  # A set is read by the array handler. A belongs_to value is the record,
  # or nil, or a list of them, not a range of records.
  def self.attributes(model)
    columns = model.fetch(:columns).filter_map do |column|
      type = column.fetch(:input_type, column[:type])
      if TIME_FIELDS.include?(column[:kind]) && (column[:reason] == "unsupported storage" || column[:codec] == :datetime)
        type = TIME_INPUT
      end
      [column.fetch(:name), type] if type
    end
    associations = model.fetch(:associations).filter_map do |edge|
      [edge.fetch(:name), edge.fetch(:type)] if edge[:type] && edge[:kind] == :belongs_to && !edge[:polymorphic]
    end
    (columns + associations).to_h
  end

  def self.order_columns(lambda)
    return unless lambda.is_a?(Prism::LambdaNode) && !lambda.parameters
    body = lambda.body
    return unless body.is_a?(Prism::StatementsNode) && body.body.one?
    order = body.body.first
    return unless order.is_a?(Prism::CallNode) && order.name == :order && !order.receiver && !order.block
    args = order.arguments&.arguments
    args.map(&:unescaped) if args&.any? && args.all? { _1.is_a?(Prism::SymbolNode) }
  end

  def self.association_contract(edge, call, fields)
    args = call.arguments.arguments.drop(1)
    scope = args.shift if args.first.is_a?(Prism::LambdaNode)
    order = scope && (edge[:kind] == :has_one ? edge[:order] : order_columns(scope))
    keys = order.is_a?(Hash) ? order.keys : order
    return if scope && (!keys || !(keys - fields).empty?)
    return if args.size > 1
    recognized = Schema.association_options(args.first, extension: edge[:extension], class_name: edge[:class_name],
      polymorphic: edge[:polymorphic], belongs_to: edge[:kind] == :belongs_to) or return
    options = recognized.map { |key, type| "#{key}: #{type}" }.join(", ") unless recognized.empty?
    edge.slice(:kind, :name, :target, :line, :block_extension).merge(order:, options:)
  end

  def self.association_declaration(call)
    return unless call.name == :has_many && !call.receiver && !call.block
    args = call.arguments&.arguments
    return unless args&.size == 2 && args.first.is_a?(Prism::SymbolNode) && args.last.is_a?(Prism::KeywordHashNode)
    name = Schema.literal(args.first)
    return unless name && args.last.elements.one?
    option = args.last.elements.first
    return unless option.is_a?(Prism::AssocNode) && %w[through: as:].include?(option.key.slice) && option.value.is_a?(Prism::SymbolNode)
    value = Schema.literal(option.value)
    return unless value
    { kind: :has_many, name:, line: call.location.start_line, options: "#{option.key.slice} :#{value}", declaration_only: true }
  end

  # Adds the conditions arm to the single-key finders of one class body.
  def self.extend_finders(text, header, target)
    start = text.index("#{header}\n") or return
    stop = text.index(/^end$/, start) or return
    body = text[start...stop]
    %w[find_by find_by!].each do |finder|
      body = body.sub(/^(  def self\.#{Regexp.escape(finder)}: .*\n(?:    \| .*\n)*)/) do
        "#{$1}    | (#{target}::query_attributes) -> #{target}#{'?' if finder == 'find_by'}\n"
      end
    end
    text[start...stop] = body
  end

  def self.add_methods(text, name, methods)
    boundary = "#{name}\n"
    text.sub!(boundary, boundary + methods) or raise "Missing generated declaration #{name}"
  end

  def self.observation(path, lock, cache)
    return { "unresolved" => "missing query conformance" } unless File.file?(path)
    result = JSON.parse(File.read(path))
    return result if result["unresolved"]
    expected = JSON.parse(JSON.generate(plan(lock, cache)))
    flags = %w[lock sources]
    raise "Different Active Record sources" unless result.slice(*flags) == expected
    result
  end

  # What the stage reads once for the whole application: the conformance's
  # observation and what it stands for, the models and their class bodies,
  # and what the models say of one another.
  Survey = Struct.new(:observation, :keyed, :files, :models, :groups, :attributes, :contracts, :enums,
    :safe_collections, :queried,
    :quiet_base, keyword_init: true)

  def self.survey(text, files, report, observation, _conformance_path)
    models = report.fetch(:models).to_h { [_1[:owner], _1] }
    groups = Schema.model_nodes(files.select { |path, _| path.start_with?("app/models/") }, true)
    edges = models.values.flat_map do |model|
      model.fetch(:associations).select { Schema.direct_collection?(_1) }
    end
    attributes = models.transform_values { attributes(_1) }
    contracts = {}
    enums = {}
    models.each do |name, model|
      klass = groups.fetch(name).first.last
      calls = (klass.body&.body || []).grep(Prism::CallNode)
      enums[name] = PortableEnum.contracts(klass, model)
      contracts[name] = model.fetch(:associations).filter_map do |edge|
        next unless edge[:type] && !edge[:through] && !edge[:polymorphic_as]
        call = calls.find { _1.location.start_line == edge.fetch(:line) && _1.name == edge[:kind] }
        fields = edge[:polymorphic] ? [] : attributes.fetch(edge.fetch(:target)).keys
        association_contract(edge, call, fields) if call
      end
      declarations = calls.filter_map { association_declaration(_1) }
      contracts[name].concat(declarations)
    end
    safe_collections = edges.group_by { _1.fetch(:target) }.select do |target, all|
      all.size == contracts.values.flatten.count { _1[:kind] == :has_many && _1[:target] == target }
    end
    # The models that get a query interface.
    queried = models.keys.select { attributes.fetch(_1).any? || enums.fetch(_1).any? }
    Survey.new(observation:, keyed: observation.fetch("keyed_queries", {}), files:, models:, groups:, attributes:, contracts:, enums:,
      safe_collections:, queried:,
      quiet_base: PortableModelWriters.quiet_base?(files))
  end

  # The families that are methods of this file, in the order they run.
  # The ones of KEYS fill a sheet's three tables; the ones of MEMBERS read
  # the whole tables and add members to the model's declarations.
  KEYS = %i[own_keys].freeze
  MEMBERS = %i[nested_members aggregates].freeze

  # The stage in two steps. It first collects a sheet a model
  # (portable_model_sheet.rb): the families fill the sheet's three tables
  # of keys and then add their members to the model's declarations. Then
  # it writes each sheet. No family writes into the signatures, and the
  # order of the members is the sheet's.
  #
  # A family is a method of this file or a contract of a folder
  # (contracts/README.md, "A contract of the model queries"). The folder
  # contracts run at two places. `model_keys` comes after the columns and
  # enums are on the sheets, for a contract that adds keys, and before the
  # families of KEYS, which read the keys so far. `model_members` comes
  # after the families of MEMBERS, when the tables are whole. So a family
  # moves into a folder once every family here that reads what it found
  # has moved.
  def self.render(text, files, report, conformance_path, lock, cache, contracts)
    observation = observation(conformance_path, lock, cache)
    # The places are run with no model, so their contracts write nothing
    # and say so in their reports.
    without = lambda do |result|
      contracts.stage("model_keys", text, nil, models: []) { nil }
      contracts.stage("model_members", text, nil, models: []) { nil }
      contracts.sheets_written(text)
      [text, result]
    end
    return without.({ unresolved: observation["unresolved"] }) if observation["unresolved"]
    return without.({ observation:, models: [] }) if report.fetch(:models).empty?
    survey = survey(text, files, report, observation, conformance_path)
    sheets = survey.models.keys.filter_map { sheet(survey, _1) }
    added, = contracts.stage("model_keys", text, nil, models: sheets) { nil }
    KEYS.each { |family| sheets.each { send(family, _1, survey) } }
    MEMBERS.each { |family| sheets.each { send(family, _1, survey) } }
    added, = contracts.stage("model_members", added, nil, models: sheets) { nil }
    rbs = written(text, added, sheets)
    contracts.sheets_written(rbs)
    # Each contract of the two places again, left out, for the measure of
    # what it does (contracts/impact.rb): what it put on the sheets
    # changes what the families after it put there too.
    if Contracts::Pipeline.impact?
      (contracts.at("model_keys") + contracts.at("model_members")).each do |name|
        fresh = survey.models.keys.filter_map { sheet(survey, _1) }
        keyed = contracts.replay("model_keys", text, fresh, name)
        KEYS.each { |family| fresh.each { send(family, _1, survey) } }
        MEMBERS.each { |family| fresh.each { send(family, _1, survey) } }
        contracts.without(name, written(text, contracts.replay("model_members", keyed, fresh, name), fresh), rbs.dup)
      end
    end
    [rbs, { observation:, models: sheets.map { row(survey, _1) },
      assumptions: ["ordinary schema decoding, association scopes and model construction",
        "no custom method dispatch or later overrides", "returned records do not establish successful persistence or destruction"] }]
  end

  # The signatures with each sheet written after what the contracts added.
  def self.written(text, added, sheets)
    rbs = added.dup
    sheets.each { write(rbs, _1) }
    # What a contract put on the sheets to stand once after them, such as
    # a declaration its members name: page.add would put it before them.
    sheets.flat_map { _1.facts.fetch(:after_sheets) }.uniq.each { rbs << _1 }
    # The DateTime a datetime column takes; the date library, where it is
    # loaded, declares the same superclass.
    if sheets.any? && rbs.include?("::DateTime | ::String | nil") && !text.match?(/^class ::DateTime\b/)
      rbs << "class ::Date\nend\nclass ::DateTime < ::Date\nend\n"
    end
    rbs
  end

  # The same members on the class as the relation has: the class answers
  # a query method as its relation of every row does.
  def self.on_class(members) = members.gsub(/^  def /, "  def self.")

  # One model's sheet with the first keys of its three tables: each
  # column and belongs_to that has a type and each enum, with the wider
  # types that the conformance saw a key take. Nil for a model with no
  # such key: it gets no query interface.
  def self.sheet(survey, name)
    sheet = PortableModelSheet.new(name, survey.models.fetch(name), survey.groups.fetch(name).first.last)
    model = sheet.model
    keyed = survey.keyed
    enumerations = survey.enums.fetch(name)
    fields = survey.attributes.fetch(name).merge(enumerations.to_h { [_1.fetch(:name), _1.fetch(:write)] })
    return if fields.empty?
    query_types = fields.merge(enumerations.to_h { [_1.fetch(:name), _1.fetch(:query)] })
    # A query serializes a Symbol as its name for a string column.
    if keyed["symbol"]
      model.fetch(:columns).each do |column|
        name_type = query_types[column.fetch(:name)]
        query_types[column.fetch(:name)] = "::String? | ::Symbol" if %i[string text].include?(column[:kind]) && name_type == "::String?"
      end
    end
    # A datetime column also takes a DateTime, as the conformance checks.
    if keyed["datetime_write"]
      fields.transform_values! { _1 == TIME_INPUT ? "::Time | ::ActiveSupport::TimeWithZone | ::DateTime | ::String | nil" : _1 }
    end
    # Writing one casts a Symbol to its name too.
    if keyed["symbol_write"]
      model.fetch(:columns).each do |column|
        field = column.fetch(:name)
        fields[field] = "::String? | ::Symbol" if %i[string text].include?(column[:kind]) && fields[field] == "::String?"
      end
    end
    pluck_types = model.fetch(:columns).filter_map { |col| [col[:name], col[:type]] if col[:type] }.to_h
    pluck_types.merge!(enumerations.to_h { [_1.fetch(:name), _1.fetch(:read)] })
    sheet.write.replace(fields)
    sheet.where.replace(query_types)
    sheet.pluck.replace(pluck_types)
    # A model has no alias, validation, column writer, or order column until the contracts of those find one.
    sheet.found(enums: enumerations, aliases: [], validations: [],
      class_construct: false, construct_parameters: false, writers: [], writers_booted: false, order_columns: [], after_sheets: [], left_arms: [],
      association_contracts: survey.contracts.fetch(name),
      collection: survey.safe_collections.key?(name))
    sheet
  end

  # The keys of the model's own: each nested attribute, and each writer
  # that its class body defines. They come after the keys of the folder
  # contracts, so a nested attribute leaves a key that an alias took.
  def self.own_keys(sheet, survey)
    name, model, klass, fields = sheet.name, sheet.model, sheet.klass, sheet.write
    nested_attributes = PortableNestedAttributes.scan(model, klass, survey.models, survey.contracts.fetch(name), survey.observation)
    nested_attributes.reject! { fields.key?(_1.fetch(:field)) }
    nested_attributes.each { fields[_1.fetch(:field)] = _1.fetch(:input) }
    writers, complete = PortableModelWriters.scan(klass, model, fields, survey.quiet_base)
    fields.merge!(writers)
    sheet.found(nested_attributes:, writers_complete: complete)
  end

  def self.nested_members(sheet, _survey)
    sheet.member(:nested_attributes, PortableNestedAttributes.members(sheet.facts.fetch(:nested_attributes)), on: %i[model])
  end

  # The aggregates of a money column (contracts/gems/activerecord/money),
  # which give the column's value back: an ungrouped sum decodes the SQL
  # result, but a none relation runs no query and gives 0.
  MONEY_AGGREGATES = { "sum" => "(::Money | 0)", "minimum" => "::Money?", "maximum" => "::Money?" }.freeze

  def self.aggregates(sheet, _survey)
    money_fields = sheet.model.fetch(:columns).filter_map { _1.fetch(:name) if _1[:codec] == :money }
    signatures = MONEY_AGGREGATES.filter_map do |operation, type|
      next if money_fields.empty?
      keys = money_fields.map { ":#{_1}" }.join(" | ")
      [operation, "  def #{operation}: ((#{keys})) -> #{type}\n"]
    end
    class_aggregates = signatures.reject { |name, _| sheet.overridden.include?(name.to_sym) }
    sheet.member(:aggregates, on_class(class_aggregates.map(&:last).join), on: %i[model])
    sheet.member(:aggregates, signatures.map(&:last).join, on: %i[collection relation])
    sheet.facts.merge!(money_fields:, class_aggregates: class_aggregates.map(&:first))
  end

  # Writes one sheet: the members into the class and the collection that
  # the schema stage declared, and the interfaces that are this stage's.
  def self.write(rbs, sheet)
    target = sheet.target
    add_methods(rbs, PortableModels.header(rbs, target), sheet.members(:model))
    # find_by(conditions) is where(conditions).take (finder_methods.rb), so
    # several keys, or an association's, take the conditions where takes.
    extend_finders(rbs, PortableModels.header(rbs, target), target)
    add_methods(rbs, "interface #{target}::_Rows", sheet.members(:collection)) if sheet.facts.fetch(:collection)
    rbs << "interface #{target}::_WhereChain\n#{sheet.members(:chain)}end\n"
    rbs << "interface #{target}::_Query\n#{sheet.members(:relation)}end\n"
    rbs << "interface #{target}::_Left\n#{sheet.members(:left)}end\n" if sheet.facts.fetch(:left_arms).any?
  end

  # The model's row of the report: what each family found. A family that
  # did not say its fact stops the run here.
  def self.row(survey, sheet)
    found = ->(*names) { names.to_h { [_1, sheet.facts.fetch(_1)] } }
    { name: sheet.name, fields: sheet.write, query_types: sheet.where,
      pluck_types: sheet.pluck, stored_types: sheet.stored.slice(*sheet.pluck.keys), **found.(:enums), macros: survey.contracts.fetch(sheet.name),
      **found.(:collection, :class_where, :class_create, :class_construct, :construct_parameters,
        :writers, :writers_booted, :order_columns, :money_fields, :class_aggregates,
        :aliases, :nested_attributes, :validations),
      sti_column: sheet.model.fetch(:columns).any? { _1.values_at(:name, :kind, :type) == ["type", :string, "::String?"] } }
  end
end

if $PROGRAM_NAME == __FILE__
  lock, cache = ARGV
  puts JSON.pretty_generate(PortableModelQueries.plan(File.binread(lock), cache))
end
