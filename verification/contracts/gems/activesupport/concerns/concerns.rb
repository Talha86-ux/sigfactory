# frozen_string_literal: true

# The contract of a model concern with `included` and `class_methods`: a
# concern of the application whose included block installs one ordered
# scope, whose class method gives `model_name.human`, and whose one
# instance method interpolates that prefix and a reader. It writes the
# concern's module and interfaces, the scope reader of each host, and the
# narrowed query of a single-table subclass, and puts `# @implements` at
# the end of the concern's `class_methods do` line in a copy of the
# checked file. README.md beside this file says what it stands on.
#
# Boundary: this file reads the application's own model files, the model
# rows that the model query stage reported, the signatures it wrote, and
# what the conformance saw. It loads no gem of the application;
# concerns_conformance.rb does.

require_relative "../../../contract"
# The small readers of a scope body, which the named scope stage shares.
require_relative "../../../../queries/portable_named_scopes"
require_relative "../../../../models/portable_association_extensions"
require_relative "../../../../application/portable_includers"
require_relative "../../activerecord/named_scopes/named_scopes"

module Contracts
  class Concerns < Contract
    about "A model concern whose included block installs one ordered scope, with a class method that gives model_name.human and an instance method that interpolates it with a reader: its module and interfaces, each host's scope, and a single-table subclass's narrowed query."
    after "named_scopes"

    stands_on "activemodel", "lib/active_model/naming.rb" => [
      "def human(options = {})",
      "translation = I18n.translate(key, scope: i18n_scope, count: 1, **options, default: defaults)",
      "translation = @human if translation == MISSING_TRANSLATION"
    ]
    stands_on "activesupport", "lib/active_support/concern.rb" => [
      "base.extend const_get(:ClassMethods) if const_defined?(:ClassMethods)",
      "base.class_eval(&@_included_block) if instance_variable_defined?(:@_included_block)",
      "mod.module_eval(&class_methods_module_definition)"
    ]
    stands_on "i18n", "lib/i18n/backend/base.rb" => ["def translate(locale, key, options = EMPTY_HASH)",
      "entry = lookup(locale, key, options[:scope], options) unless key.nil?"]
    # The narrowed query of a single-table subclass stands on the same
    # lines as the model queries' single-table premise.
    stands_on "activerecord", {
      "lib/active_record/core.rb" => ["if finder_needs_type_condition? && !ignore_default_scope?", ["relation.where!(type_condition)", "relation._where!(type_condition)"]],
      "lib/active_record/inheritance.rb" => ["sti_names  = ([self] + descendants).map(&:sti_name)",
        "predicate_builder.build(sti_column, sti_names)", "if using_single_table_inheritance?(record)",
        ["unless subclass == self || descendants.include?(subclass)", "unless subclass <= self"]],
      "lib/active_record/persistence.rb" => ["klass = discriminate_class_for_record(attributes)"]
    }, part: :single_table
    at_run_time "the I18n backend and its translations", free: "the class method and human are typed top, so no translation changes what the contract types"
    at_run_time "the inheritance column of a host", guarded: "the contract narrows a subclass only where the model query stage found the single-table column and neither the root nor ApplicationRecord changes the inheritance"
    # It installs a concern of its own in hosts on a table in memory, and
    # reads a scope through a single-table subclass.
    observed_by "concerns_conformance"
    assumes "Literal model hosts in the scanned source", "Standard Concern, schema and model name dispatch",
      "No later overrides or dynamically loaded hosts", "Narrowing requires ordinary single-table inheritance"

    STI_OVERRIDES = %w[inheritance_column inheritance_column= store_full_class_name= store_full_sti_class=
      default_scope all relation sti_name sti_class_for find_sti_class type_condition
      finder_needs_type_condition? discriminate_class_for_record instantiate].freeze
    # What the conformance must see for the signatures to hold.
    CONCERN = { class_methods: true, instance_methods: true, scopes: true, unrelated: false, translation: "Array", interpolation: "String" }.freeze
    INHERITED = %i[filtered parent_excluded sibling_excluded descendant_loaded direct_loaded decoder_rejects_sibling chained].to_h { [_1, true] }.freeze

    def self.write(page)
      seen = page.observed(**CONCERN)
      inherited = page.part?(:single_table) && page.observed(inherited_scope: INHERITED)
      rows = scan(page.files, page.report.fetch(:model_queries), seen.fetch("reserved_scope_names"), inherited)
      rows = rows.select do |row|
        text = page.files.fetch(row.fetch(:path)).lines.fetch(row.fetch(:line) - 1)
        page.takes_note?(row.fetch(:path), row.fetch(:line), after: text.index("class_methods do") + "class_methods do".size)
      end
      typed = class_method_types(page.files, page.text, page.report.fetch(:model_queries), rows.map { _1.fetch(:name) })
      page.note(rows:, class_methods: typed)
      page.add(typed.map { |row| "class ::#{row.fetch(:owner)}\n  def self.#{row.fetch(:name)}: () -> #{row.fetch(:type)}\nend\n" }.join)
      return if rows.empty?
      text = +"module ::ActiveSupport::Concern\nend\n"
      interfaces = RBS::Parser.parse_signature(page.text).last.grep(RBS::AST::Declarations::Interface).to_h { [_1.name.to_s, _1] }
      rows.each do |row|
        name = "::#{row.fetch(:name)}"
        scope, order, direction, prefix, instance, reader = row.values_at(:scope, :order, :direction, :prefix, :instance, :reader)
        types = row.fetch(:host_types).values.uniq
        reader_type = "(#{types.join(' | ')})"
        text << <<~RBS
          interface #{name}::_Record
            def #{reader}: () -> #{reader_type}
            def class: () -> #{name}::_Class
          end
          interface #{name}::_Class
            def #{prefix}: () -> top
            def model_name: () -> #{name}::_Name
          end
          interface #{name}::_Name
            def human: () -> top
          end
          interface #{name}::_Scope
            def order: (#{order}: :#{direction}) -> #{name}::_Scope
          end
          interface #{name}::_Install
            def scope: (:#{scope}, ^() [self: #{name}::_Scope] -> #{name}::_Scope) -> void
          end
          module #{name} : #{name}::_Record
            extend ::ActiveSupport::Concern
            def self.included: () { () [self: #{name}::_Install] -> void } -> void
            def self.class_methods: () { () [self: singleton(#{name}::ClassMethods)] -> void } -> void
            def #{instance}: () -> ::String
          end
          module #{name}::ClassMethods : #{name}::_Class
            def #{prefix}: () -> top
          end
        RBS
        row.fetch(:direct).each do |owner|
          text << <<~RBS
            class ::#{owner}
              include #{name}
              extend #{name}::ClassMethods
              def self.model_name: () -> #{name}::_Name
              def self.#{scope}: () -> ::#{owner}::_Query
            end
          RBS
        end
        row.fetch(:inherited).each do |owner, parent|
          text << "class ::#{owner} < ::#{parent}\n"
          root = row.fetch(:inherited_queries)[owner]
          text << "  def self.#{scope}: () -> ::#{owner}::_Query\n" if root
          text << "end\n"
          text << inherited_query_signatures(interfaces, owner, root) if root
        end
        page.annotate(row.fetch(:path), row.fetch(:line), "# @implements #{name}::ClassMethods")
      end
      page.add(text)
    end

    # The methods of a concern's `class_methods do` that one model alone
    # includes, each with the type its body gives on that model. Active
    # Support extends the host with the block's module, so such a method
    # runs on the host's singleton. A body is typed only when it is a
    # reader the signatures already give that singleton with no
    # parameters, such as a scope, or one method of what that reader
    # gives, with one overload and no parameters; any other method stays
    # as the pipeline declares it, untyped. The concerns the ordered-scope
    # rows type in full are left to them. The type goes on the host's
    # singleton, where a method the class declares stands before the one
    # the extended module declares: the module itself is the pipeline's,
    # declared after this stage, and a second definition in it would be
    # refused.
    def self.class_method_types(files, rbs, model_report, done)
      models = model_report.fetch(:models, []).to_set { _1.fetch(:name) }
      sources = files.select { |path, _| path.start_with?("app/") && path.end_with?(".rb") }
      sole = PortableIncluders.sole_includers(sources, models, PortableIncluders.mixed_elsewhere(sources))
      declarations = RBS::Parser.parse_signature(rbs).last
      found = sources.flat_map do |_, source|
        NamedScopes.concern_modules(Prism.parse(source).value).flat_map do |concern, node|
          owner = sole[concern]
          next [] if owner.nil? || done.include?(concern)
          blocks = (node.body&.body || []).select { _1.is_a?(Prism::CallNode) && _1.name == :class_methods && !_1.receiver && _1.block.is_a?(Prism::BlockNode) }
          next [] unless blocks.one? && blocks.first.block&.body.is_a?(Prism::StatementsNode)
          blocks.first.block.body.body.filter_map do |method|
            body = method_body(method) or next
            type = body_type(declarations, owner, body) or next
            { concern:, owner:, name: method.name.to_s, type: }
          end
        end
      end
      # A method written twice under one name is left untyped.
      found.group_by { _1.values_at(:concern, :name) }.values.select(&:one?).flatten
    end

    # The return of a reader with no arguments on the host's singleton,
    # or of one method with no arguments called on what it gives.
    def self.body_type(declarations, owner, body)
      return unless body.is_a?(Prism::CallNode) && !body.arguments && !body.block && !body.safe_navigation?
      if body.receiver
        inner = body_type(declarations, owner, body.receiver) or return
        return unless inner.match?(/\A::[A-Z]\w*(::[A-Z]\w*|::_[A-Z]\w*)*\z/)
        return sole_return(declarations, inner, body.name, :instance)
      end
      sole_return(declarations, "::#{owner}", body.name, :singleton)
    end

    # The return type of the one overload with no parameters and no block
    # of the method named, where one declaration alone gives it. A call
    # with no arguments picks that overload whatever others the method has.
    def self.sole_return(declarations, owner, name, kind)
      members = declarations.select { _1.name.to_s == owner }.flat_map(&:members).select do |member|
        member.is_a?(RBS::AST::Members::MethodDefinition) && member.name == name &&
          (kind == :singleton ? member.kind == :singleton : member.kind == :instance)
      end
      return unless members.one? && !members.first.overloading?
      bare = members.first.overloads.map(&:method_type).select do |type|
        !type.block && type.type.is_a?(RBS::Types::Function) && type.type.param_to_s == ""
      end
      return unless bare.one?
      bare.first.type.return_type.to_s.then { _1.start_with?("::") ? _1 : nil }
    end

    # The concerns of the model files that the contract reads, each with
    # its hosts. `model_report` is the model query stage's report: its
    # model rows give each host's reader type and order columns.
    def self.scan(files, model_report, reserved, inherited)
      files = files.select { |path, _| path.start_with?("app/models/") }
      groups = PortableSchema.model_nodes(files, true)
      models = model_report.fetch(:models).to_h { [_1.fetch(:name), _1] }
      definitions = files.flat_map do |path, source|
        PortableSchema.parse(source).grep(Prism::ModuleNode).filter_map do |node|
          name = node.constant_path.slice
          [name, path, node] if name.match?(/\A[A-Z][a-zA-Z0-9]*\z/)
        end
      end
      definitions.group_by(&:first).filter_map do |name, entries|
        next unless entries.one? && !groups.key?(name)
        _, path, node = entries.first
        row = concern(node) or next
        next if reserved.include?(row.fetch(:scope)) || row.fetch(:scope) == row.fetch(:prefix)
        source = files.fetch(path)
        next unless source.lines.fetch(row.fetch(:line) - 1).strip == "class_methods do"
        installed = hosts(groups, models, name, row) or next
        narrowed = inherited_queries(groups, models, installed, inherited)
        # The certificate holds the shared reader to each host's own type,
        # as the model query stage gave it.
        model_types = installed.fetch(:direct).to_h { [_1, models.fetch(_1).fetch(:pluck_types).fetch(row.fetch(:reader))] }
        row.merge(name:, path:, sha256: Digest::SHA256.hexdigest(source), **installed, inherited_queries: narrowed, model_types:)
      end
    end

    def self.block(call, name)
      return unless call.is_a?(Prism::CallNode) && call.name == name && !call.receiver && !call.arguments
      return unless call.block.is_a?(Prism::BlockNode) && !call.block.parameters
      PortableNamedScopes.single(call.block.body)
    end

    def self.method_body(method)
      return unless method.is_a?(Prism::DefNode) && !method.receiver && !method.parameters
      return unless PortableSchema::IDENT.match?(method.name.to_s)
      PortableNamedScopes.single(method.body)
    end

    def self.concern(node)
      registration, included, class_methods, instance_method, extra = node.body&.body
      return if extra || !registration.is_a?(Prism::CallNode) || registration.slice != "extend ActiveSupport::Concern"
      scope = block(included, :included)
      return unless PortableNamedScopes.implicit_call?(scope, :scope)
      args = scope.arguments&.arguments
      return unless args&.size == 2 && args.first.is_a?(Prism::SymbolNode)
      name = PortableSchema.literal(args.first) or return
      lambda = args.last
      return unless lambda.is_a?(Prism::LambdaNode) && !lambda.parameters
      order = PortableNamedScopes.single(lambda.body)
      return unless PortableNamedScopes.implicit_call?(order, :order)
      keys = PortableNamedScopes.keywords(order)
      return unless keys&.size == 1 && keys.values.first.is_a?(Prism::SymbolNode)
      direction = keys.values.first.unescaped
      return unless %w[asc desc].include?(direction)

      prefix = block(class_methods, :class_methods)
      return unless method_body(prefix)&.slice == "model_name.human"
      content = method_body(instance_method)
      return unless content.is_a?(Prism::InterpolatedStringNode)
      reads = content.parts.reject { _1.is_a?(Prism::StringNode) }.map do |part|
        return unless part.is_a?(Prism::EmbeddedStatementsNode)
        PortableNamedScopes.single(part.statements)
      end
      return unless reads.size == 2 && reads.first&.slice == "self.class.#{prefix.name}"
      reader = reads.last
      return unless reader.is_a?(Prism::CallNode) && !reader.receiver && !reader.arguments && !reader.block
      return unless PortableSchema::IDENT.match?(reader.name.to_s)
      { scope: name, order: keys.keys.first, direction:, prefix: prefix.name.to_s,
        instance: instance_method.name.to_s, reader: reader.name.to_s, line: class_methods.location.start_line }
    end

    def self.hosts(groups, models, name, row)
      direct = groups.filter_map do |owner, definitions|
        sites = definitions.flat_map do |_, klass|
          (klass.body&.body || []).grep(Prism::CallNode).select do |call|
            %i[include prepend extend].include?(call.name) && call.arguments&.arguments&.any? do |argument|
              argument.slice.delete_prefix("::") == name
            end
          end
        end
        return if sites.any? && !(sites.one? && include_call?(sites.first, name))
        owner if sites.any?
      end
      return if direct.empty?
      methods = %i[scope prefix instance reader].map { row.fetch(_1) }
      types = direct.to_h do |owner|
        model = models[owner] or return
        definitions = groups.fetch(owner)
        return unless definitions.one?
        statements = definitions.first.last.body.body
        calls = statements.grep(Prism::CallNode)
        return if calls.any? do |call|
          next false if include_call?(call, name)
          %i[include prepend extend].include?(call.name) ||
            (call.name == :scope && methods.include?(PortableSchema.literal(call.arguments&.arguments&.first)))
        end
        return if statements.grep(Prism::DefNode).any? { methods.include?(_1.name.to_s) || _1.name == :model_name }
        type = model.fetch(:pluck_types)[row.fetch(:reader)]
        return unless type && model.fetch(:order_columns).include?(row.fetch(:order))
        [owner, type]
      end

      known = types.dup
      inherited = {}
      loop do
        new_hosts = groups.filter_map do |owner, definitions|
          next if known.key?(owner)
          parents = definitions.map { _1.last.superclass&.slice }.uniq
          parent = parents.find { known.key?(_1) }
          next unless parent
          return unless definitions.one? && (definitions.first.last.body&.body || []).empty?
          [owner, parent]
        end
        break if new_hosts.empty?
        new_hosts.each do |owner, parent|
          inherited[owner] = parent
          known[owner] = known.fetch(parent)
        end
      end
      { direct: types.keys, inherited:, host_types: known }
    end

    def self.include_call?(call, name)
      return false unless call.name == :include && !call.receiver && !call.block
      args = call.arguments&.arguments
      args&.one? && args.first.slice.delete_prefix("::") == name
    end

    def self.inherited_queries(groups, models, installed, evidence)
      return {} unless evidence
      installed.fetch(:inherited).each_with_object({}) do |(owner, parent), queries|
        root = queries.fetch(parent, parent)
        next unless models[root]&.fetch(:sti_column)
        next unless [root, "ApplicationRecord"].all? do |ancestor|
          definitions = groups.fetch(ancestor, [])
          definitions.one? && (definitions.first.last.body&.body || []).none? do |node|
            (node.is_a?(Prism::DefNode) || node.is_a?(Prism::CallNode)) && STI_OVERRIDES.include?(node.name.to_s)
          end
        end
        queries[owner] = root
      end
    end

    def self.inherited_query_signatures(interfaces, owner, root)
      query = "::#{owner}::_Query"
      chain = "::#{owner}::_WhereChain"
      parent_query = "::#{root}::_Query"
      parent_chain = "::#{root}::_WhereChain"
      replacements = { parent_query => query, parent_chain => chain, "::#{root}" => "::#{owner}" }
      query_methods = PortableAssociationExtensions.members(interfaces.fetch(parent_query), replacements,
        %i[where order limit includes first!])
      chain_methods = PortableAssociationExtensions.members(interfaces.fetch(parent_chain), replacements, [:not])
      "interface #{query}\n#{query_methods}end\ninterface #{chain}\n#{chain_methods}end\n"
    end


    # A host's records give the instance method as a String and its scope
    # gives the host's own records; the class method is no String, and a
    # host's scope gives no other host's record. A single-table subclass's
    # scope chains as the subclass, and the parent's scope gives no
    # subclass record.
    def self.examples(probe, report)
      # A class method typed on its one host gives that type there and no
      # other.
      report.fetch("class_methods", []).each do |method|
        owner, name, type = method.values_at("owner", "name", "type")
        probe.accepts "::#{owner}.#{name}", as: type
        probe.refuses "::#{owner}.#{name}", as: type == "::Symbol" ? "::String" : "::Symbol"
      end
      row = report.fetch("rows").find { _1.fetch("direct").size >= 2 } or return
      first, second = row.fetch("direct").take(2)
      instance, scope, prefix = row.values_at("instance", "scope", "prefix")
      probe.accepts "record.#{instance}", record: "::#{first}", as: "::String"
      probe.accepts "record.#{instance}", record: "::#{second}", as: "::String"
      probe.accepts "::#{first}.#{scope}.first!", as: "::#{first}"
      probe.accepts "::#{second}.#{scope}.first!", as: "::#{second}"
      probe.refuses "::#{first}.#{prefix}", as: "::String"
      probe.refuses "::#{second}.#{scope}.first!", as: "::#{first}"
      child, root = row.fetch("inherited_queries").first
      return unless child
      probe.accepts "::#{child}.#{scope}.where.not(id: 1).order(:id).limit(1).first!", as: "::#{child}"
      probe.accepts "::#{child}.#{scope}", as: "::#{root}::_Query"
      probe.refuses "::#{root}.#{scope}.first!", as: "::#{child}"
    end

    def self.alternatives(type)
      case type
      when RBS::Types::Optional then ["nil", *alternatives(type.type)]
      when RBS::Types::Union then type.types.flat_map { alternatives(_1) }
      else [type.to_s]
      end.uniq
    end

    # For each concern: the shared reader that the written `_Record`
    # declares admits every type that a host's own reader gives (`safe`),
    # and a record that a narrowed subclass's query loads is the subclass
    # or one of its descendants.
    def self.certify(lean, report, signatures)
      report.fetch("rows").each do |row|
        row.fetch("inherited_queries").each_key do |child|
          lean.state "∀ (descendants : List String) (tag : Option String) (result : String), " \
            "loadRecord #{lean.word(child)} descendants tag = some result → result = #{lean.word(child)} ∨ result ∈ descendants",
            by: "fun _ _ _ loaded => loaded_record_is_compatible _ _ _ _ loaded", about: "The narrowed query of #{child}."
        end
        hosts = row.fetch("model_types").dup
        row.fetch("inherited").each { |owner, parent| hosts[owner] = hosts.fetch(parent) }
        actual = hosts.values.map { alternatives(RBS::Parser.parse_type(_1)) }
        shared = signatures.returns("::#{row.fetch('name')}::_Record", row.fetch("reader"))
        allowed = alternatives(RBS::Parser.parse_type(shared.to_s))
        tags = allowed.sort.each_with_index.to_h
        readers = actual.map { |kinds| "some #{lean.list(kinds.map { tags.fetch(_1) { tags.size } })}" }
        lean.state "safe #{lean.list(readers)} #{lean.list(tags.values)}", by: "(correct _ _).mp (by decide)",
          about: "The shared reader of #{row.fetch('name')} on each host."
      end
    end
  end
end
