# frozen_string_literal: true

require "test_helper"
require "hegel"

# Facts drawn from parts, with the names a database allows and Ruby does
# not, are written as RBS. Whatever the parts, the RBS parses and declares
# each method once, every column or alias of one that a keyword can name
# is a condition, each of them is an order, and the facts survive JSON.
class SignaturesPropertyTest < Minitest::Test
  include Hegel::Syntax::Methods

  SETTINGS = { test_cases: 200, seed: 5 }.freeze

  # Names a column or an association can carry: RBS keywords, Ruby
  # keywords, and names Ruby cannot call bare.
  ODD_NAMES = ["id", "end", "class", "type", "self", "nil", "in", "out", "untyped", "void", "bool", "interface",
               "Name", "first name", "2fa", "e-mail", "total?", "x!", "_hidden"].freeze
  MODELS = %w[Order LineItem Shop::Note Box].freeze
  TYPES = ["::Integer", "::String", "bool", %("a" | "b c"), "::ActiveSupport::TimeWithZone",
           "::Order::Id | ::Integer | ::String", "::Array[::String]"].freeze

  def odd_name = one_of(sampled_from(ODD_NAMES), from_regex("[a-z][a-z0-9_]{0,5}"))

  def attribute(tc, attribute_name)
    reads = tc.draw(optional(sampled_from(TYPES)))
    writes = reads && tc.draw(sampled_from(TYPES))
    Sigfactory::Facts::Attribute.new(name: attribute_name, null: tc.draw(booleans), reads: reads, writes: writes,
                                  type: "ActiveModel::Type::Value", untyped: reads ? nil : "a type sigfactory does not know")
  end

  def association(tc, association_name, models)
    macro = tc.draw(sampled_from(%w[belongs_to has_one has_many has_and_belongs_to_many]))
    collection = %w[has_many has_and_belongs_to_many].include?(macro)
    model = tc.draw(optional(sampled_from(models)))
    scoped = tc.draw(booleans)
    # The booted app says held only of a belongs_to it can name with no scope.
    held = macro == "belongs_to" && !model.nil? && !scoped && tc.draw(booleans)
    Sigfactory::Facts::Association.new(name: association_name, macro: macro, model: model,
                                    foreign_key: "#{association_name}_id", optional: tc.draw(booleans), scoped: scoped, defaulted: false, held: held,
                                    collection: collection, inverse_of: collection && tc.draw(booleans), polymorphic: false, disable_joins: false, ids: collection ? "#{association_name}_ids" : nil,
                                    extensions: collection ? tc.draw(arrays(sampled_from(["Quote", "Pricing::Rule", "Unknown::Ext"]), max_size: 2, unique: true)) : [])
  end

  def enum(tc, attribute_name)
    Sigfactory::Facts::Enum.new(attribute: attribute_name, plural: "#{attribute_name}s",
                             values: tc.draw(arrays(sampled_from(["paid", "b c", "end", "x-y"]), min_size: 1, max_size: 3, unique: true)),
                             prefix: tc.draw(optional(sampled_from(%w[is status]))), suffix: tc.draw(optional(just("now"))),
                             scopes: tc.draw(booleans), instance_methods: tc.draw(booleans))
  end

  def model(tc, model_name, models)
    names = tc.draw(arrays(odd_name, min_size: 1, max_size: 6, unique: true))
    attributes = names.map { attribute(tc, _1) }
    associations = tc.draw(arrays(odd_name, max_size: 3, unique: true)).map { association(tc, _1, models) }
    key = tc.draw(one_of(optional(sampled_from(names)), just(names.first(2))))
    scopes = tc.draw(arrays(odd_name, max_size: 2, unique: true))
    Sigfactory::Facts::Model.new(
      name: model_name, superclass: tc.draw(sampled_from(%w[ActiveRecord::Base ApplicationRecord])),
      table: model_name.downcase.tr(":", "_"), primary_key: key, path: "app/models/#{model_name.downcase}.rb",
      attributes: attributes, associations: associations,
      aliases: tc.draw(arrays(odd_name, max_size: 2, unique: true)).to_h { [_1, tc.draw(sampled_from(names + ["gone"]))] }.sort.to_h,
      virtual_attributes: (tc.draw(arrays(odd_name, max_size: 2, unique: true)) - names).map { attribute(tc, _1) },
      enums: tc.draw(booleans) ? [enum(tc, names.last)] : [], scopes: scopes,
      scope_extensions: tc.draw(arrays(sampled_from(scopes + ["gone"]), max_size: 2, unique: true)).map do |scope|
        methods = tc.draw(arrays(sampled_from(METHOD_NAMES), max_size: 2, unique: true)).map { defined_method(tc, _1, false) }
        Sigfactory::Facts::ScopeExtension.new(scope: scope, defined_methods: methods)
      end,
      relation_methods: tc.draw(arrays(sampled_from(METHOD_NAMES), max_size: 2, unique: true)).map { defined_method(tc, _1, false) },
      generated_methods: tc.draw(arrays(sampled_from(METHOD_NAMES + names.map { "#{_1}=" }), max_size: 3, unique: true)).map { defined_method(tc, _1, false) },
      proxy_methods: tc.draw(arrays(sampled_from(METHOD_NAMES), max_size: 2, unique: true)).map { defined_method(tc, _1, false) },
      class_method_owners: {},
      accessors: tc.draw(arrays(odd_name, max_size: 2, unique: true)), unsaved: Sigfactory::Facts::Unsaved.new(callbacks: [], defined: {}),
      untyped: attributes.select(&:untyped).map { Sigfactory::Facts::Untyped.new(subject: "attribute #{_1.name}", reason: _1.untyped.to_s, fix: nil, library: nil) }
    )
  end

  # Classes and modules of the app's own that are not models.
  NAMESPACES = %w[Quote Pricing Pricing::Rule Shop Box::Lid].freeze
  # Superclasses a class can stand on: known to the libraries, generic in
  # them, the app's own, or unknown to every signature.
  SUPERCLASSES = [nil, "Data", "Struct", "KeyError", "Unknown::Base", "Order", "Quote"].freeze
  # Method names Ruby can define and RBS must spell, quote, or leave out.
  METHOD_NAMES = ["call", "end", "class", "type", "self", "untyped", "==", "[]", "[]=", "+", "!", "to_s", "x?", "y!", "z=",
                  "Name", "first name", "a`b", "initialize", "members", "new", "included", "zone"].freeze

  # The libraries' signatures, as far as the drawn facts name them.
  LIBRARY = <<~RBS
    class Data
    end
    class Struct[unchecked out Elem]
    end
    class KeyError[K, R] < IndexError
    end
    class ActiveRecord::Base
    end
    module ActiveSupport::Concern
    end
    class ApplicationRecord < ActiveRecord::Base
    end
  RBS

  def defined_method(tc, name, singleton)
    parameters = tc.draw(arrays(sampled_from(Sigfactory::Facts::PARAMETER_KINDS), max_size: 5)).map do |kind|
      Sigfactory::Facts::Parameter.new(kind: kind, name: tc.draw(optional(one_of(odd_name, sampled_from(%w[* ** &])))))
    end
    Sigfactory::Facts::Method.new(name: name, singleton: singleton, visibility: tc.draw(sampled_from(Sigfactory::Facts::VISIBILITIES)),
                                parameters: parameters)
  end

  def namespace(tc, name, models, superclass: tc.draw(sampled_from(SUPERCLASSES)))
    kind = superclass || models.include?(name) || !tc.draw(booleans) ? "class" : "module"
    mixins = sampled_from([*NAMESPACES, *models, "ActiveSupport::Concern", "Unknown::Mixin"].reject { _1 == name })
    record = case superclass
             when "Data" then Sigfactory::Facts::Record.new(kind: "data", fields: tc.draw(arrays(odd_name, max_size: 3, unique: true)), keyword_init: nil)
             when "Struct" then Sigfactory::Facts::Record.new(kind: "struct", fields: tc.draw(arrays(odd_name, max_size: 3, unique: true)),
                                                            keyword_init: tc.draw(sampled_from([nil, true, false])))
             end
    methods = [false, true].flat_map do |singleton|
      tc.draw(arrays(sampled_from(METHOD_NAMES), max_size: 4, unique: true)).map { defined_method(tc, _1, singleton) }
    end
    Sigfactory::Facts::Namespace.new(
      name: name, kind: kind, superclass: kind == "class" ? superclass : nil,
      includes: tc.draw(arrays(mixins, max_size: 2, unique: true)), extends: tc.draw(arrays(mixins, max_size: 2, unique: true)),
      self_type: kind == "module" ? tc.draw(optional(sampled_from(["ApplicationRecord", "Quote", "Unknown::Base"]))) : nil,
      constants: tc.draw(arrays(sampled_from(%w[LIMIT RATES Ok odd-name]), max_size: 2, unique: true)),
      defined_methods: methods.sort_by { [_1.singleton ? 1 : 0, _1.name] }, record: record,
      url_helpers: tc.draw(sampled_from([nil, "paths", "urls"])),
      generated_methods: [false, true].flat_map do |singleton|
        tc.draw(arrays(sampled_from(METHOD_NAMES), max_size: 3, unique: true)).map { defined_method(tc, _1, singleton) }
      end,
      mailer_prefixes: [], mailer_actions: tc.draw(arrays(sampled_from(METHOD_NAMES), max_size: 3, unique: true)).map { defined_method(tc, _1, true).with(visibility: "public") },
      prepends: [],
      gem_methods: []
    )
  end

  LIBRARIES = %w[date json tmpdir].freeze

  def draw_facts(tc)
    names = tc.draw(arrays(sampled_from(MODELS), min_size: 1, max_size: 3, unique: true))
    models = names.map { model(tc, _1, names) }
    others = tc.draw(arrays(sampled_from(NAMESPACES), max_size: 3, unique: true))
    namespaces = models.map { namespace(tc, _1.name, names, superclass: _1.superclass) } + others.map { namespace(tc, _1, names) }
    Sigfactory::Facts.new(
      read_from: "app",
      ruby: tc.draw(sampled_from(%w[3.4 4.0 4.1])),
      rails: tc.draw(sampled_from(%w[7.2.2 8.0.4 8.1.0 8.1.4.1 9.0.0])),
      inputs: Sigfactory::Inputs.new(digest: "0" * 64, patterns: ["db/schema.rb"], files: { "db/schema.rb" => "1" * 64 }),
      routes: [], route_extensions: [], route_helpers: tc.draw(arrays(sampled_from(%w[root_path root_url order_path order_url]), max_size: 4, unique: true)).sort,
      namespaces: namespaces.sort_by(&:name), models: models,
      tableless: tc.draw(subsequences(others)).map { Sigfactory::Facts::Tableless.new(name: _1, table: _1.downcase) },
      unloaded: [], outside: [], referenced: [], indexed: {}, views: [], controllers: [], templates: [], config_options: [], load_hooks: [], patches: [],
      bodies: nil, typed_methods: nil, expansions: nil,
      libraries: tc.draw(booleans) ? nil : Sigfactory::Facts::Libraries.new(asked: LIBRARIES, loaded: tc.draw(subsequences(LIBRARIES)), read: tc.draw(subsequences(LIBRARIES))),
      answers: [], types_from_bodies: false, check_templates: false, check_tests: false, check_db: false, check_tasks: false, check_scripts: false, check_config: false, spec_constants: false, untyped_constants: [], constants: [], installations: {}, delegate_links: {}, anonymous_concerns: [], application_object: nil, test_libraries: nil, rake_files: nil
    )
  end

  # Some of the facts' methods, declared by the app's own signature files.
  def draw_declared(tc, facts)
    facts.namespaces.flat_map do |namespace|
      spellable = namespace.defined_methods.reject { _1.name.include?("`") }
      tc.draw(subsequences(spellable)).map { [namespace, _1] }
    end
  end

  # The declarations of the libraries and of an app file that declares
  # each of the methods given.
  def declarations(declared)
    Sigfactory::Declarations.new.add(RBS::Parser.parse_signature(LIBRARY)[2]).add(RBS::Parser.parse_signature(app_text(declared))[2])
  end

  def app_text(declared)
    declared.map do |namespace, method|
      "#{namespace.kind} ::#{namespace.name}\n  def #{"self." if method.singleton}#{Sigfactory::Signatures.method_name(method.name)}: (?) -> untyped\nend\n"
    end.join
  end

  # Each method a text declares, by its class or module, as often as it
  # declares it. A model that a module of its own takes as self declares
  # its public methods in its _Record interface, which also copies its
  # modules' for them to call; the facts say which of the interface's
  # methods are the model's own. Any other model declares them on itself.
  def declared_methods(texts, facts = nil)
    texts.flat_map do |text|
      RBS::Parser.parse_signature(text)[2].flat_map do |decl|
        record = decl.is_a?(RBS::AST::Declarations::Interface) && decl.name.to_s.end_with?("::_Record")
        next [] unless decl.is_a?(RBS::AST::Declarations::Class) || decl.is_a?(RBS::AST::Declarations::Module) || record

        owner = decl.name.to_s.delete_prefix("::").delete_suffix("::_Record")
        own = facts&.namespace(owner)&.defined_methods&.reject(&:singleton)&.map(&:name)
        decl.members.flat_map do |member|
          next [] if record && !(member.is_a?(RBS::AST::Members::MethodDefinition) && own&.include?(member.name.to_s))

          case member
          when RBS::AST::Members::MethodDefinition
            (member.kind == :singleton_instance ? %i[instance singleton] : [member.kind]).map { [owner, _1, member.name.to_s] }
          when RBS::AST::Members::Alias then [[owner, member.kind, member.new_name.to_s]]
          else []
          end
        end
      end
    end
  end

  # The keywords and the symbol literals of one class method's overloads.
  def keywords_and_symbols(text, model_name, method)
    decl = RBS::Parser.parse_signature(text)[2].find { _1.name.to_s == "::#{model_name}" }
    member = decl.members.find { _1.is_a?(RBS::AST::Members::MethodDefinition) && _1.singleton? && _1.name == method }
    types = member.overloads.map { _1.method_type.type }
    keywords = types.flat_map { _1.optional_keywords.keys.map(&:to_s) }
    rest = types.filter_map { _1.rest_positionals&.type }
    symbols = rest.flat_map { _1.is_a?(RBS::Types::Union) ? _1.types : [_1] }.grep(RBS::Types::Literal).map { _1.literal.to_s }
    [keywords, symbols]
  end

  # Steep joins the arms of a method on a union of models only where their
  # tags agree. A column name has one tag in every model, so the arms that
  # take it always join; two names of one model share a tag only where they
  # read the same type there, so an arm stays one type; and no column takes
  # the tag of the arms that take no column.
  def test_a_column_tag_joins_only_arms_of_one_type
    Hegel.test(**SETTINGS) do |tc|
      models = draw_facts(tc).models
      each = tc.draw(booleans)
      tags = Sigfactory::Signatures.column_tags(models, each)
      models.each do |model|
        Sigfactory::Signatures.queried(model).group_by { tags.fetch(_1.name) }.each do |tag, attributes|
          assert_operator tag, :>, Sigfactory::Signatures::EXPRESSION_TAG
          reads = attributes.map { Sigfactory::Signatures.column_read(_1, each) }
          assert_equal 1, reads.uniq.size, "#{model.name}: #{attributes.map(&:name)} share #{tag}"
        end
      end
    end
  end

  def test_the_signatures_of_any_facts_parse
    Hegel.test(**SETTINGS) do |tc|
      facts = draw_facts(tc)
      facts = with_concern(tc, facts) if tc.draw(booleans)
      Sigfactory::Signatures.of(facts, declarations(draw_declared(tc, facts)), calls: draw_calls(tc, facts)).each do |path, text|
        RBS::Parser.parse_signature(text)
      rescue RBS::ParsingError => e
        flunk "#{path}: #{e.message}\n#{text}"
      end
    end
  end

  # A mixin belongs to one receiver only. An expression with another
  # receiver or an argument need not give the app's own named routes.
  def test_route_mixins_follow_the_receiver
    Hegel.test(**SETTINGS) do |tc|
      verb = tc.draw(sampled_from(%w[include extend]))
      singleton = tc.draw(sampled_from([true, false]))
      source = tc.draw(sampled_from(%w[Rails.application.routes.url_helpers Rails.application.routes.url_helpers(false) engine.routes.url_helpers helpers]))
      line = "#{verb} #{source}"
      line = "class << self\n#{line}\nend" if singleton
      outlines = Sigfactory::Outline.of("class ShopLinks\n#{line}\nend")
      facts = draw_facts(tc)
      files = Sigfactory::Signatures.of(facts, Sigfactory::Declarations.new, outlines)
      emitted = files.fetch("shop_links.rbs").lines.grep(/::Sigfactory::Route/).map(&:strip)
      role = singleton ? "extend" : verb
      expected = if source == "Rails.application.routes.url_helpers" && !(singleton && verb == "extend")
                   ["#{role} ::Sigfactory::RoutePathHelpers", "#{role} ::Sigfactory::RouteUrlHelpers"]
                 else
                   []
                 end
      assert_equal expected, emitted
    end
  end

  # A relation and a collection can inherit a wider declaration from
  # Enumerable. The finder must keep the model that owns each one.
  def test_each_finder_keeps_its_model_with_and_without_a_count
    Hegel.test(**SETTINGS) do |tc|
      facts = draw_facts(tc)
      signatures = Sigfactory::Signatures.of(facts, Sigfactory::Declarations.new)
      name = tc.draw(sampled_from(%w[first last take]))
      facts.models.each do |model|
        next if model.scopes.include?(name)

        text = signatures.fetch(Sigfactory::Signatures.path_of(model.name))
        owner = "::#{model.name}"
        relation = "#{owner}::ActiveRecord_Relation"
        associated = "#{owner}::ActiveRecord_AssociationRelation"
        either = "(#{relation} | #{associated})"
        # The class's query may run under an association's scoping, and a
        # query through an association gives its association relation.
        {owner => either, relation => relation, associated => associated, "#{owner}::ActiveRecord_Associations_CollectionProxy" => associated}.each do |receiver, result|
          body = text[/^class #{Regexp.escape(receiver)}(?: |$).*?^end$/m]
          prefix = receiver == owner ? "self." : ""
          assert_includes body, "  def #{prefix}#{name}!: () -> #{owner}\n" unless model.scopes.include?("#{name}!")
          assert_includes body, "  def #{prefix}or: (#{either}) -> #{result}\n" unless model.scopes.include?("or")
          assert_match(/^  def #{Regexp.escape(prefix + name)}: \(\) -> #{owner}\?\n +\| \(::Integer\) -> ::Array\[#{owner}\]$/, body)
        end
      end
    end
  end

  def test_every_column_is_a_condition_keyword_and_an_order_literal
    Hegel.test(**SETTINGS) do |tc|
      facts = draw_facts(tc)
      signatures = Sigfactory::Signatures.of(facts, Sigfactory::Declarations.new)
      facts.models.each do |model|
        text = signatures.fetch(Sigfactory::Signatures.path_of(model.name))
        where, = keywords_and_symbols(text, model.name, :where)
        _, order = keywords_and_symbols(text, model.name, :order)
        columns = model.attributes.map(&:name)
        taken = columns + model.virtual_attributes.map(&:name)
        aliases = model.aliases.filter_map { |name, target| name if columns.include?(target) && !taken.include?(name) }
        (columns + aliases).each do |name|
          assert_includes where, name, model.name if name.match?(Sigfactory::Signatures::KEYWORD)
          assert_includes order, name, model.name
        end
      end
    end
  end

  # Every method the app's own files define is declared once, by sigfactory
  # or by the app, whichever the app's signature files say.
  def test_every_defined_method_is_declared_exactly_once
    Hegel.test(**SETTINGS) do |tc|
      facts = draw_facts(tc)
      facts = with_concern(tc, facts) if tc.draw(booleans)
      declared = draw_declared(tc, facts)
      counts = declared_methods([*Sigfactory::Signatures.of(facts, declarations(declared), calls: draw_calls(tc, facts)).values, app_text(declared)], facts).tally
      facts.namespaces.each do |namespace|
        namespace.defined_methods.reject { _1.name.include?("`") }.each do |method|
          key = [namespace.name, method.singleton ? :singleton : :instance, method.name]
          assert_equal 1, counts[key], key.inspect
        end
      end
    end
  end

  # RBS refuses a class that declares one method twice, so whatever the
  # facts hold, sigfactory's signatures declare each method at most once.
  def test_no_method_is_declared_twice
    Hegel.test(**SETTINGS) do |tc|
      facts = draw_facts(tc)
      facts = with_concern(tc, facts) if tc.draw(booleans)
      counts = declared_methods(Sigfactory::Signatures.of(facts, declarations(draw_declared(tc, facts)), calls: draw_calls(tc, facts)).values, facts).tally
      assert_equal({}, counts.select { _2 > 1 })
    end
  end

  # The facts with one more module, which one drawn model alone includes,
  # so it takes the model's record interface as self.
  def with_concern(tc, facts)
    model = tc.draw(sampled_from(facts.models.map(&:name)))
    concern = namespace(tc, "Concerned", []).with(kind: "module", superclass: nil, self_type: "ApplicationRecord", includes: [], extends: [], record: nil)
    namespaces = facts.namespaces.map { _1.name == model ? _1.with(includes: [*_1.includes, "Concerned"]) : _1 }
    facts.with(namespaces: [*namespaces, concern].sort_by(&:name))
  end

  # What the modules of the facts can call on their self: for each module,
  # nil (it may call any name) or some of the names the facts know.
  def draw_calls(tc, facts)
    names = (facts.namespaces.flat_map { |namespace| namespace.defined_methods.map(&:name) } +
             facts.models.flat_map { |model| model.attributes.map(&:name) }).uniq.sort
    facts.namespaces.select { _1.kind == "module" }.to_h do |namespace|
      [namespace.name, (tc.draw(subsequences(names)) unless tc.draw(booleans))]
    end
  end

  # A model declares a public record method on itself only when no module
  # that takes its record interface as self can call it: a call in such a
  # module reaches the method through the interface.
  def test_a_module_reaches_each_record_method_it_calls_through_the_interface
    Hegel.test(**SETTINGS) do |tc|
      facts = with_concern(tc, draw_facts(tc))
      calls = draw_calls(tc, facts)
      decls = Sigfactory::Signatures.of(facts, declarations(draw_declared(tc, facts)), calls:).values.flat_map { RBS::Parser.parse_signature(_1)[2] }
      decls.grep(RBS::AST::Declarations::Module).each do |mod|
        record = mod.self_types.map(&:name).map(&:to_s).find { _1.end_with?("::_Record") } or next
        called = calls[mod.name.to_s.delete_prefix("::")] or next
        model = decls.find { _1.is_a?(RBS::AST::Declarations::Class) && _1.name.to_s == record.delete_suffix("::_Record") }
        on_class = model.members.grep(RBS::AST::Members::MethodDefinition).select { _1.kind == :instance && _1.visibility != :private }.map { _1.name.to_s }
        assert_empty on_class & called - ["initialize"], "#{model.name} declares what #{mod.name} calls"
      end
    end
  end

  # Taking one declaration out of the app's signature files puts that
  # method into sigfactory's, and changes nothing else.
  def test_removing_a_declaration_adds_exactly_that_method
    Hegel.test(**SETTINGS) do |tc|
      facts = draw_facts(tc)
      declared = draw_declared(tc, facts)
      next if declared.empty?

      index = tc.draw(integers(min_value: 0, max_value: declared.size - 1))
      removed = declared.fetch(index)
      kept = declared.reject.with_index { _2 == index }
      before = declared_methods(Sigfactory::Signatures.of(facts, declarations(declared)).values, facts)
      after = declared_methods(Sigfactory::Signatures.of(facts, declarations(kept)).values, facts)
      namespace, method = removed
      assert_equal [[namespace.name, method.singleton ? :singleton : :instance, method.name]], after - before
      assert_equal before.size + 1, after.size
    end
  end

  # A singular reader is nilable whether or not Rails marks the association
  # required. The flag says the foreign key may be null, not that the
  # target row is there. Only where the database holds the record to its
  # target does a saved record read no nil, and then the record that may
  # not be saved keeps it.
  def test_a_singular_association_reader_is_nilable_unless_the_database_holds_it
    Hegel.test(**SETTINGS) do |tc|
      optional = tc.draw(booleans)
      macro = tc.draw(sampled_from(%w[belongs_to has_one]))
      held = macro == "belongs_to" && tc.draw(booleans)
      association = Sigfactory::Facts::Association.new(name: "customer", macro: macro, model: "Customer", foreign_key: "customer_id",
                                                    optional: optional, scoped: !held && tc.draw(booleans), defaulted: false, held: held,
                                                    collection: false, inverse_of: false, polymorphic: false, disable_joins: false, ids: nil, extensions: [])
      attribute = Sigfactory::Facts::Attribute.new(name: "id", null: false, reads: "::Integer", writes: "::Integer", type: "integer", untyped: nil)
      model = Sigfactory::Facts::Model.new(name: "Order", superclass: "ApplicationRecord", table: "orders", primary_key: "id",
                                        path: "app/models/order.rb", attributes: [attribute], virtual_attributes: [], aliases: {},
                                        associations: [association], enums: [], scopes: [], scope_extensions: [], relation_methods: [], class_method_owners: {},
                                        proxy_methods: [], generated_methods: [], accessors: [], untyped: [],
                                        unsaved: Sigfactory::Facts::Unsaved.new(callbacks: [], defined: {}))
      empty = { includes: [], extends: [], self_type: nil, constants: [], defined_methods: [], record: nil, url_helpers: nil,
                generated_methods: [], mailer_prefixes: [], mailer_actions: [], prepends: [], gem_methods: [] }
      namespaces = [
        Sigfactory::Facts::Namespace.new(name: "Order", kind: "class", superclass: "ApplicationRecord", **empty),
        Sigfactory::Facts::Namespace.new(name: "ApplicationRecord", kind: "class", superclass: "ActiveRecord::Base", **empty)
      ]
      facts = Sigfactory::Facts.new(read_from: "app", ruby: "4.0", rails: "8.1.4.1", inputs: Sigfactory::Inputs.new(digest: "0" * 64, patterns: ["db/schema.rb"], files: { "db/schema.rb" => "1" * 64 }),
                                 routes: [], route_extensions: [], route_helpers: [], namespaces: namespaces, models: [model], tableless: [], unloaded: [], outside: [],
                                 referenced: [], indexed: {}, libraries: nil, bodies: nil, typed_methods: nil, expansions: nil, views: [], controllers: [], templates: [], config_options: [], load_hooks: [], patches: [], answers: [], types_from_bodies: false, check_templates: false, check_tests: false, check_db: false, check_tasks: false, check_scripts: false, check_config: false, spec_constants: false, untyped_constants: [], constants: [], installations: {}, delegate_links: {}, anonymous_concerns: [], application_object: nil, test_libraries: nil, rake_files: nil)
      text = Sigfactory::Signatures.of(facts, Sigfactory::Declarations.new).fetch("order.rbs")
      decls = RBS::Parser.parse_signature(text)[2]
      record, unsaved = %w[_Record _Unsaved].map do |name|
        decls.find { _1.is_a?(RBS::AST::Declarations::Interface) && _1.name.to_s == "::Order::#{name}" }
      end
      record ||= decls.find { _1.name.to_s == "::Order" }
      assert_equal held ? "::Customer" : "::Customer?", readers(record).fetch(:customer).to_s
      assert_equal held ? ["::Customer?"] : [], [readers(unsaved)[:customer]].compact.map(&:to_s)
      assert_equal held ? %w[id customer] : %w[id], Sigfactory::Signatures.unsaved_readers(model)
    end
  end

  # The instance readers of an interface or a class, each with the type it
  # returns. An alias reads what its target reads.
  def readers(interface)
    defined = interface.members.grep(RBS::AST::Members::MethodDefinition).select { _1.kind == :instance }.to_h { [_1.name, _1.overloads.fetch(0).method_type.type.return_type] }
    aliases = interface.members.grep(RBS::AST::Members::Alias).select { _1.kind == :instance }.to_h { [_1.new_name, defined[_1.old_name]] }
    defined.merge(aliases.compact)
  end

  # A record that may not be saved differs from a saved one only where a
  # reader gains nil: every reader of the _Unsaved interface is a reader of
  # the model with the same type and no nil. So a saved record goes
  # wherever the other is asked for, and the reverse. Only a column that
  # the database holds to a value, and a belongs_to that it holds to a
  # row, is in it.
  def test_a_record_that_may_not_be_saved_differs_from_a_saved_one_by_nil_alone
    Hegel.test(**SETTINGS) do |tc|
      facts = draw_facts(tc)
      signatures = Sigfactory::Signatures.of(facts, declarations(draw_declared(tc, facts)))
      facts.models.each do |model|
        decls = RBS::Parser.parse_signature(signatures.fetch(Sigfactory::Signatures.path_of(model.name)))[2]
        record, unsaved = %w[_Record _Unsaved].map { |name| decls.find { _1.name.to_s == "::#{model.name}::#{name}" } }
        record ||= decls.find { _1.name.to_s == "::#{model.name}" }
        saved = readers(record)
        readers(unsaved).each do |name, type|
          assert_kind_of RBS::Types::Optional, type, "#{model.name}##{name}"
          assert_equal saved.fetch(name), type.type, "#{model.name}##{name}"
        end
        columns = model.attributes.reject { _1.null || _1.reads.nil? }.map { _1.name.to_sym }
        held = model.associations.select(&:held).map { _1.name.to_sym }
        assert_empty readers(unsaved).keys - columns - model.aliases.keys.map(&:to_sym) - held, model.name
      end
    end
  end

  # Whatever parameters Ruby reports, a method that takes typed options is
  # written as one RBS can read: each option is a keyword of that type,
  # any other keyword is taken, and the positionals are the ones the
  # method has without the options.
  def test_parameters_with_typed_options_parse_and_keep_the_positionals
    Hegel.test(**SETTINGS) do |tc|
      parameters = defined_method(tc, "call", false).parameters
      names = tc.draw(arrays(sampled_from(%w[if unless with]), min_size: 1, unique: true))
      option = "(#{Sigfactory::Signatures::CALLBACK}) | T"
      written = Sigfactory::Signatures.parameters(parameters, options: names.to_h { [_1, option] })
      type = RBS::Parser.parse_method_type("[T] #{written} #{Sigfactory::Signatures::INSTANCE_BLOCK} -> untyped").type
      plain = RBS::Parser.parse_method_type("#{Sigfactory::Signatures.parameters(parameters)} -> untyped").type
      keywords = type.required_keywords.merge(type.optional_keywords)
      names.each do |name|
        proc_type, variable = keywords.fetch(name.to_sym).type.types
        assert_instance_of RBS::Types::Bases::Instance, proc_type.self_type
        assert_equal :T, variable.name
      end
      assert type.rest_keywords
      assert_equal [plain.required_positionals.size, plain.optional_positionals.size, plain.rest_positionals.nil?],
                   [type.required_positionals.size, type.optional_positionals.size, type.rest_positionals.nil?]
      assert_equal (plain.required_keywords.keys + plain.optional_keywords.keys + names.map(&:to_sym)).uniq.sort, keywords.keys.sort
    rescue RBS::ParsingError => e
      flunk "#{written}: #{e.message}"
    end
  end

  # Empty lines, repeated actions and several routes on one line all
  # keep the same source location when a file is compiled.
  def test_each_route_stays_on_the_line_that_defined_it
    Hegel.test(test_cases: 60, seed: 16) do |tc|
      lines = tc.draw(integers(min_value: 1, max_value: 10))
      slots = tc.draw(arrays(integers(min_value: 1, max_value: lines), min_size: 1, max_size: 15))
      routes = slots.map do |line|
        Sigfactory::Facts::Route.new(path: "config/routes.rb", controller: "::OrdersController", action: "show", line:, lines:, reason: nil)
      end
      read = Sigfactory::Templates.routes(Shop.facts.with(routes:)).fetch(0)
      assert_equal lines, read.text.lines.size
      assert_equal slots.sort, read.text.lines.each_with_index.flat_map { |text, index| [index + 1] * text.scan("::OrdersController.new.show").size }
    end
  end

  def test_facts_round_trip_through_json
    Hegel.test(**SETTINGS) do |tc|
      facts = draw_facts(tc)
      if tc.draw(booleans)
        names = tc.draw(arrays(sampled_from(ODD_NAMES), min_size: 1, max_size: 5, unique: true))
        methods = names.sort.map { defined_method(tc, _1, false).with(visibility: "public") }
        object = Sigfactory::Facts::ApplicationObject.new(superclass: "Shop::Application", defined_methods: methods)
        facts = facts.with(application_object: object)
      end
      assert_equal facts, Sigfactory::Facts.parse(facts.to_json)
    end
  end
end
