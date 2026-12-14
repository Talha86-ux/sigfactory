# frozen_string_literal: true

require_relative "../web/portable_parameters"
require_relative "../models/portable_enum"
require_relative "../models/portable_money"
require_relative "../models/portable_nested_attributes"
require_relative "../models/portable_model_writers"
require_relative "portable_temporal"
require_relative "../models/portable_validations"
require_relative "portable_record_factories"
require_relative "portable_string_builders"
require_relative "portable_ordered_finders"
require_relative "portable_model_sheet"
require_relative "../web/portable_application"

module PortableModelQueries
  OBSERVED_BY = %w[model_query_conformance].freeze
  # The query methods of a collection that the conformance tries
  # (model_query_conformance.rb, COLLECTION_QUERIES), and the joins among
  # them, which the class types.
  COLLECTION_QUERIES = %i[includes eager_load preload joins left_joins left_outer_joins group regroup reorder reselect].freeze
  JOIN_METHODS = %i[joins left_joins left_outer_joins].freeze
  MARKERS = { "activerecord" => {
    "lib/active_record/associations.rb" => [
      "def has_many(name, scope = nil, **options, &extension)", "def belongs_to(name, scope = nil, **options)",
      "Reflection.add_reflection(self, name, reflection)"
    ],
    "lib/active_record/enum.rb" => PortableEnum::MARKERS,
    "lib/active_record/relation/calculations.rb" => ["def pluck(*column_names)", "type_cast_pluck_values(result, columns)", "value.to_i"],
    "lib/active_record/scoping/named.rb" => [["extension = Module.new(&block) if block", "extension = Module.new(&block).freeze if block"],
      ["scope = all._exec_scope(*args, &body)", "scope = all._exec_scope(*args, **kwargs, &scope_body)"], "scope = scope.extending(extension) if extension"],
    "lib/active_record/relation/spawn_methods.rb" => ["already_in_scope?(model.scope_registry) ? model.all : clone"],
    "lib/active_record/associations/builder/belongs_to.rb" => ["valid = super + [:polymorphic, :counter_cache, :optional, :default]"],
    "lib/active_record/associations/builder/singular_association.rb" => ["super + [:required, :touch]"],
    "lib/active_record/associations/builder/has_many.rb" => [["valid = super + [:counter_cache, :join_table, :index_errors, :as, :through]", "valid = super + [:counter_cache, :join_table, :index_errors, :fallback_order, :as, :through]"]],
    "lib/active_record/associations/builder/collection_association.rb" => [
      "def self.define_extensions(model, name, &block)", "extension = Module.new(&block)",
      "model.const_set(extension_module_name, extension)"
    ],
    "lib/active_record/reflection.rb" => [["Array(options[:extend])", "@extensions = options[:extend] ? Array(options[:extend]) : FROZEN_EMPTY_ARRAY"]],
    "lib/active_record/associations/association_scope.rb" => [["scope.extending! reflection.extensions", "scope.extending!(extensions) unless extensions.empty?"]],
    "lib/active_record/querying.rb" => ["delegate(*QUERYING_METHODS, to: :all)"],
    "lib/active_record/associations/collection_proxy.rb" => ["def create!(attributes = {}, &block)", "@association.create!(attributes, &block)", "delegate(*delegate_methods, to: :scope)", "extend(*extensions) if extensions.any?"],
    "lib/active_record/associations/collection_association.rb" => [
      "record = build_record(attributes, &block)", "attributes.collect { |attr| _create_record(attr, raise, &block) }",
      # merge_target_lists has a line that is only `record` before this one.
      "ActiveRecord::Associations::CollectionAssociation#_create_record: record"
    ],
    "lib/active_record/associations/has_many_association.rb" => ["update_counter_if_success(super, 1)", "saved_successfully"],
    "lib/active_record/persistence.rb" => ["def create!(attributes = nil, &block)", "attributes.collect { |attr| create!(attr, &block) }", "object.save!", "object"],
    "lib/active_record/relation/query_methods.rb" => ["def where(*args)", "WhereChain.new(spawn)", ["spawn.where!(*args)", "spawn._where!(args.shift, args)"], ["spawn.order!(*args)", "spawn._order!(preprocess_order_args(args))"],
      "def not(opts, *rest)", "@scope.where_clause += where_clause.invert", "when String", "parts = [Arel.sql(opts)]", "spawn.limit!(value)", ["spawn.includes!(*args)", "spawn._includes!(args)"],
      "extend(*extending_values) if extending_values.any?",
      "def joins(*args)", "def left_outer_joins(*args)", "alias :left_joins :left_outer_joins",
      "def distinct(value = true)"],
    "lib/active_record/relation.rb" => ["def destroy_all", "records.each(&:destroy).tap { reset }", "_scoping(nil, registry) { instance_exec(...) || self }"],
    "lib/active_record/relation/finder_methods.rb" => ["def exists?(conditions = :none)", "return false if @none", "first || raise_record_not_found_exception!", 'c.select_rows(relation.arel, "#{model.name} Exists?").size == 1'],
    "lib/active_record/relation/predicate_builder.rb" => [
      "register_handler(Range, RangeHandler.new(self))",
      "register_handler(Set, ArrayHandler.new(self))",
      "# Post.where(author: author)"
    ],
    "lib/active_record/relation/predicate_builder/range_handler.rb" => [
      "def call(attribute, value)",
      ["begin_bind = predicate_builder.build_bind_attribute(attribute.name, value.begin)",
        "begin_bind = predicate_builder.build_bind_attribute(attribute, value.begin)"],
      "attribute.between(RangeWithBinds.new(begin_bind, end_bind, value.exclude_end?))"
    ],
    "lib/active_record/relation/predicate_builder/array_handler.rb" => [
      ["values = value.map { |x| x.is_a?(Base) ? x.id : x }",
        "values = value.map { |x| x.respond_to?(:id) ? x.id : x }"],
      "return attribute.in([]) if value.empty?"
    ]
  }, "activemodel" => {
    "lib/active_model/type/integer.rb" => PortableEnum::INTEGER_MARKERS,
    "lib/active_model/type/helpers/time_value.rb" => ["if value.acts_like?(:time)"]
  }, "activesupport" => {
    "lib/active_support/time_with_zone.rb" => ["def acts_like_time?"]
  } }.freeze
  # Model.new hands its hash to Active Model's assignment, the same writes
  # create! makes, and yields the record before the initialize callbacks.
  CONSTRUCTION_MARKERS = { "activerecord" => {
    "lib/active_record/inheritance.rb" => ["def new(attributes = nil, &block)", "subclass.new(attributes, &block)"],
    "lib/active_record/core.rb" => ["def initialize(attributes = nil)", "yield self if block_given?", "_run_initialize_callbacks"]
  }, "activemodel" => {
    "lib/active_model/api.rb" => ["def initialize(attributes = {})", "assign_attributes(attributes) if attributes"],
    "lib/active_model/attribute_assignment.rb" => ["def assign_attributes(new_attributes)", "unless new_attributes.respond_to?(:each_pair)",
      'setter = :"#{k}="', "public_send(setter, v)"],
    "lib/active_model/forbidden_attributes_protection.rb" => ["if attributes.respond_to?(:permitted?)",
      "raise ActiveModel::ForbiddenAttributesError if !attributes.permitted?"]
  } }.freeze
  CONSTRUCTION_OBSERVATIONS = %i[record block subclass unknown_rejected unpermitted_rejected permitted writer].freeze
  STI_MARKERS = { "activerecord" => {
    "lib/active_record/core.rb" => ["if finder_needs_type_condition? && !ignore_default_scope?", ["relation.where!(type_condition)", "relation._where!(type_condition)"]],
    "lib/active_record/inheritance.rb" => ["sti_names  = ([self] + descendants).map(&:sti_name)",
      "predicate_builder.build(sti_column, sti_names)", "if using_single_table_inheritance?(record)",
      ["unless subclass == self || descendants.include?(subclass)", "unless subclass <= self"]],
    "lib/active_record/persistence.rb" => ["klass = discriminate_class_for_record(attributes)"]
  } }.freeze
  ITERATION_MARKERS = { "activerecord" => {
    "lib/active_record/relation/delegation.rb" => ["delegate :to_xml, :encode_with, :length, :each, :join, :intersect?,",
      ":shuffle, :split, :slice, :index, :rindex, to: :records"],
    "lib/active_record/relation.rb" => ["def records # :nodoc:", "@records"],
    "lib/active_record/associations/collection_proxy.rb" => ["class CollectionProxy < Relation", "def records # :nodoc:", "load_target"]
  } }.freeze
  SINGULAR_ASSOCIATION_MARKERS = { "activerecord" => {
    "lib/active_record/associations.rb" => ["def has_one(name, scope = nil, **options)"],
    "lib/active_record/reflection.rb" => ["class HasOneReflection < AssociationReflection # :nodoc:",
      "Associations::HasOneAssociation"],
    "lib/active_record/associations/singular_association.rb" => ["def reader", "super.then(&:first)"],
    "lib/active_record/associations/has_one_association.rb" => ["class HasOneAssociation < SingularAssociation # :nodoc:"]
  } }.freeze
  THROUGH_ASSOCIATION_MARKERS = { "activerecord" => {
    "lib/active_record/reflection.rb" => ["active_record._reflect_on_association(options[:through])",
      "through_reflection.klass._reflect_on_association(source_reflection_name)",
      "names = [name.to_s.singularize, name].collect(&:to_sym).uniq"],
    "lib/active_record/associations/through_association.rb" => ["unless source_reflection.belongs_to?",
      "raise HasManyThroughCantAssociateThroughHasOneOrManyReflection.new(owner, reflection)"],
    "lib/active_record/associations/has_many_through_association.rb" => ["class HasManyThroughAssociation < HasManyAssociation # :nodoc:",
      "save_through_record(record)"]
  } }.freeze
  POLYMORPHIC_MARKERS = { "activerecord" => {
    "lib/active_record/associations/belongs_to_polymorphic_association.rb" => [
      "type = owner[reflection.foreign_type]", "type.presence && owner.class.polymorphic_class_for(type)",
      "target_type = record ? record.class.polymorphic_name : nil"
    ],
    "lib/active_record/associations/association_scope.rb" => ["polymorphic_type = transform_value(owner.class.polymorphic_name)"],
    "lib/active_record/inheritance.rb" => ["store_full_class_name ? base_class.name : base_class.name.demodulize",
      "def polymorphic_class_for(name)"]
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
    sources = PortableParameters.sources(lock, cache, files: MARKERS)
    return { unresolved: "missing matching Active Record query sources" } unless sources
    optional_markers = [STI_MARKERS, SINGULAR_ASSOCIATION_MARKERS,
      THROUGH_ASSOCIATION_MARKERS, POLYMORPHIC_MARKERS, NESTED_ATTRIBUTE_MARKERS]
    optional_markers.each do |markers|
      sources.merge!(PortableParameters.sources(lock, cache, files: markers) || {})
    end
    iteration_sources = PortableParameters.sources(lock, cache, files: ITERATION_MARKERS)
    ordered_sources = PortableParameters.sources(lock, cache, files: PortableOrderedFinders::MARKERS)
    temporal_sources = PortableParameters.sources(lock, cache, files: PortableTemporal::MARKERS)
    validation_sources = PortableParameters.sources(lock, cache, files: PortableValidations::MARKERS)
    construction_sources = PortableParameters.sources(lock, cache, files: CONSTRUCTION_MARKERS)
    [iteration_sources, ordered_sources, temporal_sources, validation_sources, construction_sources].compact.each do |extra|
      sources.merge!(extra) do |_path, original, added|
        original.merge(lines: (original.fetch(:lines) | added.fetch(:lines)).sort)
      end
    end
    { lock: Digest::SHA256.hexdigest(lock), sources:,
      relation_iteration: !!iteration_sources, ordered_finders: !!ordered_sources, datetime: !!temporal_sources,
      validation: !!validation_sources, construction: !!construction_sources }
  end

  # A range's endpoints are bound as the column, including a nil end.
  # A set is read by the array handler. A belongs_to value is the record,
  # or nil, or a list of them, not a range of records.
  # A left join can miss the other table, so that table's id in pluck is
  # nil even when the column itself is required. An inner join drops the
  # row instead. The association reader stays nilable either way.
  def self.left_pluck_arms(model, models)
    model.fetch(:associations).filter_map do |edge|
      next unless edge[:target] && edge[:name].to_s.match?(PortableSchema::IDENT)
      other = models[edge[:target]]
      table = other && other[:table].to_s
      next unless table.match?(PortableSchema::IDENT)
      column = other.fetch(:columns).find { _1[:name] == "id" && _1[:type] }
      next unless column
      type = column[:type].to_s.end_with?("?") ? column[:type] : "(#{column[:type]})?"
      ["#{edge[:name]}", "(\"#{table}.id\") -> ::Array[#{type}]"]
    end.uniq
  end

  # Two columns come back as a pair in the order asked for, including a
  # column asked for twice. A column stays nil when the row has no value
  # there. Three or more stay an untyped row: every ordered triple would
  # grow with the cube of the columns.
  def self.pluck_arms(types)
    return [] if types.empty?
    names = types.keys.map { ":#{_1}" }.join(" | ")
    single = types.map { |field, type| "(:#{field}) -> ::Array[#{type}]" }
    pair = types.flat_map do |left, left_type|
      types.map do |right, right_type|
        "(:#{left}, :#{right}) -> ::Array[[(#{left_type}), (#{right_type})]]"
      end
    end
    rest = "((#{names}), (#{names}), (#{names}), *(#{names})) -> ::Array[::Array[untyped]]"
    single + pair + [rest]
  end

  # others are the model's other associations, which the contract did not
  # resolve. An inner join on any association keeps the model's rows and
  # their types; a left join on one the contract did not resolve may leave
  # the other table's columns NULL, so it answers untyped. Several
  # associations, or a hash of nested ones, join the same way.
  def self.join_methods(names, target, left, others = [])
    return "" if names.empty?
    union = names.map { ":#{_1}" }.join(" | ")
    argument = names.one? ? union : "(#{union})"
    all = (names + others).uniq.map { ":#{_1}" }.join(" | ")
    rest = others.empty? ? "" : "              | ((#{others.uniq.map { ":#{_1}" }.join(' | ')})) -> %s\n"
    %w[joins left_joins left_outer_joins].map { |method|
      inner = method == "joins"
      returns = inner || !left ? "#{target}::_Query" : "#{target}::_Left"
      loose = inner ? "#{target}::_Query" : "untyped"
      "  def #{method}: (#{argument}) -> #{returns}\n" + format(rest, loose) +
        "              | (::Hash[(#{all}), untyped]) -> #{loose}\n" \
        "              | ((#{all}), (#{all} | ::Hash[(#{all}), untyped]), *(#{all} | ::Hash[(#{all}), untyped])) -> #{loose}\n" \
        "              | (::String, *untyped) -> #{target}::_Query\n"
    }.join
  end

  def self.simple_optional?(type) = type.match?(/\A::[A-Z]\w*(?:::[A-Z]\w*)*\?\z/)

  def self.where_column(type, values)
    listed = "#{type} | ::Array[#{type}]"
    if type == TIME_INPUT && values.is_a?(Hash) && values["time_range"]
      return "#{listed} | ::Range[(::Time | ::ActiveSupport::TimeWithZone | nil)]"
    end
    return listed unless values && simple_optional?(type)
    inner = type.delete_suffix("?")
    # A record stands for its id (PredicateBuilder#build calls id on any
    # value that answers it).
    record = inner == "::Integer" && values.is_a?(Hash) && values["record_id"] ? " | ::ActiveRecord::Base" : ""
    "#{listed} | ::Set[#{type}] | ::Range[(#{inner} | nil)]#{record}"
  end

  def self.where_association(type, values)
    listed = "#{type} | ::Array[#{type}]"
    return listed unless values && simple_optional?(type)
    "#{listed} | ::Set[#{type}]"
  end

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
    recognized = PortableSchema.association_options(args.first, extension: edge[:extension], class_name: edge[:class_name],
      polymorphic: edge[:polymorphic], belongs_to: edge[:kind] == :belongs_to) or return
    options = recognized.map { |key, type| "#{key}: #{type}" }.join(", ") unless recognized.empty?
    edge.slice(:kind, :name, :target, :line, :block_extension).merge(order:, options:)
  end

  # The model a declaration's scope lambda runs on: the class_name it
  # names, else the source of a through, else the declared name, matched to
  # one model by its table for a collection and by its stem otherwise. Nil
  # when the second argument is not a lambda with no parameters, or when no
  # one model matches.
  def self.scope_target(call, models)
    arguments = call.arguments&.arguments || []
    lambda = arguments[1]
    return unless lambda.is_a?(Prism::LambdaNode) && lambda.parameters.nil?
    options = arguments[2].is_a?(Prism::KeywordHashNode) ? arguments[2].elements : []
    option = ->(key) do
      element = options.find { _1.is_a?(Prism::AssocNode) && _1.key.is_a?(Prism::SymbolNode) && _1.key.unescaped == key }
      element&.value
    end
    return if options.any? { !_1.is_a?(Prism::AssocNode) }
    class_name = option.("class_name")
    if class_name
      return unless class_name.is_a?(Prism::StringNode)
      return models.key?(class_name.unescaped) ? class_name.unescaped : nil
    end
    return if option.("polymorphic")
    name = PortableSchema.literal(arguments.first)
    if option.("through")
      source = option.("source")
      return if source && !source.is_a?(Prism::SymbolNode)
      name = source ? source.unescaped : name
      matches = models.select { |_, model| model[:table] == name || model[:stem] == name }
    else
      collection = %i[has_many has_and_belongs_to_many].include?(call.name)
      matches = models.select { |_, model| (collection ? model[:table] : model[:stem]) == name }
    end
    matches.size == 1 ? matches.keys.first : nil
  end

  def self.association_declaration(call)
    return unless call.name == :has_many && !call.receiver && !call.block
    args = call.arguments&.arguments
    return unless args&.size == 2 && args.first.is_a?(Prism::SymbolNode) && args.last.is_a?(Prism::KeywordHashNode)
    name = PortableSchema.literal(args.first)
    return unless name && args.last.elements.one?
    option = args.last.elements.first
    return unless option.is_a?(Prism::AssocNode) && %w[through: as:].include?(option.key.slice) && option.value.is_a?(Prism::SymbolNode)
    value = PortableSchema.literal(option.value)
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

  def self.probe(signature, report)
    model = report.fetch(:models, []).find { _1[:class_where] && _1[:class_create] && _1.fetch(:fields)["id"] == "::Integer?" }
    return { accepted: 0, rejected: 0 } unless model
    owner = "::#{model.fetch(:name)}"
    ruby = <<~RUBY
      class SigfactoryModelQueryProbe
        def single = #{owner}.create!(id: 1)
        def batch = #{owner}.create!([{ id: 2 }, { id: 3 }])
        def boolean = #{owner}.where(id: 1).exists?
        def removed = #{owner}.where(id: 1).destroy_all
        def bad_field = #{owner}.where(unknown_sigfactory_field: 1)
        def bad_return = #{owner}.create!([{ id: 1 }])
        def fragment = #{owner}.where("id = ?", 1).where.not("id = 2")
        def span = #{owner}.where(id: 1..2)
        def bad_span = #{owner}.where(id: "a".."z")
      end
    RUBY
    rbs = <<~RBS
      class SigfactoryModelQueryProbe
        def single: () -> #{owner}
        def batch: () -> ::Array[#{owner}]
        def boolean: () -> bool
        def removed: () -> ::Array[#{owner}]
        def bad_field: () -> #{owner}::_Query
        def bad_return: () -> #{owner}
        def fragment: () -> #{owner}::_Query
        def span: () -> #{owner}::_Query
        def bad_span: () -> #{owner}::_Query
      end
    RBS
    diagnostics = Portable.measure({ "app/model_query_probe.rb" => ruby }, signature + rbs)[:diagnostics]
    # With the SQL fragment overload, an unknown key no longer matches any overload.
    # A string range is not a range of the integer column.
    expected = [[6, "Ruby::UnresolvedOverloading"], [7, "Ruby::MethodBodyTypeMismatch"],
      [10, "Ruby::UnresolvedOverloading"]]
    raise "Unexpected query diagnostics #{diagnostics}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected
    built = report.fetch(:models, []).find { _1[:class_construct] && _1.fetch(:fields)["id"] == "::Integer?" && _1[:writers].include?("id") }
    extra = probe_extra(signature, report)
    return { accepted: 6 + extra[:accepted], rejected: expected.size + extra[:rejected] } unless built
    owner = "::#{built.fetch(:name)}"
    ruby = <<~RUBY
      class SigfactoryModelConstructionProbe
        def built = #{owner}.new(id: 1) { |record| record }
        def empty = #{owner}.new
        def bad_field = #{owner}.new(unknown_sigfactory_field: 1)
        def bad_batch = #{owner}.new([{ id: 1 }])
        def bad_return = #{owner}.new(id: 1)
        def written = #{owner}.new.tap { _1.id = 1 }
        def bad_write = #{owner}.new.tap { _1.id = "one" }
      end
    RUBY
    rbs = <<~RBS
      class SigfactoryModelConstructionProbe
        def built: () -> #{owner}
        def empty: () -> #{owner}
        def bad_field: () -> #{owner}
        def bad_batch: () -> #{owner}
        def bad_return: () -> ::String
        def written: () -> #{owner}
        def bad_write: () -> #{owner}
      end
    RBS
    diagnostics = Portable.measure({ "app/model_construction_probe.rb" => ruby }, signature + rbs)[:diagnostics]
    built_expected = [[4, "Ruby::UnresolvedOverloading"], [5, "Ruby::UnresolvedOverloading"], [6, "Ruby::MethodBodyTypeMismatch"], [8, "Ruby::ArgumentTypeMismatch"]]
    raise "Unexpected construction diagnostics #{diagnostics}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == built_expected
    { accepted: 8 + extra[:accepted], rejected: expected.size + built_expected.size + extra[:rejected] }
  end

  def self.probe_extra(signature, report)
    [probe_joins(signature, report), probe_pluck(signature, report), probe_collection_queries(signature, report)].reduce({ accepted: 0, rejected: 0 }) do |sum, part|
      { accepted: sum[:accepted] + part[:accepted], rejected: sum[:rejected] + part[:rejected] }
    end
  end

  # A swapped pair is a different tuple. The probe asks for the columns in
  # one order and declares the other, which the two types do not share.
  def self.probe_pluck(signature, report)
    model = report.fetch(:models, []).find do |row|
      pluck_pair(row[:pluck_types] || {})
    end
    return { accepted: 0, rejected: 0 } unless model
    left, right = pluck_pair(model.fetch(:pluck_types))
    left_type = model.fetch(:pluck_types).fetch(left)
    right_type = model.fetch(:pluck_types).fetch(right)
    owner = "::#{model.fetch(:name)}"
    ruby = <<~RUBY
      class SigfactoryPluckProbe
        def one = #{owner}.pluck(:#{left})
        def pair = #{owner}.pluck(:#{left}, :#{right})
        def same = #{owner}.pluck(:#{left}, :#{left})
        def swapped = #{owner}.pluck(:#{left}, :#{right})
        def triple = #{owner}.pluck(:#{left}, :#{right}, :#{left})
      end
    RUBY
    rbs = <<~RBS
      class SigfactoryPluckProbe
        def one: () -> ::Array[#{left_type}]
        def pair: () -> ::Array[[(#{left_type}), (#{right_type})]]
        def same: () -> ::Array[[(#{left_type}), (#{left_type})]]
        def swapped: () -> ::Array[[(#{right_type}), (#{left_type})]]
        def triple: () -> ::Array[::Array[untyped]]
      end
    RBS
    diagnostics = Portable.measure({ "app/pluck_probe.rb" => ruby }, signature + rbs)[:diagnostics]
    expected = [[5, "Ruby::MethodBodyTypeMismatch"]]
    raise "Unexpected pluck diagnostics #{diagnostics.map { _1.values_at(:line, :id) }}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: 4, rejected: expected.size }
  end

  def self.pluck_pair(types)
    types.to_a.combination(2).find { |(_, left), (_, right)| left != right && left.match?(/\A::/) && right.match?(/\A::/) }
      &.map(&:first)
  end

  def self.probe_joins(signature, report)
    model = report.fetch(:models, []).find { _1[:class_where] && _1[:joins].is_a?(Array) && _1[:joins].any? }
    return { accepted: 0, rejected: 0 } unless model
    owner = "::#{model.fetch(:name)}"
    row = model[:joins].first
    column = row.fetch("pluck")[/\"([^\"]+)\"/, 1]
    ruby = <<~RUBY
      class SigfactoryJoinProbe
        def inner = #{owner}.joins(:#{row.fetch("name")})
        def outer = #{owner}.left_joins(:#{row.fetch("name")})
        def sql = #{owner}.joins("LEFT OUTER JOIN t ON t.id = t.id")
        def bad = #{owner}.joins(:missing_sigfactory_join)
        def outer_id = #{owner}.left_joins(:#{row.fetch("name")}).pluck("#{column}")
      end
    RUBY
    rbs = <<~RBS
      class SigfactoryJoinProbe
        def inner: () -> #{owner}::_Query
        def outer: () -> #{owner}::_Left
        def sql: () -> #{owner}::_Query
        def bad: () -> #{owner}::_Query
        def outer_id: () -> ::Array[::String]
      end
    RBS
    diagnostics = Portable.measure({ "app/join_probe.rb" => ruby }, signature + rbs)[:diagnostics]
    expected = [[5, "Ruby::UnresolvedOverloading"], [6, "Ruby::MethodBodyTypeMismatch"]]
    raise "Unexpected join diagnostics #{diagnostics.map { _1.values_at(:line, :id) }}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: 3, rejected: expected.size }
  end

  # On a collection, joins takes the class's association names and nothing
  # else, and a query method the class answers untyped takes anything.
  def self.probe_collection_queries(signature, report)
    model = report.fetch(:models, []).find do |row|
      row[:collection] && row[:collection_joins] && row[:joins].is_a?(Array) && row[:joins].any? && row[:collection_untyped].include?("group")
    end
    return { accepted: 0, rejected: 0 } unless model
    owner = "::#{model.fetch(:name)}"
    name = model[:joins].first.fetch("name")
    ruby = <<~RUBY
      class SigfactoryCollectionQueryProbe
        def joined(rows) = rows.joins(:#{name})
        def bare(rows) = rows.joins
        def unknown(rows) = rows.joins(:missing_sigfactory_join)
        def grouped(rows) = rows.group(:id)
        def bare_group(rows) = rows.group
        def any_group(rows) = rows.group(:missing_sigfactory_column)
      end
    RUBY
    rbs = <<~RBS
      class SigfactoryCollectionQueryProbe
        def joined: (#{owner}::_Rows) -> #{owner}::_Query
        def bare: (#{owner}::_Rows) -> #{owner}::_Query
        def unknown: (#{owner}::_Rows) -> #{owner}::_Query
        def grouped: (#{owner}::_Rows) -> untyped
        def bare_group: (#{owner}::_Rows) -> untyped
        def any_group: (#{owner}::_Rows) -> untyped
      end
    RBS
    diagnostics = Portable.measure({ "app/collection_query_probe.rb" => ruby }, signature + rbs)[:diagnostics]
    expected = [[3, "Ruby::UnresolvedOverloading"], [4, "Ruby::UnresolvedOverloading"]]
    raise "Unexpected collection query diagnostics #{diagnostics.map { _1.values_at(:line, :id) }}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: 4, rejected: expected.size }
  end

  def self.probe_enum(signature, report)
    candidates = report.fetch(:models, []).select { _1[:class_create] && _1[:class_where] }.flat_map do |model|
      model.fetch(:enums).map { [model, _1] }
    end
    selected = candidates.uniq { |_, enum| enum.fetch(:storage) }
    results = selected.map { |model, enum| probe_enum_storage(signature, model, enum) }
    { accepted: results.sum { _1.fetch(:accepted) }, rejected: results.sum { _1.fetch(:rejected) } }
  end

  def self.probe_enum_storage(signature, model, enum)
    owner = "::#{model.fetch(:name)}"
    field = enum.fetch(:name)
    label = enum.fetch(:mapping).keys.first.to_sym.inspect
    storage = enum.fetch(:mapping).values
    unknown = if enum.fetch(:storage) == :integer
                (0..storage.size).find { !storage.include?(_1) }.to_s
              else
                '"not a registered value"'
              end
    ruby = <<~RUBY
      class SigfactoryEnumProbe
        def from_label = #{owner}.create!(#{field}: #{label})
        def raw_filter = #{owner}.where(#{field}: #{unknown}).pluck(:#{field})
        def wrong_assignment = #{owner}.create!(#{field}: #{unknown})
      end
    RUBY
    rbs = <<~RBS
      class SigfactoryEnumProbe
        def from_label: () -> #{owner}
        def raw_filter: () -> ::Array[#{enum.fetch(:read)}]
        def wrong_assignment: () -> #{owner}
      end
    RBS
    diagnostics = Portable.measure({ "app/enum_probe.rb" => ruby }, signature + rbs)[:diagnostics]
    expected = [[4, "Ruby::UnresolvedOverloading"]]
    raise "Unexpected enum diagnostics #{diagnostics}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: 2, rejected: expected.size }
  end

  def self.observation(path, lock, cache)
    return { "unresolved" => "missing query conformance" } unless File.file?(path)
    result = JSON.parse(File.read(path))
    return result if result["unresolved"]
    expected = JSON.parse(JSON.generate(plan(lock, cache)))
    flags = %w[lock sources relation_iteration ordered_finders datetime validation construction]
    raise "Different Active Record sources" unless result.slice(*flags) == expected
    result
  end

  # What the stage reads once for the whole application: the conformance's
  # observation and what it stands for, the models and their class bodies,
  # and what the models say of one another.
  Survey = Struct.new(:observation, :keyed, :files, :models, :groups, :attributes, :contracts, :enums,
    :safe_collections, :queried, :booted_writers, :iteration, :ordered_finders,
    :construction, :parameters, :quiet_base, :validates, :regexps, keyword_init: true)

  def self.survey(text, files, report, observation, conformance_path)
    models = report.fetch(:models).to_h { [_1[:owner], _1] }
    groups = PortableSchema.model_nodes(files.select { |path, _| path.start_with?("app/models/") }, true)
    writer_path = File.join(File.dirname(conformance_path), "writer_observations.json")
    booted_writers = File.file?(writer_path) ? JSON.parse(File.read(writer_path)) : {}
    booted_writers = {} if booted_writers["unresolved"]
    edges = models.values.flat_map do |model|
      model.fetch(:associations).select { PortableSchema.direct_collection?(_1) }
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
    iteration = observation["relation_iteration"] && observation["relation_iteration_observation"] ==
      { "relation" => true, "collection" => true, "empty" => true, "extra_argument_rejected" => true }
    ordered_finders = observation["ordered_finders"] && observation["ordered_finder_observation"] ==
      PortableOrderedFinders::OBSERVATIONS.to_h { [_1, true] }
    construction = observation["construction"] &&
      observation["construction_observation"] == CONSTRUCTION_OBSERVATIONS.to_h { [_1.to_s, true] }
    validates = observation["validation"] && observation["validation_observation"] == PortableValidations::OBSERVATIONS.to_h { [_1, true] }
    regexps = validates ? RBS::Parser.parse_signature(text).last.grep(RBS::AST::Declarations::Constant)
      .select { _1.type.to_s == "::Regexp" }.map { _1.name.to_s } : []
    held(observation) if queried.any?
    Survey.new(observation:, keyed: observation.fetch("keyed_queries", {}), files:, models:, groups:, attributes:, contracts:, enums:,
      safe_collections:, queried:, booted_writers:, iteration:, ordered_finders:, construction:,
      parameters: !!report.dig(:contracts, :strong_parameters, :sources), quiet_base: PortableModelWriters.quiet_base?(files),
      validates:, regexps:)
  end

  # Stops the run where the conformance read the lines of where, joins, or
  # pluck and did not see all of what the signatures below say of them.
  def self.held(observation)
    where_values = observation["where_values"]
    if observation["sources"]&.key?("lib/active_record/relation/predicate_builder.rb")
      expected = %w[range outside endless set empty_set association association_set other_association nil_association cast_range record_id]
      raise "Unexpected where values #{where_values}" unless where_values&.slice(*expected) == expected.to_h { [_1, true] }
    end
    if observation["sources"]&.key?("lib/active_record/relation/query_methods.rb") && observation.key?("joins")
      expected = %w[inner left outer alias_method distinct orphan_pluck cached fresh string_join]
      raise "Unexpected joins #{observation["joins"]}" unless observation["joins"]&.slice(*expected) == expected.to_h { [_1, true] }
    end
    if observation["sources"]&.key?("lib/active_record/relation/calculations.rb")
      expected = %w[ordered flipped duplicate nil_kept]
      raise "Unexpected pluck rows #{observation["pluck_rows"]}" unless observation["pluck_rows"]&.slice(*expected) == expected.to_h { [_1, true] }
    end
  end

  # The families that are methods of this file, in the order they run.
  # The ones of KEYS fill a sheet's three tables; the ones of MEMBERS read
  # the whole tables and add members to the model's declarations.
  KEYS = %i[own_keys].freeze
  MEMBERS = %i[conditions macros nested_members validations enum_members aggregates joins plucks iteration construction
    column_writers index predicates orders factories string_builders class_methods].freeze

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
    rbs = added.dup
    sheets.each { write(rbs, _1) }
    # Declared once, after the models, for their order overloads. No
    # earlier contract declares Arel; one that did would need merging.
    if survey.ordered_finders && sheets.any?
      raise "Arel is already declared" if text.match?(/^(?:module|class) ::Arel\b/)
      rbs << PortableOrderedFinders::ARELS
    end
    # The DateTime a datetime column takes; the date library, where it is
    # loaded, declares the same superclass.
    if sheets.any? && rbs.include?("::DateTime | ::String | nil") && !text.match?(/^class ::DateTime\b/)
      rbs << "class ::Date\nend\nclass ::DateTime < ::Date\nend\n"
    end
    contracts.sheets_written(rbs)
    [rbs, { observation:, models: sheets.map { row(survey, _1) }, construction: survey.construction,
      iteration: survey.iteration, ordered_finders: survey.ordered_finders,
      temporal: report[:temporal],
      assumptions: ["ordinary schema decoding, association scopes and model construction",
        "no custom method dispatch or later overrides", "returned records do not establish successful persistence or destruction"] }]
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
    # A model has no alias until the alias contract finds one.
    sheet.found(enums: enumerations, aliases: [], collection: survey.safe_collections.key?(name))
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

  # create_attributes and query_attributes, and the methods that take
  # them: where and its chain, create!, and the finders of a relation.
  def self.conditions(sheet, survey)
    model, target, keyed = sheet.model, sheet.target, survey.keyed
    query_types = sheet.where
    fields_type = sheet.write.map { |key, type| "?#{key}: #{type}" }.join(", ")
    values = survey.observation["where_values"]
    associations = model.fetch(:associations).filter_map { _1[:name] if _1[:kind] == :belongs_to && _1[:type] }
    query_fields = query_types.map { |key, type|
      arms = associations.include?(key) ? where_association(type, values) : where_column(type, values)
      "?#{key}: #{arms}"
    }.join(", ")
    # A column no type is read for, such as a float, and a belongs_to the
    # contract did not resolve still name a condition Active Record reads:
    # the key stays checked, the value untyped.
    loose_keys = model.fetch(:columns).filter_map { _1.fetch(:name).to_s unless _1[:type] } +
      model.fetch(:associations).filter_map { _1[:name].to_s if _1[:kind] == :belongs_to && !_1[:type] }
    loose_keys = loose_keys.uniq.select { _1.match?(PortableSchema::IDENT) && !query_types.key?(_1) }
    query_fields = [query_fields, *loose_keys.map { "?#{_1}: untyped" }].reject(&:empty?).join(", ")
    # A hash under the model's own table name holds that table's columns.
    table_key = model[:table] if keyed["table"] && keyed["negated_table"] && model[:table].to_s.match?(PortableSchema::IDENT) &&
      !query_types.key?(model[:table]) && model.fetch(:associations).none? { _1[:name] == model[:table] }
    query_fields += ", ?#{table_key}: { #{query_fields} }" if table_key && !query_fields.empty?
    sheet.member(:types, "  type create_attributes = { #{fields_type} }\n  type query_attributes = { #{query_fields} }\n", on: %i[model])
    # A String is a SQL fragment, with its binds after it; the rows it
    # selects are not typed, only that the result is the model's query.
    # A Hash under a key is a joined table's conditions (Rails reads any
    # Hash value as a table), so a key that names another table passes
    # with its conditions untyped. The own table's key goes there too.
    # A String key names a column, or a table's column after a dot, and
    # its value stays untyped.
    query = "  def where: (#{target}::query_attributes) -> #{target}::_Query\n" \
      "           | () -> #{target}::_WhereChain\n" \
      "           | (::String, *untyped) -> #{target}::_Query\n" \
      "           | (::Hash[::Symbol, ::Hash[::Symbol, untyped]] | ::Hash[::String, untyped]) -> #{target}::_Query\n"
    create = "  def create!: (?#{target}::create_attributes) -> #{target}\n" \
      "             | (::Array[#{target}::create_attributes]) -> ::Array[#{target}]\n"
    class_where = !sheet.overridden.include?(:where)
    class_create = !sheet.overridden.include?(:create!)
    sheet.member(:where, on_class(query), on: %i[model]) if class_where
    sheet.member(:where, query, on: %i[collection relation left])
    sheet.member(:create, on_class(create), on: %i[model]) if class_create
    sheet.member(:create, create, on: %i[collection])
    # missing and associated take association names and give the relation
    # back joined on them; the names stay unchecked.
    sheet.member(:where, "  def not: (#{target}::query_attributes) -> #{target}::_Query\n" \
      "         | (::String, *untyped) -> #{target}::_Query\n" \
      "  def missing: (*untyped) -> #{target}::_Query\n  def associated: (*untyped) -> #{target}::_Query\n", on: %i[chain])
    sheet.member(:finders, "  def exists?: () -> bool\n             | (untyped) -> bool\n" \
      "  def count: () -> ::Integer\n           | (::Symbol | ::String) -> ::Integer\n" \
      "  def limit: (::Integer?) -> #{target}::_Query\n" \
      "  def destroy_all: () -> ::Array[#{target}]\n" \
      "  def first!: () -> #{target}\n", on: %i[relation])
    sheet.facts.merge!(where_associations: associations, loose_query_keys: loose_keys, table_key:, class_where:, class_create:)
  end

  # The association macros of the class body, one overload a declaration.
  def self.macros(sheet, survey)
    models, queried = survey.models, survey.queried
    grouped = survey.contracts.fetch(sheet.name).group_by { _1[:kind] }
    # A kind no row types still gets the scope lambdas read, where every
    # declaration of that kind names itself with a literal.
    body_calls = sheet.calls.reject(&:receiver)
    %i[has_many has_one belongs_to has_and_belongs_to_many].each do |kind|
      next if grouped.key?(kind)
      calls_of_kind = body_calls.select { _1.name == kind }
      next unless calls_of_kind.any? && calls_of_kind.all? { PortableSchema.literal(_1.arguments&.arguments&.first) }
      next unless calls_of_kind.any? { (scope = scope_target(_1, models)) && queried.include?(scope) }
      grouped[kind] = []
    end
    macros = grouped.map do |kind, associations|
      signatures = associations.map do |edge|
        arguments = [":#{edge.fetch(:name)}"]
        if edge[:order]
          scope = "::#{edge.fetch(:target)}::_Query"
          arguments << "^() [self: #{scope}] -> #{scope}"
        end
        arguments << edge[:options] if edge[:options]
        block = " { () [self: singleton(::#{edge[:block_extension]})] -> void }" if edge[:block_extension]
        "(#{arguments.join(', ')})#{block} -> void"
      end
      # A declaration of the same kind that no contract types keeps the
      # library's untyped call, so the typed overloads do not refuse it.
      loose = sheet.calls.filter_map do |call|
        next unless call.name == kind && !call.receiver
        literal = PortableSchema.literal(call.arguments&.arguments&.first)
        ":#{literal}" if literal && associations.none? { _1[:name] == literal }
      end.uniq
      # Active Record runs a scope lambda on the target's relation, not on
      # the declaring class. Where the call names its target plainly and
      # the target has a query interface, the lambda reads that interface.
      scoped = sheet.calls.filter_map do |call|
        next unless call.name == kind && !call.receiver
        literal = PortableSchema.literal(call.arguments&.arguments&.first)
        next unless literal && loose.include?(":#{literal}")
        scope = scope_target(call, models)
        ":#{literal}" if scope && queried.include?(scope)
      end.uniq
      scoped.each do |key|
        call = sheet.calls.find { _1.name == kind && ":#{PortableSchema.literal(_1.arguments&.arguments&.first)}" == key }
        scope = scope_target(call, models)
        signatures << "(#{key}, ^() [self: ::#{scope}::_Query] -> untyped, **untyped) ?{ (*untyped) -> untyped } -> void"
      end
      signatures.concat(loose.map { "(#{_1}, *untyped, **untyped) ?{ (*untyped) -> untyped } -> void" })
      "  def self.#{kind}: #{signatures.join("\n    | ")}\n"
    end.join
    sheet.member(:macros, macros, on: %i[model])
  end

  def self.validations(sheet, survey)
    validations = []
    if survey.validates && !sheet.overridden.include?(:validates)
      target = sheet.target
      strings = sheet.model.fetch(:columns).filter_map { _1.fetch(:name) if _1[:type] == "::String?" }
      local_regexps = survey.regexps.filter_map { _1.delete_prefix("#{target}::") if _1.start_with?("#{target}::") }
      validations = PortableValidations.scan(sheet.klass, strings, local_regexps,
        PortableValidations.included_calls(survey.files, sheet.name, sheet.klass))
      sheet.member(:validations, PortableValidations.members(validations), on: %i[model])
    end
    sheet.facts[:validations] = validations
  end

  def self.enum_members(sheet, _survey)
    enum_members = sheet.facts.fetch(:enums).flat_map { PortableEnum.members(_1) }
    macro_overloads = enum_members.grep(/def self\.enum:/).map { _1.delete_prefix("  def self.enum: ") }
    enum_members.reject! { _1.include?("def self.enum:") }
    enum_members << "  def self.enum: #{macro_overloads.join("\n    | ")}" unless macro_overloads.empty?
    sheet.member(:enums, enum_members.join("\n") + "\n", on: %i[model]) if enum_members.any?
  end

  # The aggregates of a money column, which give the column's value back.
  def self.aggregates(sheet, _survey)
    money_fields = sheet.model.fetch(:columns).filter_map { _1.fetch(:name) if _1[:codec] == :money }
    signatures = PortableMoney::AGGREGATE_TYPES.filter_map do |operation, type|
      next if money_fields.empty?
      keys = money_fields.map { ":#{_1}" }.join(" | ")
      [operation, "  def #{operation}: ((#{keys})) -> #{type}\n"]
    end
    class_aggregates = signatures.reject { |name, _| sheet.overridden.include?(name.to_sym) }
    sheet.member(:aggregates, on_class(class_aggregates.map(&:last).join), on: %i[model])
    sheet.member(:aggregates, signatures.map(&:last).join, on: %i[collection relation])
    sheet.facts.merge!(money_fields:, class_aggregates: class_aggregates.map(&:first))
  end

  # joins and includes by association name, and the relation after a left
  # join, where the other table's id may be nil.
  def self.joins(sheet, survey)
    model, target, observation = sheet.model, sheet.target, survey.observation
    association_names = model.fetch(:associations).filter_map { ":#{_1.fetch(:name)}" if _1[:type] }
    join_names = model.fetch(:associations).filter_map { _1[:name].to_s if _1[:target] && _1[:name].to_s.match?(PortableSchema::IDENT) }
    left_arms = observation["joins"] ? left_pluck_arms(model, survey.models) : []
    join_others = model.fetch(:associations).filter_map { _1[:name].to_s if !_1[:target] && _1[:name].to_s.match?(PortableSchema::IDENT) } - join_names
    join_text = observation["joins"] ? join_methods(join_names, target, left_arms.any?, join_others) : ""
    sheet.member(:joins, on_class(join_text), on: %i[model]) unless sheet.overridden.intersect?(%i[joins left_joins left_outer_joins])
    sheet.member(:joins, join_text, on: %i[relation])
    # A collection takes the class's joins where the conformance saw each
    # of them give a relation of the model on a collection.
    seen = observation["collection_queries"] || {}
    collection_joins = !join_text.empty? && !sheet.overridden.intersect?(JOIN_METHODS) && JOIN_METHODS.all? { seen[_1.to_s] == true }
    sheet.member(:joins, join_text, on: %i[collection]) if collection_joins
    # The class answers the other query methods untyped, so the collection
    # does too, for each one the conformance saw there.
    untyped = (COLLECTION_QUERIES - JOIN_METHODS).select { seen[_1.to_s] == true }.map(&:to_s)
    sheet.member(:query_methods, PortableApplication.untyped(untyped, []), on: %i[collection])
    sheet.facts.merge!(collection_joins:, collection_untyped: untyped)
    sheet.member(:distinct, "  def distinct: (?boolish) -> self\n", on: %i[relation]) if observation["joins"]
    sheet.member(:distinct, "  def distinct: (?boolish) -> self\n", on: %i[left])
    # includes preloads any association the model declares, several at
    # once and nested in a Hash, and keeps the model's rows.
    unless association_names.empty?
      preloads = (association_names + join_others.map { ":#{_1}" }).uniq.join(" | ")
      sheet.member(:includes, "  def includes: ((#{association_names.join(' | ')})) -> #{target}::_Query\n" \
        "              | ((#{preloads} | ::Hash[(#{preloads}), untyped]), *(#{preloads} | ::Hash[(#{preloads}), untyped])) -> #{target}::_Query\n",
        on: %i[relation])
    end
    sheet.facts.merge!(includes: association_names, left_arms:)
  end

  def self.plucks(sheet, _survey)
    # A column no type is read for plucks untyped values.
    pluck_untyped = sheet.model.fetch(:columns).filter_map { _1.fetch(:name).to_s unless _1[:type] }
      .select { _1.match?(PortableSchema::IDENT) && !sheet.pluck.key?(_1) }.uniq
    arms = pluck_arms(sheet.pluck.merge(pluck_untyped.to_h { [_1, "untyped"] }))
    pluck = arms.empty? ? "" : "  def pluck: #{arms.join("\n    | ")}\n"
    class_pluck = !sheet.overridden.include?(:pluck)
    sheet.member(:pluck, on_class(pluck), on: %i[model]) if class_pluck
    sheet.member(:pluck, pluck, on: %i[collection relation])
    left_arms = sheet.facts.fetch(:left_arms)
    sheet.member(:pluck, "  def pluck: #{(left_arms.map(&:last) + pluck_arms(sheet.pluck)).join("\n    | ")}\n", on: %i[left]) if left_arms.any?
    sheet.facts.merge!(pluck_untyped:, class_pluck:)
  end

  def self.iteration(sheet, survey)
    return unless survey.iteration
    target = sheet.target
    sheet.member(:each, "  def each: () { (#{target}) -> void } -> ::Array[#{target}]\n" \
      "          | () -> ::Enumerator[#{target}, ::Array[#{target}]]\n", on: %i[collection relation])
  end

  # Model.new takes what create! takes where the model keeps Active
  # Record's new and initialize and every writer of its own is read.
  def self.construction(sheet, survey)
    target = sheet.target
    class_construct = survey.construction && !sheet.overridden.include?(:new) &&
      sheet.defs.none? { !_1.receiver && _1.name == :initialize }
    class_construct &&= sheet.facts.fetch(:writers_complete)
    if class_construct
      block = "?{ (#{target}) -> void }"
      sheet.member(:construction, "  def initialize: (?#{target}::create_attributes) #{block} -> void\n", on: %i[model])
      sheet.member(:construction, "                | (::ActionController::Parameters) #{block} -> void\n", on: %i[model]) if survey.parameters
    end
    sheet.facts.merge!(class_construct:, construct_parameters: class_construct && survey.parameters)
  end

  # Model.new hands each key of its hash to that key's writer
  # (public_send("#{key}=")), so a column's writer takes what the hash
  # field takes. Ruby gives the right side back from an assignment.
  # Where new is not typed, a booted copy of the target says which
  # writers the model's class and mixins define above Active Record,
  # such as Devise's; the other column writers are Active Record's.
  def self.column_writers(sheet, survey)
    name, model, fields, files = sheet.name, sheet.model, sheet.write, survey.files
    class_construct = sheet.facts.fetch(:class_construct)
    writers = []
    booted = survey.booted_writers.dig("models", name)
    booted = nil unless booted && !booted.fetch("missing") && files[booted.fetch("path")] &&
      Digest::SHA256.hexdigest(files.fetch(booted.fetch("path"))) == booted.fetch("digest")
    if class_construct || booted
      own = sheet.instance_defs + (booted ? booted.fetch("writers") : [])
      skipped = sheet.facts.fetch(:enums).map { _1.fetch(:name) } + sheet.facts.fetch(:aliases).map { _1.fetch(:name) }
      writers = (model.fetch(:columns).map { _1.fetch(:name) } & survey.attributes.fetch(name).keys)
        .reject { skipped.include?(_1) || own.include?("#{_1}=") }
      writers.each { |column| sheet.member(:writers, "  def #{column}=: (#{fields.fetch(column)}) -> (#{fields.fetch(column)})\n", on: %i[model]) }
    end
    sheet.facts.merge!(writers:, writers_booted: !class_construct && !!booted)
  end

  # A record's [] reads an attribute by name as its reader does. A column
  # whose reader the model replaces keeps Active Record's writer and []
  # of the stored value, which the conformance checks.
  def self.index(sheet, survey)
    instance_defs = sheet.instance_defs
    return unless survey.keyed["index"] && !instance_defs.include?("[]")
    pluck_types = sheet.pluck
    stored = sheet.model.fetch(:columns).filter_map do |column|
      kind = column[:kind]
      next unless column[:reason] == "explicit model definition" && PortableSchema::TYPES.key?(kind) && !pluck_types.key?(column[:name])
      [column.fetch(:name), PortableSchema::TYPES.fetch(kind)]
    end.to_h
    stored.each do |column, type|
      next if instance_defs.include?("#{column}=") || sheet.facts.fetch(:writers).include?(column)
      sheet.member(:index, "  def #{column}=: (#{type}) -> (#{type})\n", on: %i[model])
    end
    arms = pluck_types.merge(stored).map { |field, type| "(:#{field}) -> (#{type})" }
    sheet.member(:index, "  def []: #{(arms + ['(::Symbol | ::String) -> untyped']).join("\n    | ")}\n", on: %i[model])
  end

  def self.predicates(sheet, survey)
    instance_defs = sheet.instance_defs
    # Active Record answers name? for each column with true or false,
    # which the conformance checks. A def of the model's own keeps its body.
    if survey.keyed["predicate"]
      sheet.model.fetch(:columns).each do |column|
        predicate = "#{column.fetch(:name)}?"
        next unless column[:name].to_s.match?(PortableSchema::IDENT) && !instance_defs.include?(predicate)
        next if sheet.declares?("  def #{predicate}:", upto: :predicates)
        sheet.member(:predicates, "  def #{predicate}: () -> bool\n", on: %i[model])
      end
    end
    # The dirty predicates of each column answer true or false, which the
    # conformance checks with and without from: and to:.
    if survey.keyed["dirty"]
      sheet.model.fetch(:columns).each do |column|
        column_name = column.fetch(:name).to_s
        next unless column_name.match?(PortableSchema::IDENT)
        ["#{column_name}_changed?", "#{column_name}_previously_changed?", "saved_change_to_#{column_name}?", "will_save_change_to_#{column_name}?"].each do |dirty|
          next if instance_defs.include?(dirty) || sheet.declares?("  def #{dirty}:", upto: :dirty)
          sheet.member(:dirty, "  def #{dirty}: (?from: untyped, ?to: untyped) -> bool\n", on: %i[model])
        end
      end
    end
  end

  def self.orders(sheet, survey)
    target, ordered_finders = sheet.target, survey.ordered_finders
    columns = sheet.model.fetch(:columns).map { _1.fetch(:name) } & sheet.write.keys
    order = columns.empty? ? "" : PortableOrderedFinders.order(columns, target, raw: ordered_finders)
    last = ordered_finders ? PortableOrderedFinders.last(target) : ""
    class_order = ordered_finders && columns.any? && !sheet.overridden.include?(:order)
    class_last = ordered_finders && !sheet.overridden.include?(:last)
    sheet.member(:order, order.sub("def order", "def self.order"), on: %i[model]) if class_order
    sheet.member(:last, last.sub("def last", "def self.last"), on: %i[model]) if class_last
    sheet.member(:order, order, on: ordered_finders ? %i[collection relation] : %i[relation])
    sheet.member(:last, last, on: %i[collection relation])
    sheet.facts.merge!(order_columns: columns, class_order:, class_last:)
  end

  def self.factories(sheet, survey)
    factories = []
    if survey.observation["factory_observation"] == PortableRecordFactories::OBSERVATIONS.to_h { [_1, true] }
      collections = survey.contracts.fetch(sheet.name).select { _1.fetch(:kind) == :has_many && survey.safe_collections.key?(_1[:target]) }
      child_fields = collections.to_h { [_1.fetch(:name), survey.attributes.fetch(_1.fetch(:target)).keys] }
      factories = PortableRecordFactories.scan(sheet.klass, sheet.name, sheet.write.keys, child_fields)
      factories.each { |factory| sheet.member(:factories, "  def self.#{factory.fetch(:name)}: () -> #{sheet.target}\n", on: %i[model]) }
    end
    sheet.facts[:factories] = factories
  end

  def self.string_builders(sheet, survey)
    string_builders = []
    if survey.observation["string_builder_observation"] == PortableStringBuilders::OBSERVATIONS.to_h { [_1, true] }
      string_builders = PortableStringBuilders.scan(sheet.klass)
      string_builders.each { |builder| sheet.member(:string_builders, "  def self.#{builder.fetch(:name)}: () -> ::String\n", on: %i[model]) }
    end
    sheet.facts[:string_builders] = string_builders
  end

  # A relation answers the model's public class methods, run scoped to
  # it. Their own signatures are untyped skeletons, so the relation's
  # call is untyped too. A relation method of the same name wins.
  def self.class_methods(sheet, survey)
    observation = survey.observation
    return unless observation.dig("scope", "class_method")
    hidden = sheet.calls.select { _1.name == :private_class_method }
      .flat_map { _1.arguments&.arguments || [] }.filter_map { PortableSchema.literal(_1) }
    delegated = sheet.defs.select { _1.receiver.is_a?(Prism::SelfNode) }.map { _1.name.to_s }.uniq.select { _1.match?(/\A[a-z_]\w*[?!]?\z/) } -
      observation.fetch("reserved_relation_methods") - hidden - %w[new]
    sheet.member(:class_methods, delegated.map { "  def #{_1}: (*untyped, **untyped) ?{ (*untyped) -> untyped } -> untyped\n" }.join, on: %i[relation])
  end

  # Writes one sheet: the members into the class and the collection that
  # the schema stage declared, and the interfaces that are this stage's.
  def self.write(rbs, sheet)
    target = sheet.target
    add_methods(rbs, PortableSchema.header(rbs, target), sheet.members(:model))
    # find_by(conditions) is where(conditions).take (finder_methods.rb), so
    # several keys, or an association's, take the conditions where takes.
    extend_finders(rbs, PortableSchema.header(rbs, target), target)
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
      **found.(:where_associations, :loose_query_keys, :pluck_untyped, :table_key),
      pluck_types: sheet.pluck, **found.(:enums), macros: survey.contracts.fetch(sheet.name),
      **found.(:collection, :class_pluck, :includes, :collection_joins, :collection_untyped, :class_where, :class_create, :class_construct, :construct_parameters,
        :writers, :writers_booted, :order_columns, :class_order, :class_last, :money_fields, :class_aggregates,
        :aliases, :nested_attributes, :validations, :factories, :string_builders),
      sti_column: sheet.model.fetch(:columns).any? { _1.values_at(:name, :kind, :type) == ["type", :string, "::String?"] },
      joins: sheet.facts.fetch(:left_arms).map { |assoc, arm| { "name" => assoc, "pluck" => arm } } }
  end

  def self.probe_iteration(signature, report)
    return { accepted: 0, rejected: 0 } unless report[:iteration]
    model = report.fetch(:models).find { _1.fetch(:collection) } || report.fetch(:models).first
    target = "::#{model.fetch(:name)}"
    rows = "#{target}::#{model.fetch(:collection) ? '_Rows' : '_Query'}"
    source = <<~RUBY
      class SigfactoryIterationProbe
        def materialized(rows) = rows.each { |row| record(row) }
        def deferred(rows) = rows.each
        def wrong_element(rows) = rows.each { |row| integer(row) }
        def record(value) = nil
        def integer(value) = nil
      end
    RUBY
    types = <<~RBS
      class ::SigfactoryIterationProbe
        def materialized: (#{rows}) -> ::Array[#{target}]
        def deferred: (#{rows}) -> ::Enumerator[#{target}, ::Array[#{target}]]
        def wrong_element: (#{rows}) -> void
        def record: (#{target}) -> void
        def integer: (::Integer) -> void
      end
    RBS
    diagnostics = Portable.measure({ "app/iteration_probe.rb" => source }, signature + types).fetch(:diagnostics)
    expected = [[4, "Ruby::ArgumentTypeMismatch"]]
    raise "Unexpected Active Record iteration diagnostics #{diagnostics}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: 2, rejected: expected.size }
  end
end

if $PROGRAM_NAME == __FILE__
  lock, cache = ARGV
  puts JSON.pretty_generate(PortableModelQueries.plan(File.binread(lock), cache))
end
