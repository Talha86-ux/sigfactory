# frozen_string_literal: true
# rbs_inline: enabled

require "json"
require "ripper"
require "yaml"
require_relative "inputs"

# Reads the facts of a booted Rails app: its models, each attribute's Ruby
# types, its associations, enums, and scopes, the shape of every class and
# module the app's own code defines, and what the app answers about each name
# the app's own signature files declare. It runs inside the app process (through
# `bin/rails runner`), so it loads nothing of sigfactory but Inputs, and nothing
# outside the standard library. Asked about the methods a shipped contract
# stands on, it loads Definitions too, which reads them with Prism.
# Everything after it reads the JSON.
module Sigfactory
  # Declares the Ruby types of an attribute type class the app defines.
  # config/sigfactory.rb calls it; the block receives the type object.
  #
  #   Sigfactory.attribute_type "Money::Type", reads: Money, writes: [Money, Integer]
  #
  # @rbs name: String
  # @rbs reads: untyped
  # @rbs writes: untyped
  # @rbs &block: ? (untyped) -> Hash[Symbol, untyped]
  #: (String, ?reads: untyped, ?writes: untyped) ?{ (untyped) -> Hash[Symbol, untyped] } -> void
  def self.attribute_type(name, reads: nil, writes: nil, &block)
    Reflect::DECLARED[name] = block || ->(_type) { { reads: reads, writes: writes } }
  end

  # @rbs!
  #   self.@types_from_bodies: bool

  @types_from_bodies = false

  # Whether sigfactory writes the result type of each method of the app's
  # own, and the type of each instance variable, from the types the
  # checker gives their bodies and the values written to them.
  # config/sigfactory.rb turns it on:
  #
  #   Sigfactory.types_from_bodies = true
  #
  # @rbs on: bool
  #: (bool) -> void
  def self.types_from_bodies=(on)
    raise ArgumentError, "config/sigfactory.rb: types_from_bodies takes true or false, not #{on.inspect}" unless on == true || on == false

    @types_from_bodies = on
  end

  #: () -> bool
  def self.types_from_bodies = @types_from_bodies

  # Says that premises of the types sigfactory ships do not hold in the
  # app, each as the sentence `sigfactory assumed` prints. sigfactory reads
  # these sentences from the text of config/sigfactory.rb, not from this
  # call, so the call only checks that each is a String:
  #
  #   Sigfactory.does_not_hold "no render passes stream: true; a streamed render gives a streaming body, not a String"
  #
  # @rbs sentences: Array[untyped]
  #: (*untyped) -> void
  def self.does_not_hold(*sentences)
    raise ArgumentError, "config/sigfactory.rb: does_not_hold takes the sentences of sigfactory assumed, not #{sentences.inspect}" if sentences.empty? || !sentences.all?(String)
  end

  # @rbs!
  #   self.@check_templates: bool

  @check_templates = false

  # Whether the checker reads the app's templates, each as a method of the
  # view of its controller or mailer, and sigfactory check prints what it
  # finds there. config/sigfactory.rb turns it on:
  #
  #   Sigfactory.check_templates = true
  #
  # @rbs on: bool
  #: (bool) -> void
  def self.check_templates=(on)
    raise ArgumentError, "config/sigfactory.rb: check_templates takes true or false, not #{on.inspect}" unless on == true || on == false

    @check_templates = on
  end

  #: () -> bool
  def self.check_templates = @check_templates

# @rbs!
#   self.@check_tests: bool

@check_tests = false

# Whether the checker reads the app's test/ and spec/ too, in the target
# of the Steepfile that checks app/, so an app need not change its own
# Steepfile. config/sigfactory.rb turns it on:
#
#   Sigfactory.check_tests = true
#
# @rbs on: bool
#: (bool) -> void
def self.check_tests=(on)
  raise ArgumentError, "config/sigfactory.rb: check_tests takes true or false, not #{on.inspect}" unless on == true || on == false

  @check_tests = on
end

#: () -> bool
def self.check_tests = @check_tests

# @rbs!
#   self.@check_db: bool

@check_db = false

# Whether the checker reads the app's db/ too (its migrations and schema
# files), in the target of the Steepfile that checks app/, as check_tests
# does for the tests. config/sigfactory.rb turns it on:
#
#   Sigfactory.check_db = true
#
# @rbs on: bool
#: (bool) -> void
def self.check_db=(on)
  raise ArgumentError, "config/sigfactory.rb: check_db takes true or false, not #{on.inspect}" unless on == true || on == false

  @check_db = on
end

#: () -> bool
def self.check_db = @check_db

# @rbs!
#   self.@check_tasks: bool
#   self.@check_scripts: bool

@check_tasks = false
@check_scripts = false

# Whether the checker reads the app's other Ruby too: config/ (the routes
# and the initializers), the Rake tasks, the Rakefile, config.ru, the
# scripts under bin/ and script/, and any other folder of Ruby files at the
# top, in the target of the Steepfile that checks app/, as check_tests does
# for the tests. A rename then sees the calls these files make.
# config/sigfactory.rb turns it on:
#
#   Sigfactory.check_scripts = true
#
# @rbs on: bool
#: (bool) -> void
def self.check_scripts=(on)
  raise ArgumentError, "config/sigfactory.rb: check_scripts takes true or false, not #{on.inspect}" unless on == true || on == false

  @check_scripts = on
end

#: () -> bool
def self.check_scripts = @check_scripts

# A shop can check its tasks without reading boot scripts.
# @rbs on: bool
#: (bool) -> void
def self.check_tasks=(on)
  raise ArgumentError, "config/sigfactory.rb: check_tasks takes true or false, not #{on.inspect}" unless on == true || on == false

  @check_tasks = on
end

#: () -> bool
def self.check_tasks = @check_tasks

# @rbs!
#   self.@check_config: bool

@check_config = false

# The routes have their own DSL. The rest of config can be checked
# without also asking the checker to read every script.
# @rbs on: bool
#: (bool) -> void
def self.check_config=(on)
  raise ArgumentError, "config/sigfactory.rb: check_config takes true or false, not #{on.inspect}" unless on == true || on == false

  @check_config = on
end

#: () -> bool
def self.check_config = @check_config

  # Turn on only for the boot where a tool wants to read the proof.
  # @rbs self.@trace_delegates: bool
  @trace_delegates = false

  # @rbs on: bool
  #: (bool) -> void
  def self.trace_delegates=(on)
    raise ArgumentError, "Sigfactory.trace_delegates takes true or false" unless on == true || on == false

    @trace_delegates = on
  end

  #: () -> bool
  def self.trace_delegates = @trace_delegates

# @rbs!
#   self.@spec_constants: bool

@spec_constants = false

# A checked spec may declare a root value for its own use. This
# switch never loads the spec or guesses the type of that value.
# @rbs on: bool
#: (bool) -> void
def self.spec_constants=(on)
  raise ArgumentError, "config/sigfactory.rb: spec_constants takes true or false, not #{on.inspect}" unless on == true || on == false

  @spec_constants = on
end

#: () -> bool
def self.spec_constants = @spec_constants

  module Reflect
    # Each type class Rails ships, by exact class name, to what a read returns
    # and what an assignment or a query condition accepts. A subclass is not
    # looked up through its parent: an app's subclass can cast to anything.
    BUILT_IN = {
      "ActiveModel::Type::BigInteger" => ["::Integer", "::Integer"],
      "ActiveModel::Type::Binary" => ["::String", "::String"],
      "ActiveModel::Type::Boolean" => ["bool", "bool"],
      "ActiveModel::Type::Date" => ["::Date", "::Date"],
      "ActiveModel::Type::DateTime" => ["::Time", "::Time | ::ActiveSupport::TimeWithZone"],
      "ActiveModel::Type::Decimal" => ["::BigDecimal", "::BigDecimal | ::Integer"],
      "ActiveModel::Type::Float" => ["::Float", "::Float | ::Integer"],
      "ActiveModel::Type::ImmutableString" => ["::String", "::String"],
      "ActiveModel::Type::Integer" => ["::Integer", "::Integer"],
      "ActiveModel::Type::String" => ["::String", "::String"],
      "ActiveModel::Type::Time" => ["::Time", "::Time | ::ActiveSupport::TimeWithZone"],
      "ActiveRecord::Type::Date" => ["::Date", "::Date"],
      "ActiveRecord::Type::DateTime" => ["::Time", "::Time | ::ActiveSupport::TimeWithZone"],
      "ActiveRecord::Type::DecimalWithoutScale" => ["::Integer", "::Integer"],
      "ActiveRecord::Type::Text" => ["::String", "::String"],
      "ActiveRecord::Type::Time" => ["::Time", "::Time | ::ActiveSupport::TimeWithZone"],
      "ActiveRecord::Type::UnsignedInteger" => ["::Integer", "::Integer"],
      "ActiveRecord::ConnectionAdapters::SQLite3Adapter::SQLite3Integer" => ["::Integer", "::Integer"]
    }.freeze #: Hash[String, [String, String]]

    # A time zone aware attribute wraps the database type and reads in the
    # app's zone. Only these wrapped types are known to read as a time: an
    # adapter's own date type can read as something else, such as infinity.
    TIME_ZONE_CONVERTER = "ActiveRecord::AttributeMethods::TimeZoneConversion::TimeZoneConverter" #: String
    ZONED = ["ActiveModel::Type::DateTime", "ActiveRecord::Type::DateTime", "ActiveModel::Type::Time", "ActiveRecord::Type::Time"].freeze #: Array[String]
    IN_ZONE = ["::ActiveSupport::TimeWithZone", "::ActiveSupport::TimeWithZone | ::Time"].freeze #: [String, String]

    # Built-in types whose values have no shape sigfactory can name.
    SHAPELESS = {
      "ActiveRecord::Type::Json" => "a JSON column has no declared shape",
      "ActiveRecord::Type::Serialized" => "a serialized column holds whatever its coder loads",
      "ActiveModel::Type::Value" => "an attribute declared without a type holds any value"
    }.freeze #: Hash[String, String]

    # Wrappers that change how a value is stored, not what it is: the Ruby
    # types are the wrapped type's.
    WRAPPERS = [
      "ActiveModel::Attributes::Normalization::NormalizedValueType",
      "ActiveRecord::Normalization::NormalizedValueType",
      "ActiveRecord::Encryption::EncryptedAttributeType"
    ].freeze #: Array[String]

    ENUM_TYPE = "ActiveRecord::Enum::EnumType" #: String

    # An attribute the model declares with no column under it, as the
    # column it stands in for.
    Virtual = Data.define(
      :name, #: String
      :null #: bool
    )

    # The names RBS can spell as a keyword argument, as Signatures::KEYWORD
    # says; Reflect cannot load Signatures, which needs the rbs gem.
    KEYWORD = /\A[A-Za-z_][A-Za-z0-9_]*[?!]?\z/ #: Regexp

    DECLARED = {} #: Hash[String, ^(untyped) -> Hash[Symbol, untyped]]

    # The options of each enum call, by class and enum name. Rails keeps only
    # the mapping, and the method names depend on the options.
    # A class hashes by identity, so two classes of one name stay apart.
    ENUM_OPTIONS = {} #: Hash[untyped, Hash[String, Hash[Symbol, untyped]]]

    # The target of each delegate_missing_to call, by class. Rails keeps it
    # only inside the method_missing it writes.
    MISSING_TARGETS = {} #: Hash[untyped, String]

    # Records the target of every delegate_missing_to call made after it is
    # installed.
    module MissingRecorder
      # @rbs target: untyped
      # @rbs options: untyped
      #: (untyped, **untyped) -> untyped
      def delegate_missing_to(target, **options)
        MISSING_TARGETS[self] = target.to_s
        super
      end
    end

    # The module each scope's block makes, by class and scope name, nil for
    # a scope with no block. Rails keeps it only inside the method it
    # defines for the scope.
    SCOPE_EXTENSIONS = {} #: Hash[untyped, Hash[String, Module?]]

    # The file and line of each scope's body, by class and scope name, nil
    # for a body that is not a block. Rails keeps the body only inside the
    # method it defines, and the method's own place is Rails's file.
    SCOPE_BODIES = {} #: Hash[untyped, Hash[String, [String, Integer]?]]

    # Records the extension of every scope defined after it is installed,
    # built from the block as Rails builds it. A scope with no block is
    # recorded too, as it replaces a superclass's scope of the same name.
    module ScopeRecorder
      # @rbs name: untyped
      # @rbs body: untyped
      #: (untyped, untyped) ?{ (?) [self: Module] -> untyped } -> untyped
      def scope(name, body, &block)
        (SCOPE_EXTENSIONS[self] ||= {})[name.to_s] = block && Module.new(&block)
        file, line = body.is_a?(Proc) ? body.source_location : nil
        (SCOPE_BODIES[self] ||= {})[name.to_s] = file && line ? [file, line] : nil
        super
      end
    end

    # Records the options of every enum call made after it is installed.
    module EnumRecorder
      # @rbs name: untyped
      # @rbs values: untyped
      # @rbs options: untyped
      #: (untyped, ?untyped, **untyped) -> untyped
      def enum(name, values = nil, **options)
        recorded = values ? options : {} #: Hash[Symbol, untyped]
        (ENUM_OPTIONS[self] ||= {})[name.to_s] = recorded
        super
      end
    end

    # The modules Reflect itself prepends to record what Rails keeps no
    # record of. They are sigfactory's, not the app's or a library's, so no
    # list of the facts names them, and no signature an app gets does.
    RECORDERS = [EnumRecorder, ScopeRecorder, MissingRecorder].freeze #: Array[Module]

    # Reflects the app and writes the facts as JSON to the given path. The
    # request is a JSON file of the names to answer about, which sigfactory
    # reads from the app's own signature files, and of the classes and
    # modules the signatures the app reads declare, or null when sigfactory
    # did not read them: Reflect cannot read RBS.
    # @rbs path: String
    # @rbs request: String
    #: (String, String) -> void
    def self.write(path, request)
      root = File.realpath(Rails.root.to_s)
      roots = autoload_roots(root)
      views = view_roots(root)
      patterns = Inputs::FACTS + roots.map { "#{_1}/**/*.rb" } + views.map { "#{_1}/**/*" } + FactoryAttributes.patterns(root) + Inputs::SIGNATURES
      inputs = Inputs.read(root, patterns + required(root, patterns))
      ActiveRecord::Base.singleton_class.prepend(EnumRecorder)
      ActiveRecord::Base.singleton_class.prepend(ScopeRecorder)
      Module.prepend(MissingRecorder)
      config = File.join(root, "config/sigfactory.rb")
      load config if File.file?(config)
      evidence = nil #: DelegateEvidence?
      if Sigfactory.trace_delegates
        require_relative "delegate_evidence"
        evidence = DelegateEvidence.new
      end
      begin
        evidence&.start
        eager_load(root, roots)
      ensure
        evidence&.stop
      end

      asked = JSON.parse(File.read(request, encoding: "UTF-8"))
      # Before anything below looks a constant up: a lookup can load a
      # library, and which ones are looked up depends on what is declared,
      # which in turn depends on this answer.
      libraries = libraries(asked["libraries"])
      declared = asked.fetch("declared")&.to_set
      own = ActiveRecord::Base.descendants.select { own?(_1, root) }.sort_by(&:name)
      models, tableless = own.reject(&:abstract_class?).partition(&:table_exists?)
      # A library's model with a table in the app's database, such as
      # ActiveStorage::Attachment, gets the same signature as the app's, so
      # its query methods and the columns the app adds to its table are
      # found: less what the library's signature declares where one
      # declares it as a plain class, and around the methods the booted app
      # reports on it where no signature declares it.
      library = declared ? ActiveRecord::Base.descendants.select { library_model?(_1, root, declared) }.sort_by(&:name) : [] #: Array[untyped]
      own += library
      models += library
      reader = Namespaces.new(root, roots)
      namespaces = reader.read
      # A model stands on its nearest superclass that sigfactory reads or a
      # signature declares, such as ActionText::Record under a model the
      # app adds to Action Text.
      named = declared ? own + ActiveRecord::Base.descendants.select { _1.name && declared.include?(_1.name) } : own
      read = models.map { [_1, model(_1, root, named, models, roots.map { |dir| File.join(root, dir) })] }
      # Last, because naming what a model hands on defines the attribute
      # methods of both sides, which gives each an id_value alias that a
      # model in a fresh process does not have yet.
      read.each { |klass, fact| fact[:generated_methods] += missing_delegated(klass, fact[:untyped]) }
      # Last of all, because it defines the attribute methods of the
      # models it is asked about, as their first record would.
      answers = Answers.new(asked.fetch("answers")).read
      referenced = asked["referenced"] #: Array[Hash[String, untyped]]?
      # What the checked code names that the booted app does not answer yet.
      unresolved = (referenced || []).reject { reader.resolve(_1.fetch("path"), _1.fetch("nesting")) }
      patches = declared ? reader.patches(namespaces, declared) : [] #: Array[Hash[Symbol, untyped]]
      helpers = namespaces.select { _1[:self_type] == Namespaces::VIEW }.to_set { _1[:name] }
      view_classes = reader.views(helpers, namespaces.to_set { _1[:name] }, declared)
      compiled = templates(root, views)
      # The checker reads the templates only where the app turns them on,
      # and only then does a class a template alone names need a skeleton.
      named_in_templates = Sigfactory.check_templates ? compiled.flat_map { constant_paths(template_tree(_1[:code].to_s)) }.uniq : [] #: Array[String]
      own = namespaces.to_set { _1[:name] }
      # A class that answers any call through method_missing, as a faker
      # gem's generators do, is written as an untyped constant: a skeleton
      # of it would refuse every call that works. Its namespaces still get
      # skeletons, so RBS can spell the constant's name.
      resolved = declared ? named_in_templates.filter_map { reader.resolve(_1, []) }.uniq : [] #: Array[String]
      answering, typed = resolved.partition { answers_any?(_1) }
      untyped_constants = answering.reject { declared&.include?(_1) || own.include?(_1) }.sort
      enclosing = untyped_constants.flat_map { |name| parts = name.split("::"); (1...parts.size).map { parts.take(_1).join("::") } }
      # Devise's mappings and the like are made when the routes load, so the
      # app holds them by now.
      expansions = expansions(asked["typed_methods"], asked["expansions"])
      object = application_object
      facts = {
        sigfactory: 74,
        read_from: "app",
        ruby: Inputs::RUBY,
        rails: Rails.version,
        inputs: inputs.to_h,
        route_helpers: route_helpers,
        route_extensions: reader.route_extensions.sort,
        routes: routes(root),
        namespaces: namespaces,
        constants: reader.values,
        models: read.map(&:last),
        tableless: tableless.map { { name: _1.name, table: _1.table_name } },
        unloaded: unloaded(root, inputs),
        outside: declared && reader.outside(namespaces, declared, (referenced || []).filter_map { reader.resolve(_1.fetch("path"), _1.fetch("nesting")) } +
                                                                    patches.flat_map { [*_1[:includes], *_1[:extends]] } +
                                                                    view_classes.flat_map { _1[:helpers] } + value_classes(read.map(&:last)) +
                                                                    library.map { Namespaces::MODULE_NAME.bind_call(_1) } +
                                                                    typed + enclosing + expanded_classes(expansions) + [*object&.fetch(:superclass)]),
        referenced: referenced,
        indexed: indexed(reader, referenced || []),
        delegate_links: evidence&.links(models) || {},
        installations: installations(root, inputs),
        libraries: libraries,
        bodies: nil,
        typed_methods: nil,
        expansions: expansions,
        patches: patches,
        config_options: config_options,
        load_hooks: load_hooks,
        views: view_classes,
        controllers: controllers(root),
        templates: compiled,
        answers: answers,
        types_from_bodies: Sigfactory.types_from_bodies,
        check_templates: Sigfactory.check_templates,
        check_tests: Sigfactory.check_tests,
        check_db: Sigfactory.check_db,
        check_tasks: Sigfactory.check_tasks,
        check_scripts: Sigfactory.check_scripts,
        check_config: Sigfactory.check_config,
        spec_constants: Sigfactory.spec_constants,
        untyped_constants: untyped_constants,
        anonymous_concerns: anonymous_concerns(root, inputs),
        application_object: object
      }
      # After every other fact is read: asking an owner for a method can
      # load the owner, and the rest describes the app as it was booted.
      facts[:bodies] = bodies(asked["bodies"], root)
      facts[:typed_methods] = typed_methods(filled(asked["typed_methods"], expansions), root)
      # Last: it loads library code the boot did not, which may add to
      # Ruby's own classes, as rspec-expectations adds `should`.
      # A name the checked code writes can answer by now, as a library
      # file the reads above loaded defines it: it is described as the
      # boot's own. The rest may be defined by a test helper's require.
      late = unresolved.filter_map { reader.resolve(_1.fetch("path"), _1.fetch("nesting")) }.uniq
      if declared && !late.empty?
        outside = (_ = facts[:outside]) || [] #: Array[Hash[Symbol, untyped]]
        known = outside.to_set { _1.dig(:namespace, :name) }
        facts[:outside] = [*outside, *reader.outside([], declared, late).reject { known.include?(_1.dig(:namespace, :name)) }]
      end
      missing = unresolved.reject { reader.resolve(_1.fetch("path"), _1.fetch("nesting")) }
      facts[:test_libraries] = declared && test_libraries(asked["test_libraries"], reader, declared, (_ = facts[:outside]) || [], missing)
      facts[:rake_files] = declared && rake_files(asked["rake_files"], reader, declared, (_ = facts[:outside]) || [], missing)
      File.write(path, JSON.generate(facts))
    end

    # The gems that make up Rails. A file of one is never required for a
    # test helper: what Rails' test parts give comes from contracts, and
    # `rails/test_help` keeps the test database's schema on require.
    RAILS_GEMS = %w[
      rails railties activesupport activemodel activerecord actionpack actionview
      activejob actionmailer actioncable activestorage actiontext actionmailbox
    ].freeze #: Array[String]

    # A module function copies the method. Checking only its private
    # original misses a replacement on the module itself. The macros
    # must also be the ones the matcher class actually receives.
    # @rbs key: String
    # @rbs name: String
    #: (String, String) -> bool
    def self.matcher_receiver?(key, name)
      if key.start_with?("RSpec::Support::")
        support = Object.const_get("RSpec::Support::WithKeywordsWhenNeeded")
        copy = support.public_method(name)
        return copy.owner == support.singleton_class && copy.source_location == support.instance_method(name).source_location
      end

      matcher = Object.const_get("RSpec::Matchers::DSL::Matcher")
      return false unless matcher.public_method(:new).owner == Class

      if key.start_with?("RSpec::Matchers::DSL::Macros#")
        return matcher.method(name).owner == Object.const_get("RSpec::Matchers::DSL::Macros")
      end

      matcher.instance_method(name).owner == matcher
    rescue NameError
      false
    end

    # Each file the app's test helpers require by a literal name, as asked:
    # required when it is a lib file of a gem in the app's bundle, never a
    # file of the app and never one of Rails, with the modules asked about
    # that answer once it is, each with the first require that ran, and
    # described as an outside one less the ones read already. A module
    # the app's boot loaded answers with the first require too: the helper
    # would have loaded it, as Bundler.require does for a gem of the test
    # group. The classes and modules the checked code names, as missing
    # lists them, that answer only once a file is required are described
    # with it too, but are not modules for a spec group. A require that
    # raises or exits is kept with the class of the error, and nothing else.
    # The requires run in a child process that cannot reach a database:
    # any gem's file may connect when it loads, as Rails' own test helper
    # does, and nothing a require changes reaches the facts but the plain
    # names the child writes back.
    # @rbs asked: Hash[String, untyped]?
    # @rbs reader: Namespaces
    # @rbs declared: Set[String]
    # @rbs known: Array[Hash[Symbol, untyped]]
    # @rbs missing: Array[Hash[String, untyped]]
    #: (Hash[String, untyped]?, Namespaces, Set[String], Array[Hash[Symbol, untyped]], ?Array[Hash[String, untyped]]) -> Array[Hash[Symbol, untyped]]
    def self.test_libraries(asked, reader, declared, known, missing = [])
      return [] unless asked

      requires = asked.fetch("requires") #: Array[Hash[String, String]]
      return [] if requires.empty?
      none = [] #: Array[untyped]
      no_dependencies = {} #: Hash[String, Array[String]]
      unless Process.respond_to?(:fork)
        return requires.map { { feature: _1.fetch("feature"), helper: _1.fetch("helper"), gem: nil, skipped: "this Ruby cannot fork a process that keeps the database away", error: nil, modules: none, group_modules: none, group_bodies: none, group_dependencies: no_dependencies, outside: none, named: none, patch_bodies: none, patch_methods: none, patches: none } }
      end

      from, to = IO.pipe
      pid = fork do
        from.close
        found = begin
          refuse_databases
          helper_requires(requires, asked.fetch("modules"), reader, declared, known, missing, asked)
        rescue Exception => e # rubocop:disable Lint/RescueException
          requires.map { { feature: _1.fetch("feature"), helper: _1.fetch("helper"), gem: nil, skipped: nil, error: e.class.name, modules: none, group_modules: none, group_bodies: none, group_dependencies: no_dependencies, outside: none, named: none, patch_bodies: none, patch_methods: none, patches: none } }
        end
        to.write(JSON.generate(found))
        to.close
        exit!(0)
      end
      to.close
      text = from.read
      from.close
      Process.wait(pid)
      JSON.parse(text, symbolize_names: true)
    end

    # How the app's Rake files run, as asked: the feature that Rake's
    # command requires is required, where it is a lib file of a gem in the
    # app's bundle, and the modules Ruby's main object is extended with
    # from then on are kept, since Rake loads a Rake file with `load` and
    # its top level runs on main. Those modules, what they mix in, and the
    # classes and modules the checked code names that answer only once the
    # feature is loaded, such as Rake::Task, are described as outside ones
    # less the ones read already. As with the test libraries, the require
    # runs in a child process that cannot reach a database, and only plain
    # names come back.
    # @rbs asked: Hash[String, untyped]?
    # @rbs reader: Namespaces
    # @rbs declared: Set[String]
    # @rbs known: Array[Hash[Symbol, untyped]]
    # @rbs missing: Array[Hash[String, untyped]]
    #: (Hash[String, untyped]?, Namespaces, Set[String], Array[Hash[Symbol, untyped]], Array[Hash[String, untyped]]) -> Hash[Symbol, untyped]?
    def self.rake_files(asked, reader, declared, known, missing)
      return nil unless asked

      feature = asked.fetch("feature") #: String
      none = [] #: Array[untyped]
      empty = { gem: nil, skipped: nil, error: nil, extends: none, outside: none } #: Hash[Symbol, untyped]
      return empty.merge(skipped: "this Ruby cannot fork a process that keeps the database away") unless Process.respond_to?(:fork)

      from, to = IO.pipe
      pid = fork do
        from.close
        found = begin
          refuse_databases
          rake_load(feature, reader, declared, known, missing, empty)
        rescue Exception => e # rubocop:disable Lint/RescueException
          empty.merge(error: e.class.name)
        end
        to.write(JSON.generate(found))
        to.close
        exit!(0)
      end
      to.close
      text = from.read
      from.close
      Process.wait(pid)
      JSON.parse(text, symbolize_names: true)
    end

    # What the child writes back for rake_files.
    # @rbs feature: String
    # @rbs reader: Namespaces
    # @rbs declared: Set[String]
    # @rbs known: Array[Hash[Symbol, untyped]]
    # @rbs missing: Array[Hash[String, untyped]]
    # @rbs empty: Hash[Symbol, untyped]
    #: (String, Namespaces, Set[String], Array[Hash[Symbol, untyped]], Array[Hash[String, untyped]], Hash[Symbol, untyped]) -> Hash[Symbol, untyped]
    def self.rake_load(feature, reader, declared, known, missing, empty)
      spec = Gem.loaded_specs.each_value.find { |gem| gem.full_require_paths.any? { File.file?(File.join(_1, "#{feature}.rb")) } }
      return empty.merge(skipped: "it is no lib file of a gem in the app's bundle") unless spec

      begin
        require feature
      rescue DatabaseRefused, ActiveRecord::ConnectionNotEstablished
        return empty.merge(gem: spec.name, skipped: "it touched the database on require")
      rescue ScriptError, StandardError, SystemExit => e
        return empty.merge(gem: spec.name, error: e.class.name)
      end
      extends = reader.extended(TOPLEVEL_BINDING.receiver)
      booted = known.to_set { _1.dig(:namespace, :name) }
      answered = missing.filter_map { reader.resolve(_1.fetch("path"), _1.fetch("nesting")) }.uniq
      outside = reader.outside([], declared, extends + answered).reject { booted.include?(_1.dig(:namespace, :name)) }
      empty.merge(gem: spec.name, extends: extends, outside: outside)
    end

    # A library can define a module without enabling its feature. Read
    # the filters as data so no example group or application hook runs.
    # @rbs entries: untyped
    # @rbs name: String
    # @rbs type: String
    #: (untyped, String, String) -> bool
    def self.registered_group?(entries, name, type)
      return false unless entries.is_a?(Array)

      entries.any? do |mod, filters|
        mod.is_a?(Module) && Namespaces::MODULE_NAME.bind_call(mod) == name && filters == { type: type.to_sym }
      end
    end

    # Compare literal directory names and choices only. Never run a
    # regular expression from the application.
    # @rbs expected: Hash[String, String]
    #: (Hash[String, String]) -> bool
    def self.group_folders?(expected)
      mappings = Object.const_get("RSpec::Rails::DIRECTORY_MAPPINGS")
      return false unless mappings.is_a?(Hash)

      found = {} #: Hash[String, String]
      mappings.each do |type, parts|
        return false unless type.is_a?(Symbol) && parts.is_a?(Array) && parts.size == 2 && parts.first == "spec"

        path = parts.last
        return false unless path.is_a?(String) && path.match?(/\A(?:\w+|\(\w+(?:\|\w+)+\))\z/)

        path.delete("()").split("|").each { |folder| found[folder] ||= type.to_s }
      end
      expected.all? { |folder, type| found[folder] == type }
    rescue NameError
      false
    end

    # Raised where a require in the child reaches for a database.
    class DatabaseRefused < StandardError; end

    # Leaves the child no database: the pools it took over from the boot are
    # dropped without closing what the parent holds, and a new connection,
    # through the pools or by establish_connection, raises.
    #: () -> void
    def self.refuse_databases
      return unless defined?(ActiveRecord::Base)

      handler = ActiveRecord::Base.connection_handler
      handler.connection_pool_list.each(&:discard!)
      ActiveRecord::Base.connection_handler = ActiveRecord::ConnectionAdapters::ConnectionHandler.new
      refuse = Module.new do
        define_method(:establish_connection) { |*, **| Kernel.raise DatabaseRefused, "touched the database on require" }
        define_method(:connection_pool) { Kernel.raise DatabaseRefused, "touched the database on require" }
      end
      ActiveRecord::Base.singleton_class.prepend(refuse)
    end

    # What the child writes back: each asked file, required where it may
    # be, with the modules that answer from then on.
    # @rbs requires: Array[Hash[String, String]]
    # @rbs modules: Array[String]
    # @rbs reader: Namespaces
    # @rbs declared: Set[String]
    # @rbs known: Array[Hash[Symbol, untyped]]
    # @rbs asked: Hash[String, untyped]
    # @rbs missing: Array[Hash[String, untyped]]
    #: (Array[Hash[String, String]], Array[String], Namespaces, Set[String], Array[Hash[Symbol, untyped]], Array[Hash[String, untyped]], Hash[String, untyped]) -> Array[Hash[Symbol, untyped]]
    def self.helper_requires(requires, modules, reader, declared, known, missing, asked)
      booted = known.to_set { _1.dig(:namespace, :name) }
      seen = booted.dup
      given = [] #: Array[String]
      named = [] #: Array[String]
      mixed = reader.mixed(declared)
      # @type var libraries: Array[Hash[Symbol, untyped]]
      libraries = requires.map do |wanted|
        feature = wanted.fetch("feature")
        entry = { feature: feature, helper: wanted.fetch("helper"), gem: nil, skipped: nil, error: nil, modules: [], group_modules: [], group_bodies: [], group_dependencies: {}, outside: [], named: [], patch_bodies: [], patch_methods: [], patches: [] } #: Hash[Symbol, untyped]
        spec = Gem.loaded_specs.each_value.find { |gem| gem.full_require_paths.any? { File.file?(File.join(_1, "#{feature}.rb")) } }
        next entry.merge(skipped: "it is no lib file of a gem in the app's bundle") unless spec
        next entry.merge(gem: spec.name, skipped: "it is a file of a Rails component, whose test parts come from contracts, not from a require") if RAILS_GEMS.include?(spec.name)

        begin
          require feature
        rescue DatabaseRefused, ActiveRecord::ConnectionNotEstablished
          next entry.merge(gem: spec.name, skipped: "it touched the database on require")
        rescue ScriptError, StandardError, SystemExit => e
          next entry.merge(gem: spec.name, error: e.class.name)
        end
        # What the require mixed into a class or module that a signature
        # declares and that was there before it, as Mocha's test helper
        # mixes its stubs into Object: true in the test process only.
        now = reader.mixed(declared)
        patches = now.filter_map { |name, found| (before = mixed[name]) && (added = found - before).any? ? reader.patch_of(name, declared, added) : nil }
        mixed = now
        answering = modules.select { reader.holds?(_1) } - given
        if feature == "rspec/core/mocking_adapters/rspec" && !reader.rspec_mocks?
          next entry.merge(gem: spec.name, skipped: "the adapter does not include the mock methods")
        end
        given.concat(answering)
        # Group modules are conditional. Keep them out of the list of
        # modules that every group receives, even when boot loaded them.
        groups = [] #: Array[String]
        if feature == "rspec/rails" && spec.name == "rspec-rails"
          names = asked.fetch("groups") #: Hash[String, String]
          shared = asked.fetch("shared") #: Array[String]
          config = Object.const_get("RSpec").instance_variable_get(:@configuration)
          entries = config&.instance_variable_get(:@include_modules)&.instance_variable_get(:@items_and_filters)
          groups = shared.select { reader.holds?(_1) } + names.filter_map do |type, name|
            name if reader.holds?(name) && registered_group?(entries, name, type)
          end
          entry[:group_modules] = groups
          answers = bodies(asked.fetch("group_bodies"), Dir.pwd) || []
          # The directory table is a constant, outside the reviewed
          # inference method. A different table can change the first match.
          unless group_folders?(asked.fetch("folders"))
            answers.each do |answer|
              next unless answer[:key].include?("infer_spec_type_from_file_location!")

              answer.merge!(state: "unsettled", detail: "the spec directory mappings differ")
            end
          end
          # The library can refer to the assertion module by a second constant.
          # The adapter installs only names the assertion object answers.
          # Do not include it in an invented group here: that would run hooks.
          delegates = asked.fetch("delegates") #: Array[Hash[String, untyped]]
          delegates.each do |rule|
            sources = rule.fetch("sources") #: Array[String]
            next unless sources.all? do |source|
              owner, _, name = source.partition("#")
              target = Object.const_get(owner)
              Module === target && Module.instance_method(:public_method_defined?).bind_call(target, name)
            rescue NameError, LoadError
              false
            end

            answers.concat(bodies(rule.fetch("bodies"), Dir.pwd) || [])
          end
          entry[:group_bodies] = answers.uniq
          dependencies = groups.to_h { [_1, reader.concern_dependencies(_1)] }.reject { _2.empty? }
          entry[:group_dependencies] = dependencies
        end
        # The helper, not the app boot, may first load the matcher DSL.
        # A replacement on the receiver can hide even an unchanged DSL.
        if answering.include?("RSpec::Matchers")
          owner = Object.const_get("RSpec::Matchers")
          answers = bodies(asked.fetch("matcher_bodies"), Dir.pwd) || []
          answers.each do |answer|
            name = answer.fetch(:key).split(/[.#]/).last.to_s.split("@").first.to_s
            key = answer.fetch(:key)
            if key.start_with?("RSpec::Matchers::DSL::", "RSpec::Support::")
              next if matcher_receiver?(key, name)

              answer.merge!(state: "displaced", detail: "the matcher uses a different method")
              next
            end
            held = owner.respond_to?(name) ? owner.method(name) : nil #: Method?
            # The public alias wrapper forwards straight to the DSL.
            if name == "alias_matcher" && held && held.owner == owner.singleton_class
              held = held.super_method
            end
            next if defined?(::RSpec::Matchers::DSL) && held&.owner == Object.const_get("RSpec::Matchers::DSL")

            answer.merge!(state: "displaced", detail: "the matcher module does not answer with the DSL")
          end
          entry[:group_bodies] = [*entry[:group_bodies], *answers]
        end
        depended = (entry[:group_dependencies].values.flatten - groups).uniq #: Array[String]
        described = reader.outside([], declared, answering + groups + depended).reject { seen.include?(_1.dig(:namespace, :name)) }
        seen.merge(described.map { _1.dig(:namespace, :name) })
        answered = missing.filter_map { reader.resolve(_1.fetch("path"), _1.fetch("nesting")) }.uniq - named
        answered |= patches.flat_map { _1[:includes] + _1[:extends] + _1[:prepends] } - named
        named.concat(answered)
        # A name may also be a module asked about, which the rows of the
        # modules describe only where a spec group can include it.
        found = reader.outside([], declared, answered).reject { booted.include?(_1.dig(:namespace, :name)) }
        entry.merge(gem: spec.name, modules: answering, outside: described, named: found, patches: patches)
      end
      # A later helper can replace a method the first one supplied.
      # Ask only after the last require, and only about new patch modules.
      rules = asked.fetch("patches") #: Array[Hash[String, untyped]]
      libraries.each do |library|
        patches = library.fetch(:patches) #: Array[Hash[Symbol, untyped]]
        names = patches.flat_map { _1[:includes] + _1[:extends] + _1[:prepends] }.to_set
        members = rules.select { names.include?(_1.fetch("owner")) && !booted.include?(_1.fetch("owner")) }
        next if members.empty?

        library[:patch_bodies] = bodies(members.flat_map { _1.fetch("bodies") }.uniq, Dir.pwd) || []
        library[:patch_methods] = typed_methods(members, Dir.pwd) || []
      end
      libraries
    end

    # The forms a value of an expansion has to fit: a scope and a singular
    # go into a method's name, and a model and a listed class are class
    # names, as is an application.
    EXPANSION_FORMS = {
      "scope" => /\A[a-z_]\w*\z/, "model" => /\A[A-Z]\w*(?:::[A-Z]\w*)*\z/,
      "listed" => /\A[A-Z]\w*(?:::[A-Z]\w*)*\z/, "singular" => /\A[a-z_]\w*\z/,
      "application" => /\A[A-Z]\w*(?:::[A-Z]\w*)*\z/, "accessor" => /\A[a-z_]\w*\z/,
      "names" => /\A(?::[a-z_]\w*|"[a-z_]\w*")(?: \| (?::[a-z_]\w*|"[a-z_]\w*"))*\z/,
      "statement" => /\A[a-z_]\w*[?!]?\z/, "strategy" => /\A[a-z_]\w*\z/, "definition" => /\A[A-Z]\w*(?:::[A-Z]\w*)*\z/, "table" => /\A[A-Z]\w*(?:::[A-Z]\w*)*\z/
    }.freeze #: Hash[String, Regexp]

    # The keys each value of an expansion fills, which a template of it
    # may name.
    EXPANSION_FILLS = {
      "devise_mappings" => %w[model scope],
      "delegated_types" => %w[listed model singular],
      "models" => %w[model],
      "sqlite_models" => %w[model],

      "configured_application" => %w[application],
      "rails_application" => %w[application],
      "fixture_sets" => %w[accessor model names],
      "unsettled_fixture_sets" => %w[accessor],
      "factory_attributes" => %w[accessor],
      "factory_saved" => %w[model names strategy],
      "factory_saved_traited" => %w[model names strategy],
      "factory_unsaved" => %w[model names strategy],
      "factory_unsaved_traited" => %w[model names strategy],
      "factory_called_back" => %w[model names strategy],
      "factory_called_back_traited" => %w[model names strategy],
      "migration_statements" => %w[statement],
      "migration_tables" => %w[definition table],
      "plain_renders" => [] #: Array[String]
    }.freeze #: Hash[String, Array[String]]

    # The keys the first overload of a controller's render takes, as the
    # controller renders contract writes them, and the template it names
    # first.
    RENDER_KEYS = %w[action template partial plain html inline body status layout formats content_type locals location].freeze #: Array[String]

    # The values a template of a shipped contract is filled with, by the
    # name the template gives (its `expands`), each read from the booted
    # app as the scope and the model it fills. A library that defines
    # methods for each value at boot keeps the values here, and the
    # template's names are the ones it made for them.
    EXPANSIONS = {
      # Devise defines current_<scope> and its other helpers for each
      # mapping that devise_for made; the mapping's class is the user it
      # signs in. Devise.mappings is keyed by the scope.
      "devise_mappings" => lambda do
        next [] unless Object.const_defined?(:Devise)

        devise = Object.const_get(:Devise) #: untyped
        next [] unless devise.respond_to?(:mappings)

        devise.mappings.values.map { { "scope" => _1.name.to_s, "model" => _1.class_name.to_s } }
      end,
      # Active Record's delegated_type defines <singular>? and <singular>
      # on the model for each class its list names, and keeps the list in
      # the class method <role>_types, which it defines on the model
      # itself. The singular is the name Active Record makes of the class.
      "delegated_types" => lambda do
        next [] unless defined?(ActiveRecord::Base)

        ActiveRecord::Base.descendants.select(&:name).sort_by(&:name).flat_map do |model|
          model.reflect_on_all_associations(:belongs_to).select(&:polymorphic?).flat_map do |reflection|
            reader = :"#{reflection.name}_types"
            next [] unless model.singleton_methods(false).include?(reader)

            listed = model.public_send(reader) #: untyped
            next [] unless listed.is_a?(Array)

            listed.map { |type| { "model" => model.name, "listed" => type.to_s, "singular" => type.to_s.tableize.tr("/", "_").singularize } }
          end
        end
      end,
      # Active Record makes a relation class and an association proxy
      # class for each model, which answer the query methods with the
      # defs of the modules Relation includes: a template owner such as
      # `%{model}::ActiveRecord_Relation` is one of those classes. Only a
      # model with a table gets a signature of its own; a model of a
      # library whose load failed, such as Active Storage's without its
      # configuration, would load again when its name is looked up.
      "models" => lambda do
        next [] unless defined?(ActiveRecord::Base)

        ActiveRecord::Base.descendants.select { tabled?(_1) }.filter_map { Module.instance_method(:name).bind_call(_1) }.sort.map { { "model" => _1 } }
      end,
      # The same models, where the count of rows a statement changed is
      # SQLite3's adapter's own (Counted).
      "sqlite_models" => lambda do
        none = [] #: Array[Hash[String, String]]
        Counted.sqlite? ? EXPANSIONS.fetch("models").call : none
      end,
      # Rails.application keeps the one instance of the app's own subclass
      # of Rails::Application, made by the time the app has booted. An
      # object with methods of its own, as `class << Rails.application`
      # gives it, answers more than its class says: its value is then the
      # name Signatures gives the object's singleton class
      # (application_object).
      "rails_application" => lambda do
        next [] unless Object.const_defined?(:Rails)

        rails = Object.const_get(:Rails) #: untyped
        application = rails.respond_to?(:application) ? rails.application : nil
        next [] if application.nil?

        name = Module.instance_method(:name).bind_call(application.class)
        next [] unless name

        [{ "application" => application_object ? APPLICATION_OBJECT : name }]
      end,
      # The block runs on the actual receiver. A replacement of either
      # call, even on just the one object, can change that receiver.
      "configured_application" => lambda do
        next [] unless Sigfactory.check_config && defined?(Rails::Railtie)

        app = Rails.application
        next [] unless app
        # The signature lives on the named class. An object with its own
        # methods can inherit it only if both lookups agree with Rails.
        base = Object.instance_method(:class).bind_call(app)
        configure = Rails::Railtie.instance_method(:configure).bind(app)
        evaluate = BasicObject.instance_method(:instance_eval).bind(app)
        next [] unless base.public_instance_method(:configure).bind(app) == configure
        next [] unless base.instance_method(:instance_eval).bind(app) == evaluate
        next [] unless Object.instance_method(:public_method).bind_call(app, :configure) == configure
        next [] unless Object.instance_method(:method).bind_call(app, :instance_eval) == evaluate

        name = Module.instance_method(:name).bind_call(base)
        name ? [{ "application" => name }] : [] #: Array[Hash[String, String]]
      rescue NameError, TypeError
        [] #: Array[Hash[String, String]]
      end,
      # `fixtures :all` names a set for each YAML file under the paths of
      # ActiveSupport::TestCase, which rails/test_help.rb starts with
      # test/fixtures, and a test reads a set by the name with `/` made
      # `_` (FixtureSets.read).
      "fixture_sets" => -> { FixtureSets.read(Rails.root.to_s).select { _1.key?("names") } },
      "unsettled_fixture_sets" => -> { FixtureSets.read(Rails.root.to_s).reject { _1.key?("names") } },
      # FactoryBot's definition proxy answers any name it does not define
      # (FactoryAttributes).
      "factory_attributes" => -> { FactoryAttributes.read(File.realpath(Rails.root.to_s)) },
      # What FactoryBot's strategy methods give for each factory
      # (FactoryStrategies).
      "factory_saved" => -> { FactoryStrategies.read("factory_saved") },
      "factory_saved_traited" => -> { FactoryStrategies.read("factory_saved_traited") },
      "factory_unsaved" => -> { FactoryStrategies.read("factory_unsaved") },
      "factory_unsaved_traited" => -> { FactoryStrategies.read("factory_unsaved_traited") },
      "factory_called_back" => -> { FactoryStrategies.read("factory_called_back") },
      "factory_called_back_traited" => -> { FactoryStrategies.read("factory_called_back_traited") },
      # A migration answers each public method of its connection through
      # method_missing, and create_table and change_table yield what that
      # connection makes (Migrations).
      "migration_statements" => -> { Migrations.statements },
      "migration_tables" => -> { Migrations.tables },
      # A controller's render hands its options to the renderer of each
      # key it holds that ActionController.add_renderer added
      # (Renderers#_render_to_body_with_renderer). The controller renders
      # contract types the render whose keys are RENDER_KEYS, so it holds
      # where no renderer is added under one of them. The base classes are
      # named first, since a gem adds its renderer in their load hooks.
      # A render of a template gives what the template's compiled method
      # ends with, made a String where it is Action View's buffer
      # (Template#render), so it holds also where every template a render
      # can reach ends with the buffer (PlainTemplates).
      # The value is a gate: one empty value where it holds, none where it
      # does not.
      "plain_renders" => lambda do
        next [] unless Object.const_defined?(:ActionController)

        controller = Object.const_get(:ActionController) #: untyped
        next [] unless controller.const_defined?(:Renderers)

        %i[Base API].each { controller.const_get(_1) if controller.const_defined?(_1) }
        added = controller.const_get(:Renderers).const_get(:RENDERERS).map(&:to_s) #: Array[String]
        (added & RENDER_KEYS).empty? && PlainTemplates.hold? ? [{}] : [] #: Array[Hash[String, String]]
      rescue NameError
        [] #: Array[Hash[String, String]]
      end
    }.freeze #: Hash[String, ^() -> Array[Hash[String, String]]]

    # Whether a model is a concrete class with a table in the app's
    # database. A model whose table cannot be asked about has none.
    # @rbs klass: untyped
    #: (untyped) -> bool
    def self.tabled?(klass)
      !klass.abstract_class? && klass.table_exists?
    rescue StandardError
      false
    end

    # Whether every template a controller's render can reach ends its
    # compiled method with Action View's buffer, which Template#render
    # makes a String: each file under each view path of every controller
    # class the app holds has a handler of Action View's own that ends
    # with the buffer (ERB, Builder, Raw), and its compiled Ruby holds no
    # `return` outside a def or a lambda, which would end the method with
    # another value, and no write of the buffer or of a variable by a name
    # it does not spell. A view path that is no folder of files holds
    # templates nobody can list, so it does not hold there.
    module PlainTemplates
      # The handlers whose compiled method ends with the buffer, by the
      # extension Action View registers each under.
      HANDLERS = { "erb" => "ERB", "builder" => "Builder", "raw" => "Raw" }.freeze #: Hash[String, String]
      # Calls that may write the buffer, or run code the text does not
      # spell, so a template that names one is not read as ending with it.
      UNSPELLED = %w[output_buffer= instance_variable_set eval instance_eval instance_exec class_eval module_eval binding send public_send __send__ define_method].freeze #: Array[String]

      #: () -> bool
      def self.hold?
        return false unless defined?(ActionView::Template) && defined?(ActionView::Resolver::PathParser) && defined?(ActionView::FileSystemResolver)

        parser = ActionView::Resolver::PathParser.new
        base = Object.const_get(:ActionController).const_get(:Base) #: untyped
        resolver_class = Object.const_get(:ActionView).const_get(:FileSystemResolver) #: untyped
        controllers = [base, *base.descendants] #: Array[untyped]
        resolvers = controllers.flat_map { _1.view_paths.to_a }.uniq
        resolvers.all? do |resolver|
          next false unless resolver.is_a?(resolver_class)

          root = resolver.path.to_s
          Dir.glob("**/*", base: root).all? do |inside|
            file = File.join(root, inside)
            next true unless File.file?(file)

            parsed = parser.parse(inside)
            handler_name = parsed.details.handler
            handler_name.nil? || plain?(file, parsed, handler_name)
          end
        end
      rescue StandardError, ScriptError
        false
      end

      # @rbs file: String
      # @rbs parsed: untyped
      # @rbs handler_name: Symbol
      #: (String, untyped, Symbol) -> bool
      def self.plain?(file, parsed, handler_name)
        owner = HANDLERS[handler_name.to_s] or return false
        handler = ActionView::Template.handler_for_extension(handler_name)
        handlers = Object.const_get(:ActionView).const_get(:Template).const_get(:Handlers) #: untyped
        return false unless handler.instance_of?(handlers.const_get(owner))
        # ERB compiles through the engine its class attribute names.
        return false if owner == "ERB" && !handler.class.erb_implementation.equal?(handlers.const_get(:ERB).const_get(:Erubi))

        source = File.binread(file).force_encoding(Encoding::UTF_8)
        return false unless source.valid_encoding?

        template = ActionView::Template.new(source.dup, file, handler, locals: [], format: parsed.details.format, variant: parsed.details.variant, virtual_path: parsed.path.virtual)
        # The compiled Ruby is the body of a method (Template#compile), so
        # it is read as one: a `yield` there is no error.
        tree = Ripper.sexp("def __template\n#{handler.call(template, source.dup)}\nend")
        body = tree&.dig(1, 0, 3)
        !body.nil? && ends_with_buffer?(body)
      end

      # Whether a Ripper tree holds none of what may end the method with
      # another value. A def and a lambda are methods and blocks of their
      # own, where a `return` ends only them.
      # @rbs node: untyped
      #: (untyped) -> bool
      def self.ends_with_buffer?(node)
        return true unless node.is_a?(Array)

        case node.first
        when :def, :defs, :lambda then return true
        when :return, :return0 then return false
        when :var_field
          target = node[1]
          return false if target.is_a?(Array) && ((target.first == :@ivar && target[1] == "@output_buffer") || (target.first == :@ident && target[1] == "output_buffer"))
        when :field
          name = node[3]
          return false if name.is_a?(Array) && name[1] == "output_buffer"
        when :@ident
          return false if UNSPELLED.include?(node[1])
        end
        node.all? { ends_with_buffer?(_1) }
      end
    end

    # The fixture sets of an app, as `fixtures :all` names them, each with
    # the name a test reads it by and, where the text settles them, its
    # model and the names of its fixtures. It reads each file as text and
    # never as YAML or ERB: a fixture file may run the app's code.
    module FixtureSets
      # A fixture's name in the forms a test passes it, `:one` and "one".
      NAME = /\A[a-z_]\w*\z/ #: Regexp

      # Each set under the root's test/fixtures, sorted by its name. A set
      # with its model and names fills "fixture_sets"; one that the text
      # does not settle fills "unsettled_fixture_sets" with its name alone,
      # so its reader is still declared, untyped.
      # @rbs root: String
      #: (String) -> Array[Hash[String, String]]
      def self.read(root)
        folder = File.join(root, "test", "fixtures")
        return [] unless File.directory?(folder)

        Dir.glob("{**,*}/*.yml", base: folder).uniq.sort.filter_map do |file|
          # rails/test_help.rb makes test/fixtures/files the folder of
          # file fixtures, which `fixtures :all` leaves out.
          next if file.start_with?("files/")

          set = file.delete_suffix(".yml")
          accessor = set.tr("/", "_")
          next unless accessor.match?(NAME)

          # FixtureSet reads a folder of the set's name too.
          own = File.directory?(File.join(folder, set)) ? nil : names(File.read(File.join(folder, file), encoding: "UTF-8"))
          model = own && model(set)
          next { "accessor" => accessor } unless own && model && !own.empty?

          { "accessor" => accessor, "model" => model, "names" => own.flat_map { [":#{_1}", "\"#{_1}\""] }.join(" | ") }
        end
      end

      # The names of a fixture file's fixtures, nil where the text does not
      # settle them: ERB that writes at the start of a line can make a key,
      # a key may be in no form a test can name, and `_fixture` can name
      # the class or fixtures to ignore. A line that is one ERB tag that
      # writes nothing, as `<% digest = ... %>`, makes no key. A key under
      # an ERB condition may not be there, and reading it then raises,
      # which is no other type. DEFAULTS is never a fixture.
      # @rbs text: String
      #: (String) -> Array[String]?
      def self.names(text)
        keys = [] #: Array[String]
        text.each_line do |line|
          next if line.match?(/\A\s*(#|\z)/) || line.start_with?(" ", "\t") || line.match?(/\A<%(?![=%])[^%]*%>\s*\z/)
          return nil if line.start_with?("<%", "-", "?", "{", "[", "&", "*", "!", "%", "'", "\"")

          key = line[/\A([^:\s]+):(?:\s|\z)/, 1] or return nil
          return nil if key == "_fixture"
          next if key == "DEFAULTS"
          return nil unless key.match?(NAME)
          # YAML reads some words as no String, as `yes` and `null`, and
          # the fixture then has another name.
          return nil unless YAML.safe_load("#{key}: 0").keys == [key]

          keys << key
        end
        keys.uniq
      end

      # The class Active Record gives the set when the file names none:
      # its name, singular where the tables are plural, when that is a
      # model. Fixture#find raises for a set with no model.
      # @rbs set: String
      #: (String) -> String?
      def self.model(set)
        base = ActiveRecord::Base #: untyped
        text = set #: untyped
        name = base.pluralize_table_names ? text.singularize.camelize : text.camelize #: String
        typed = name #: untyped
        found = typed.safe_constantize #: untyped
        found.is_a?(Class) && found < base && found.name == name ? name : nil
      end
    end

    # Whether the count of rows that update_all and delete_all give is
    # SQLite3's adapter's own. A model may run on any database
    # configuration of any environment (connected_to), and on the one its
    # own class names, so the class of its connection is settled only
    # where all of them name SQLite3's adapter class itself, not a
    # subclass a gem makes. That class must also answer each method a
    # statement goes through with the module the shipped contract read,
    # since a module the app or a gem prepends could give another count.
    # The configurations are read as the app gives them; none is
    # connected to.
    module Counted
      ADAPTER = "ActiveRecord::ConnectionAdapters::SQLite3Adapter" #: String
      # Each method on the way, with the module that answers it in
      # Active Record: update and delete are the ones the query cache
      # writes on the abstract adapter.
      OWNERS = {
        update: "ActiveRecord::ConnectionAdapters::AbstractAdapter", delete: "ActiveRecord::ConnectionAdapters::AbstractAdapter",
        exec_update: "ActiveRecord::ConnectionAdapters::DatabaseStatements", exec_delete: "ActiveRecord::ConnectionAdapters::DatabaseStatements",
        internal_execute: "ActiveRecord::ConnectionAdapters::DatabaseStatements", raw_execute: "ActiveRecord::ConnectionAdapters::DatabaseStatements",
        log: "ActiveRecord::ConnectionAdapters::AbstractAdapter", with_raw_connection: "ActiveRecord::ConnectionAdapters::AbstractAdapter",
        perform_query: "ActiveRecord::ConnectionAdapters::SQLite3::DatabaseStatements",
        affected_rows: "ActiveRecord::ConnectionAdapters::SQLite3::DatabaseStatements"
      }.freeze #: Hash[Symbol, String]

      #: () -> bool
      def self.sqlite?
        base = Object.const_get("ActiveRecord::Base") #: untyped
        configured = base.configurations.configurations.map(&:adapter_class)
        own = base.descendants.select { Reflect.tabled?(_1) }.map { _1.connection_db_config.adapter_class }
        adapters = (configured + own).uniq
        adapter = adapters.first #: untyped
        return false unless adapters.one? && adapter.is_a?(Class) && Module.instance_method(:name).bind_call(adapter) == ADAPTER

        OWNERS.all? do |name, owner|
          adapter.method_defined?(name) || adapter.private_method_defined?(name) or next false
          Module.instance_method(:name).bind_call(adapter.instance_method(name).owner) == owner
        end
      rescue StandardError, ScriptError
        false
      end
    end

    # What a migration's connection is, where the booted app settles it.
    # A migration answers a name it does not define through method_missing,
    # which sends it to the execution strategy, and Rails's own strategy
    # (Migration::DefaultStrategy) sends it to the connection of the
    # database being migrated. That can be any database configuration of
    # any environment, so the connection's class is settled only where
    # every configuration names one adapter class, and the strategy is
    # Rails's own: elsewhere both lists are empty. The configurations are
    # read as the app gives them; none is connected to.
    module Migrations
      # The modules of Active Record whose create_table_definition and
      # update_table_definition the shipped contract read: the abstract
      # adapter's and each adapter's own. An adapter whose methods another
      # module answers, as one a gem ships, makes tables no one read, and
      # its tables are not settled.
      TABLE_MAKERS = %w[
        ActiveRecord::ConnectionAdapters::SchemaStatements ActiveRecord::ConnectionAdapters::SQLite3::SchemaStatements
        ActiveRecord::ConnectionAdapters::PostgreSQL::SchemaStatements ActiveRecord::ConnectionAdapters::MySQL::SchemaStatements
      ].freeze #: Array[String]

      # Each public method of the adapter that ActiveRecord::Migration
      # does not hold itself, as the value of "migration_statements".
      #: () -> Array[Hash[String, String]]
      def self.statements
        adapter = self.adapter or return []

        migration = Object.const_get("ActiveRecord::Migration") #: untyped
        names = adapter.public_instance_methods.reject { migration.method_defined?(_1) || migration.private_method_defined?(_1) }
        names.map(&:to_s).sort.map { { "statement" => _1 } }
      end

      # The classes of what the adapter's create_table and change_table
      # yield, as the value of "migration_tables": the adapter makes them
      # in create_table_definition and update_table_definition, which only
      # build the object, so they are called on an adapter that was never
      # connected.
      #: () -> Array[Hash[String, String]]
      def self.tables
        adapter = self.adapter or return []
        return [] unless %i[create_table_definition update_table_definition].all? { TABLE_MAKERS.include?(Module.instance_method(:name).bind_call(adapter.instance_method(_1).owner)) }

        unconnected = adapter.allocate #: untyped
        definition = Module.instance_method(:name).bind_call(unconnected.__send__(:create_table_definition, "sigfactory").class)
        table = Module.instance_method(:name).bind_call(unconnected.__send__(:update_table_definition, "sigfactory", nil).class)
        definition && table ? [{ "definition" => definition, "table" => table }] : []
      rescue StandardError, ScriptError
        []
      end

      # The one adapter class of every database configuration, nil where
      # there are several or none, where the strategy a migration runs with
      # is another, or where the adapter picks another compatibility
      # behavior.
      #: () -> Class?
      def self.adapter
        return nil unless defined?(ActiveRecord::Migration::DefaultStrategy)

        base = Object.const_get("ActiveRecord::Base") #: untyped
        adapters = base.configurations.configurations.map(&:adapter_class).uniq
        adapter = adapters.first #: untyped
        return nil unless adapters.one? && adapter.is_a?(Class)

        # A migration runs with the adapter's own strategy where the
        # adapter names one, and with Active Record's otherwise.
        active_record = Object.const_get(:ActiveRecord) #: untyped
        held = adapter #: untyped
        own = held.respond_to?(:migration_strategy) ? held.migration_strategy : nil
        return nil unless (own || active_record.migration_strategy).equal?(Object.const_get("ActiveRecord::Migration::DefaultStrategy"))
        return nil unless plain_behavior?(adapter)

        adapter
      rescue StandardError, ScriptError
        nil
      end

      # Whether the adapter picks Active Record's own compatibility
      # behavior for Migration::Current and each Compatibility class, whose
      # method_missing hands every name back to the migration. A behavior
      # of an adapter's own answers some names itself first. An adapter
      # with no compatibility_behavior_for picks none.
      # @rbs adapter: untyped
      #: (untyped) -> bool
      def self.plain_behavior?(adapter)
        return true unless adapter.method_defined?(:compatibility_behavior_for)

        behavior = Object.const_get("ActiveRecord::Migration::CompatibilityBehavior")
        compatibility = Object.const_get("ActiveRecord::Migration::Compatibility") #: untyped
        classes = [Object.const_get("ActiveRecord::Migration::Current"), *compatibility.version_classes]
        unconnected = adapter.allocate #: untyped
        classes.all? { unconnected.compatibility_behavior_for(_1).equal?(behavior) }
      end
    end

    # The names a FactoryBot definition file may call on the definition
    # proxy, which answers each name it does not define in method_missing.
    # It reads each file as text and never loads it: loading would run the
    # app's test code. Every name a file calls with no receiver counts,
    # wherever the call is, so the list can be wider than the calls that
    # reach the proxy, and a wider list is still true of the proxy: it
    # answers any name. A name the proxy answers with a def, its own or an
    # ancestor's as the booted app holds it, is left out.
    # What FactoryBot's strategy methods give for each factory the booted
    # app defines, by the strategy's name. The build of a factory is
    # `instance_exec` of its constructor, and FactoryBot's own constructor
    # (`initialize_with { new }` in Configuration#initialize) calls the
    # build class's `new`; the create strategy then calls the factory's
    # to_create, and FactoryBot's own is `to_create(&:save!)`. So a
    # factory is typed only where Ruby says that its compiled constructor
    # is that block (Proc#== holds for a proc of the same block, also
    # where a method passed it on as a block), written in the gem's
    # configuration.rb, and that its build class answers `new` with
    # Active Record's own. Its create gives a saved record only where its
    # compiled to_create is the proc `&:save!` makes, by Proc#== again, and
    # no callback runs after the record is saved. A trait can change all
    # of these, so a call that names traits is typed only where no trait
    # the factory can name changes them. A strategy is typed only where
    # its name still finds FactoryBot's own class. Anything else, or any
    # error while asking, leaves the factory untyped. Nothing is
    # compared as text.
    module FactoryStrategies
      # @rbs self.@read: Hash[String, Array[Hash[String, String]]]?

      # The strategies typed, with the class each name must find, and
      # whether its result is saved by to_create.
      OWN = { "build" => ["Build", false], "create" => ["Create", true], "build_stubbed" => ["Stub", false] }.freeze #: Hash[String, [String, bool]]
      # The callbacks that run after the create strategy saved the
      # record. They get the saved record; a factory with one is told
      # apart, since only an assumption about what the callback does keeps
      # the record's columns as the save wrote them.
      LATE = %w[after_create after_all].freeze #: Array[String]
      # How far each outcome is from a saved record: a call with traits
      # gives the farthest of its factory's and its traits' outcomes.
      RANK = { saved: 0, called_back: 1, unsaved: 2 }.freeze #: Hash[Symbol, Integer]
      # The expansion each outcome of create fills.
      KIND = { saved: "factory_saved", called_back: "factory_called_back", unsaved: "factory_unsaved" }.freeze #: Hash[Symbol, String]
      # The name a factory is called by, as a Symbol and as a String,
      # which FactoryBot's registry reads alike.
      NAME = /\A[a-z_]\w*\z/ #: Regexp

      # The values of each expansion, read once.
      # @rbs kind: String
      #: (String) -> Array[Hash[String, String]]
      def self.read(kind)
        (@read ||= values).fetch(kind, [])
      end

      # The values by expansion: saved and unsaved, for calls with and
      # without traits.
      #: () -> Hash[String, Array[Hash[String, String]]]
      def self.values
        found = Hash.new { |hash, key| hash[key] = [] } #: Hash[String, Array[Hash[String, String]]]
        bot = factory_bot or return found

        internal = bot.const_get(:Internal, false) #: untyped
        constructor = own_constructor(bot, internal) or return found
        save = :save!.to_proc
        strategies = OWN.select { |name, (klass, _)| strategy(bot, internal, name, klass) }
        return found if strategies.empty?

        globals = internal.traits.map(&:name) #: Array[untyped]
        internal.factories.each do |factory|
          read = factory_values(factory, constructor, save, globals) or next
          model, names, plain, traited = read
          strategies.each do |name, (_, saves)|
            value = { "strategy" => name, "names" => names, "model" => model }
            found[saves ? KIND.fetch(plain) : "factory_unsaved"] << value if plain
            found["#{saves ? KIND.fetch(traited) : "factory_unsaved"}_traited"] << value if traited
          end
        end
        found
      rescue StandardError, ScriptError
        Hash.new { |hash, key| hash[key] = [] }
      end

      # FactoryBot, where the app has loaded it with its strategies.
      #: () -> untyped
      def self.factory_bot
        return nil unless Object.const_defined?(:FactoryBot, false)

        bot = Object.const_get(:FactoryBot, false) #: untyped
        bot.is_a?(Module) && bot.const_defined?(:Internal, false) && bot.const_defined?(:Strategy, false) ? bot : nil
      end

      # The constructor FactoryBot's configuration holds, where it is the
      # block written in the gem's own configuration.rb.
      # @rbs bot: untyped
      # @rbs internal: untyped
      #: (untyped, untyped) -> Proc?
      def self.own_constructor(bot, internal)
        spec = Gem.loaded_specs["factory_bot"] or return nil
        block = internal.configuration.constructor
        file, = block.is_a?(Proc) ? block.source_location : nil
        return nil unless file && File.file?(file)

        own = File.join(File.realpath(spec.full_gem_path), "lib", "factory_bot", "configuration.rb")
        File.realpath(file) == own && bot.const_defined?(:Configuration, false) ? block : nil
      end

      # Whether the strategy's name finds FactoryBot's own class.
      # @rbs bot: untyped
      # @rbs internal: untyped
      # @rbs name: String
      # @rbs klass: String
      #: (untyped, untyped, String, String) -> bool
      def self.strategy(bot, internal, name, klass)
        own = bot.const_get(:Strategy, false).const_get(klass, false)
        internal.strategy_by_name(name.to_sym).equal?(own)
      rescue StandardError
        false
      end

      # The model, the names, and what a call without traits and one with
      # traits gives: :saved, :called_back, :unsaved, or nil for untyped.
      # @rbs factory: untyped
      # @rbs constructor: Proc
      # @rbs save: Proc
      # @rbs globals: Array[untyped]
      #: (untyped, Proc, Proc, Array[untyped]) -> [String, String, Symbol?, Symbol?]?
      def self.factory_values(factory, constructor, save, globals)
        factory.compile
        klass = factory.build_class
        return nil unless klass.is_a?(Class) && defined?(ActiveRecord::Base) && klass < ActiveRecord::Base && Reflect.tabled?(klass)

        model = Module.instance_method(:name).bind_call(klass) #: String?
        # Active Record's new can give a subclass, whose own new then runs,
        # and calls on to Ruby's.
        return nil unless model && [klass, *klass.descendants].all? { own_new?(_1) }

        called = factory.names.map(&:to_s).grep(NAME)
        return nil if called.empty?

        names = called.flat_map { [":#{_1}", "\"#{_1}\""] }.join(" | ")
        plain = outcome(factory, constructor, save) or return nil
        traits = (factory.defined_traits.map(&:name) + globals).uniq
        traited = traits.map { |trait| outcome(factory.with_traits([trait]), constructor, save) }
        [model, names, plain, traited.include?(nil) ? nil : [plain, *traited].compact.max_by { RANK.fetch(_1) }]
      rescue StandardError, ScriptError
        nil
      end

      # Whether the class answers `new` with Active Record's, which calls
      # Ruby's own.
      # @rbs klass: untyped
      #: (untyped) -> bool
      def self.own_new?(klass)
        found = klass.method(:new)
        found.owner.equal?(ActiveRecord::Inheritance::ClassMethods) && found.super_method&.owner.equal?(Class)
      end

      # What one factory, with the traits it was given, gives.
      # @rbs factory: untyped
      # @rbs constructor: Proc
      # @rbs save: Proc
      #: (untyped, Proc, Proc) -> Symbol?
      def self.outcome(factory, constructor, save)
        factory.compile
        return nil unless factory.send(:compiled_constructor) == constructor

        return :unsaved unless factory.send(:compiled_to_create) == save

        factory.send(:callbacks).any? { LATE.include?(_1.name.to_s) } ? :called_back : :saved
      rescue StandardError, ScriptError
        nil
      end
    end

    module FactoryAttributes
      # The paths FactoryBot reads definitions from where the app sets none:
      # each as a folder and as one file with .rb added.
      PATHS = %w[factories test/factories spec/factories].freeze #: Array[String]

      # Each name, as the value of the expansion "factory_attributes".
      # @rbs root: String
      #: (String) -> Array[Hash[String, String]]
      def self.read(root)
        proxy = self.proxy or return []

        require "prism"
        names = files(root).flat_map { calls(Prism.parse(File.read(_1, encoding: "UTF-8")).value) }.uniq
        names.reject { proxy.method_defined?(_1) || proxy.private_method_defined?(_1) }.sort.map { { "accessor" => _1 } }
      end

      # FactoryBot's definition proxy, where the app has loaded it.
      #: () -> Module?
      def self.proxy
        return nil unless Object.const_defined?(:FactoryBot, false)

        factory_bot = Object.const_get(:FactoryBot, false) #: untyped
        return nil unless factory_bot.is_a?(Module) && factory_bot.const_defined?(:DefinitionProxy, false)

        found = factory_bot.const_get(:DefinitionProxy, false) #: untyped
        found.is_a?(Class) ? found : nil
      end

      # The glob patterns of the definition files under the root, from the
      # paths FactoryBot reads (definition_file_paths) where it is loaded,
      # else none: the facts read these files, so a change to one reads the
      # app again.
      # @rbs root: String
      #: (String) -> Array[String]
      def self.patterns(root)
        return [] unless proxy

        factory_bot = Object.const_get(:FactoryBot, false) #: untyped
        paths = factory_bot.respond_to?(:definition_file_paths) ? Array(factory_bot.definition_file_paths) : PATHS #: Array[untyped]
        paths.filter_map do |path|
          full = File.expand_path(path.to_s, root)
          full.start_with?("#{root}/") ? full.delete_prefix("#{root}/") : nil
        end.flat_map { ["#{_1}.rb", "#{_1}/**/*.rb"] }
      end

      # The definition files under the root, sorted.
      # @rbs root: String
      #: (String) -> Array[String]
      def self.files(root) = patterns(root).flat_map { Dir.glob(_1, base: root) }.uniq.sort.map { File.join(root, _1) }.select { File.file?(_1) }

      # The name of each call with no receiver in the tree.
      # @rbs node: untyped
      #: (untyped) -> Array[String]
      def self.calls(node)
        found = node.is_a?(Prism::CallNode) && node.receiver.nil? ? [node.name.to_s] : [] #: Array[String]
        found + node.compact_child_nodes.flat_map { calls(_1) }
      end
    end

    # The values of each expansion a row of the request names, or the
    # request names alone, as it does for a name a library answers in
    # method_missing, which has no def to ask about; nil when it names
    # none. A value that does not fit the forms is left out: no name or
    # type can be made of it.
    # @rbs request: Array[Hash[String, untyped]]?
    # @rbs named: Array[String]?
    #: (Array[Hash[String, untyped]]?, ?Array[String]?) -> Hash[String, Array[Hash[String, String]]]?
    def self.expansions(request, named = nil)
      names = ((request || []).filter_map { _1["expands"] } + (named || [])).uniq.sort
      return nil if names.empty?

      names.to_h do |name|
        reader = EXPANSIONS.fetch(name, nil)
        values = reader ? reader.call : [] #: Array[Hash[String, String]]
        fills = EXPANSION_FILLS.fetch(name, [])
        fit = values.select { |value| value.keys.sort == fills && value.all? { |key, text| text.match?(EXPANSION_FORMS.fetch(key)) } }
        [name, fit.uniq.sort_by { _1.values }]
      end
    end

    # The classes an expansion's values name that a filled type returns or
    # yields, as the app's own subclass of Rails::Application or the table
    # definition of the database's adapter: the app has to
    # describe each, as any class outside its code that it leans on. A
    # model is the app's own, and is read with the models.
    # @rbs expansions: Hash[String, Array[Hash[String, String]]]?
    #: (Hash[String, Array[Hash[String, String]]]?) -> Array[String]
    def self.expanded_classes(expansions)
      (expansions || {}).values.flatten.flat_map { _1.values_at("application", "definition", "table").compact }.uniq - [APPLICATION_OBJECT]
    end

    # The class each `Path[number]` the checked code writes gives, as an
    # ActiveRecord::Migration[8.0] superclass gives a class of
    # Migration::Compatibility, by the path with its class or module
    # resolved, as Signatures resolves it. A call that gives no named
    # class, as ActiveRecord::Schema[8.1] gives a class of its own with no
    # name, is left out, and the superclass stays unwritten.
    # @rbs reader: Namespaces
    # @rbs referenced: Array[Hash[String, untyped]]
    #: (Namespaces, Array[Hash[String, untyped]]) -> Hash[String, String]
    def self.indexed(reader, referenced)
      found = {} #: Hash[String, String]
      referenced.each do |reference|
        written = reference.fetch("path").match(/\A(?<path>.+)(?<index>\[[^\]]+\])\z/) or next
        base = reader.resolve(written[:path], reference.fetch("nesting")) or next
        given = reader.resolve(reference.fetch("path"), reference.fetch("nesting")) or next
        found["#{base}#{written[:index]}"] = given
      end
      found
    end

    # The name Signatures gives the singleton class of Rails.application
    # where the object answers methods of its own (Facts::APPLICATION_OBJECT).
    APPLICATION_OBJECT = "Sigfactory::ApplicationObject" #: String

    # The object Rails.application holds where it answers methods of its
    # own, as `class << Rails.application` gives it: the named class it is
    # an instance of, and the public methods the object answers ahead of
    # that class, with their parameters. nil for an object with none, or
    # one of a class with no name.
    #: () -> Hash[Symbol, untyped]?
    def self.application_object
      return nil unless Object.const_defined?(:Rails)

      rails = Object.const_get(:Rails) #: untyped
      application = rails.respond_to?(:application) ? rails.application : nil
      return nil if application.nil?

      names = application.singleton_methods.select { application.singleton_class.public_method_defined?(_1) }.sort #: Array[Symbol]
      return nil if names.empty?

      superclass = Module.instance_method(:name).bind_call(application.class) or return nil
      { superclass: superclass, methods: names.map { method_fact(_1, false, "public", application.method(_1)) } }
    end

    # The request's rows with each template filled by the values of its
    # expansion: one row for each value, none where the app gave none. A
    # name with no template, such as a method a guard calls, is asked once.
    # @rbs request: Array[Hash[String, untyped]]?
    # @rbs expansions: Hash[String, Array[Hash[String, String]]]?
    #: (Array[Hash[String, untyped]]?, Hash[String, Array[Hash[String, String]]]?) -> Array[Hash[String, untyped]]?
    def self.filled(request, expansions)
      return nil unless request

      rows = request.flat_map do |row|
        name = row["expands"] or next [row]
        (expansions&.fetch(name, nil) || []).map do |value|
          fill = value.to_h { [_1.to_sym, _2] }
          row.reject { |key, _| key == "expands" }.merge("owner" => format(row.fetch("owner"), **fill), "name" => format(row.fetch("name"), **fill))
        end
      end #: Array[Hash[String, untyped]]
      rows.uniq
    end

    # What the app holds of each method of a library that a shipped
    # contract stands on, nil when the request names none. Definitions is
    # loaded here and not at the top: it needs Prism, and an app that no
    # contract speaks of is read without it.
    # @rbs request: Array[Hash[String, untyped]]?
    # @rbs root: String
    #: (Array[Hash[String, untyped]]?, String) -> Array[Hash[Symbol, untyped]]?
    def self.bodies(request, root)
      return nil unless request

      require_relative "definitions"
      Definitions.read(request, root)
    end

    # What the app holds of each method a shipped contract types, nil when
    # the request names none.
    # @rbs request: Array[Hash[String, untyped]]?
    # @rbs root: String
    #: (Array[Hash[String, untyped]]?, String) -> Array[Hash[Symbol, untyped]]?
    def self.typed_methods(request, root)
      return nil unless request

      require_relative "definitions"
      Definitions.typed(request, root)
    end

    # Each name ActiveSupport.on_load has run blocks for on one named class
    # or module: a block the app hands it runs with that one as self. A name
    # with several, such as :action_controller for both kinds of
    # controller, says no one self.
    #: () -> Array[Hash[Symbol, String]]
    def self.load_hooks
      loaded = ActiveSupport.instance_variable_get(:@loaded) || {} #: Hash[Symbol, Array[untyped]]
      loaded.filter_map do |name, bases|
        named = bases.uniq.select { Module === _1 }.map { Namespaces::MODULE_NAME.bind_call(_1) }
        { name: name.to_s, base: named.first } if bases.uniq.size == 1 && named.first
      end.sort_by { _1[:name] }
    end

    # Each module with no name that extends ActiveSupport::Concern and has
    # an included block in one of the app's files, with the classes that
    # include any module made with that block. Concern runs the block once
    # on each class that includes the module itself, so a subclass, which
    # only inherits what the block did, is no host. A module that includes it runs the block too, and a
    # class with no name cannot be written, so either leaves the hosts
    # unsettled. Reflect sees them only after the eager load.
    # @rbs root: String
    # @rbs inputs: Inputs
    #: (String, Inputs) -> Array[Hash[Symbol, untyped]]
    def self.anonymous_concerns(root, inputs)
      # By identity: a module of the app or a gem can define its own hash.
      concerns = {} #: Hash[Module, [String, Integer]]
      concerns.compare_by_identity
      ObjectSpace.each_object(Module) do |mod|
        next if Namespaces::MODULE_NAME.bind_call(mod) || !mod.singleton_class.include?(ActiveSupport::Concern)

        block = mod.instance_variable_get(:@_included_block)
        file, line = block.source_location if block.is_a?(Proc)
        next unless file && line && File.file?(file)

        path = File.realpath(file).delete_prefix("#{root}/")
        concerns[mod] = [path, line] if inputs.files.key?(path)
      end
      return [] if concerns.empty?

      hosts = concerns.keys.to_h { [_1, []] }.compare_by_identity #: Hash[Module, Array[Module]]
      ObjectSpace.each_object(Module) do |mod|
        # Extending a module runs no included block.
        next if concerns.key?(mod) || mod.singleton_class?

        inherited = (mod.is_a?(Class) && mod.superclass&.ancestors) || [] #: Array[Module]
        mod.ancestors.each do |concern|
          hosts.fetch(concern) << mod if concerns.key?(concern) && inherited.none? { _1.equal?(concern) }
        end
      end
      # Each call of a method that makes the module makes another one with
      # the same block, so the hosts are those of all of them.
      concerns.keys.group_by { concerns.fetch(_1) }.map do |(path, line), mods|
        found = mods.flat_map { hosts.fetch(_1) }
        names = found.map { Namespaces::MODULE_NAME.bind_call(_1) }
        settled = found.all?(Class) && names.all?
        { path: path, line: line, hosts: settled ? names.uniq.sort : nil }
      end.sort_by { [_1[:path], _1[:line]] }
    end

    # A macro can install the same block on unrelated classes. Only the
    # methods Ruby still holds at the block's own line count, including
    # private ones. A second owner, even an anonymous one, rules it out.
    # @rbs root: String
    # @rbs inputs: Inputs
    #: (String, Inputs) -> Hash[String, String]
    def self.installations(root, inputs)
      names = Set.new #: Set[Symbol]
      sites = Set.new #: Set[String]
      inputs.files.each_key do |path|
        next unless path.end_with?(".rb") && inputs.autoloaded?(path)

        File.foreach(File.join(root, path), mode: "rb").with_index(1) do |line, number|
          name = line[/\A[ \t]*define_method[ \t]+:([a-zA-Z_]\w*[!?=]?)[ \t]+do\b/, 1] or next
          names << name.to_sym
          sites << "#{path}:#{number}:#{name}"
        end
      end
      return {} if names.empty?

      found = {} #: Hash[String, Array[Module]]
      ObjectSpace.each_object(Module) do |mod|
        methods = Module.instance_method(:instance_methods).bind_call(mod, false)
        methods.concat(Module.instance_method(:private_instance_methods).bind_call(mod, false))
        methods.each do |name|
          next unless names.include?(name)

          method = Module.instance_method(:instance_method).bind_call(mod, name)
          method = method.super_method while method && !method.owner.equal?(mod)
          next unless method

          at = place(method.source_location, root) or next
          next unless inputs.files.key?(at.fetch(:path))

          key = "#{at.fetch(:path)}:#{at.fetch(:line)}:#{name}"
          (found[key] ||= []) << mod if sites.include?(key)
        end
      end
      result = {} #: Hash[String, String]
      found.keys.sort.each do |key|
        owners = found.fetch(key)
        owner = owners.first
        next unless owners.one? && Class === owner && public_constant?(owner)
        next unless Module.instance_method(:instance_method).bind_call(owner.singleton_class, :define_method).owner.equal?(Module)

        name = Namespaces::MODULE_NAME.bind_call(owner)
        result[key] = name if name
      end
      result
    end

    # The options the app sets on Rails.application.config that no class
    # defines, such as `config.app_version = ...`: Rails keeps them in one
    # table and answers each by method_missing.
    #: () -> Array[String]
    def self.config_options
      Rails::Railtie::Configuration.class_variable_get(:@@options).keys.map(&:to_s).sort
    rescue StandardError
      []
    end

    # The files under the autoloaded directories that the autoloaders
    # ignore, such as lib/ext with `autoload_lib(ignore: ...)`. The app
    # requires them itself, if at all, so sigfactory reads them as source.
    # @rbs root: String
    # @rbs inputs: Inputs
    #: (String, Inputs) -> Array[String]
    def self.unloaded(root, inputs)
      expected = Rails.autoloaders.flat_map { _1.all_expected_cpaths.keys }.filter_map { real(_1) }.to_set
      inputs.files.keys.select do |path|
        path.end_with?(".rb") && inputs.autoloaded?(path) && !expected.include?(File.join(root, path))
      end
    end

    # A library may supply a working action without supplying its RBS.
    # Keep a missing action visible even on a controller from a library.
    # @rbs root: String
    # @rbs owner: String
    # @rbs action: String
    #: (String, String, String) -> bool
    def self.external_action?(root, owner, action)
      name = owner #: untyped
      klass = name.safe_constantize #: untyped
      return false unless defined?(AbstractController::Base) && klass.is_a?(Class) && klass < AbstractController::Base
      return false if own?(klass, root) || !klass.action_methods.include?(action)

      file, = klass.instance_method(action).source_location
      !!file && !place([file, 1], root)
    end

    # Read the routes Rails expanded, never a request. A mount can have
    # several paths, so stop only a cycle in the current chain.
    # @rbs root: String
    # @rbs routes: untyped
    # @rbs parents: Array[untyped]
    #: (String, ?untyped, ?Array[untyped]) -> Array[Hash[Symbol, untyped]]
    def self.routes(root, routes = Rails.application.routes, parents = [])
      return [] if parents.include?(routes)

      found = [] #: Array[Hash[Symbol, untyped]]
      routes.routes.each do |route|
        endpoint = route.app
        app = endpoint.is_a?(ActionDispatch::Routing::Mapper::Constraints) ? endpoint.app : endpoint
        if (app.is_a?(Class) && app < Rails::Engine) || app.is_a?(Rails::Engine)
          found.concat(self.routes(root, app.routes, parents + [routes]))
          next
        end
        next if app.is_a?(ActionDispatch::Routing::Redirect)
        next if defined?(ActionCable::Server::Base) && app.is_a?(ActionCable::Server::Base)
        next if !route.dispatcher? && library_endpoint?(app, root)

        file, _, number = route.source_location.to_s.rpartition(":")
        location = place([File.expand_path(file, root), number.to_i], root) if number.to_i.positive? && !file.empty?
        controller = route.defaults[:controller] if route.dispatcher? && !route.parts.include?(:controller)
        owner = controller ? "::#{controller.to_s.underscore.camelize}Controller" : "*"
        action = route.defaults[:action].to_s
        reason = if !route.dispatcher?
                   "a Rack endpoint chooses the destination"
                 elsif owner == "*"
                   "the controller is not fixed"
                 elsif route.parts.include?(:action) || action.empty?
                   "the action is not fixed"
                 elsif !location
                   "the route has no source location in the app"
                 elsif !owner.match?(/\A(?:::[A-Z]\w*)+\z/) || !action.match?(/\A[a-zA-Z_]\w*[!?]?\z/)
                   "the destination has no direct Ruby call"
                 elsif external_action?(root, owner, action)
                   "a library supplies the controller and action"
                 end
        lines = location ? File.foreach(File.join(root, location.fetch(:path))).count : 0
        found << { path: location&.fetch(:path), line: location&.fetch(:line), lines:, controller: owner, action:, reason: }
      end
      found
    end

    # Whether a library defines the code a Rack endpoint runs, as
    # `mount Sidekiq::Web` gives: nothing hands that code the app's action
    # names, so it reaches no action of the app, and the route needs no
    # reason that holds every controller's names fixed. A Proc or a call
    # the app defines can reach any action, and so can one whose code has
    # no source location, so those keep the reason.
    # @rbs app: untyped
    # @rbs root: String
    #: (untyped, String) -> bool
    def self.library_endpoint?(app, root)
      code = app.is_a?(Proc) ? app : app.method(:call)
      file, = code.source_location
      !file.nil? && place([file, 1], root).nil?
    rescue NameError
      false
    end

    # The _path and _url helpers of the app's routes: one of each for every
    # named route, and the ones `direct` defines. Rails loads the routes on
    # first use, so they are loaded here first.
    #: () -> Array[String]
    def self.route_helpers
      app = Rails.application
      # Rails can draw the routes before the runner starts, with source
      # locations off outside development. Redraw only in that case.
      mapper = ActionDispatch::Routing::Mapper
      if mapper.route_source_locations
        app.reload_routes_unless_loaded
      else
        mapper.route_source_locations = true
        app.reload_routes!
      end
      app.routes.named_routes.helper_names.map(&:to_s).uniq.sort
    end

    # Loads every class the app's autoloaders know, or, where one of the
    # gems' classes cannot load, the app's own.
    # @rbs root: String
    # @rbs roots: Array[String]
    #: (String, Array[String]) -> void
    def self.eager_load(root, roots)
      Rails.application.eager_load!
    rescue StandardError, ScriptError => e
      # A gem's class can need what only another environment configures,
      # such as a database the development environment does not name, and
      # Rails stops at the first such class. The app's own classes are what
      # sigfactory reads, so it loads those and leaves the rest to load when
      # asked for.
      warn "sigfactory: loading every class stopped at #{e.class}: #{e.message.lines.first&.strip}; sigfactory loads the app's own directories"
      dirs = roots.map { File.join(root, _1) }
      Rails.autoloaders.each do |loader|
        loader.dirs.filter_map { real(_1) }.select { dirs.include?(_1) }.each { loader.eager_load_dir(_1) }
      end
    end

    # The files of the app that the boot required and no pattern covers,
    # such as a file under lib/ that an initializer requires: a change to
    # one can change what the boot defines. A file of a gem is not the
    # app's, even when the bundle sits under the root.
    # @rbs root: String
    # @rbs patterns: Array[String]
    #: (String, Array[String]) -> Array[String]
    def self.required(root, patterns)
      gems = [*Gem.path, (Bundler.bundle_path.to_s if defined?(Bundler))].compact.filter_map { real(_1) }
      $LOADED_FEATURES.filter_map do |feature|
        path = real(feature)
        next unless path&.start_with?("#{root}/") && gems.none? { path.start_with?("#{_1}/") }

        relative = path.delete_prefix("#{root}/")
        next if relative.start_with?("vendor/") || patterns.any? { File.fnmatch?(_1, relative, File::FNM_PATHNAME | File::FNM_EXTGLOB) }

        relative
      end.uniq.sort
    end

    # The directories, relative to the root, that the app's autoloaders load
    # the app's own code from: those inside the root, except vendor/ and the
    # directories gems are installed in, so a vendored or bundled gem's app/
    # is not the app's. Tests, initializers, and files the app requires by
    # hand are not autoloaded, so they are not the app's own code here.
    # @rbs root: String
    #: (String) -> Array[String]
    def self.autoload_roots(root)
      gems = [*Gem.path, (Bundler.bundle_path.to_s if defined?(Bundler))].compact.filter_map { real(_1) }
      dirs = Rails.autoloaders.flat_map(&:dirs).filter_map { real(_1) } #: Array[String]
      dirs.filter_map do |dir|
        next unless dir.start_with?("#{root}/")
        next if gems.any? { dir == _1 || dir.start_with?("#{_1}/") }

        relative = dir.delete_prefix("#{root}/")
        relative unless relative == "vendor" || relative.start_with?("vendor/")
      end.uniq.sort
    end

    # Which of the standard libraries asked about the app can call: one
    # with a file among Ruby's own that the app has loaded, as tmpdir is
    # once anything requires it, and one that is a gem of the bundle, as
    # bigdecimal is, whether or not anything has required it yet. Reflect
    # cannot say which libraries have signatures, so it answers about the
    # names it is given: a feature's name is every folder above its file
    # and the file, joined as RBS joins them, so net/http/header.rb is
    # asked as net, net-http, and net-http-header.
    # @rbs request: Hash[String, untyped]?
    #: (Hash[String, untyped]?) -> Hash[Symbol, untyped]?
    def self.libraries(request)
      return nil unless request

      roots = RbConfig::CONFIG.values_at("rubylibdir", "rubyarchdir").compact.filter_map { real(_1) }.map { "#{_1}/" }
      features = $LOADED_FEATURES.flat_map do |feature|
        file = real(feature) or next []
        # The folder of compiled files is inside the library's.
        root = roots.select { file.start_with?(_1) }.max_by(&:size) or next []
        parts = file.delete_prefix(root).sub(/\.[^.\/]+\z/, "").split("/")
        (1..parts.size).map { parts.take(_1).join("-") }
      end
      loaded = features.to_set.merge(Gem.loaded_specs.keys)
      asked = request.fetch("asked") #: Array[String]
      read = request.fetch("read").to_set #: Set[String]
      # Of the ones read, only those the app can call: a library a
      # collection locks and the app never loads changes nothing here.
      can = asked.select { loaded.include?(_1) }
      { asked: asked, loaded: can, read: can.select { read.include?(_1) } }
    end

    # @rbs!
    #   self.@resolved: Hash[String, String]?

    # The real path of a file, nil where there is none. A path that
    # resolves is kept for the rest of the process: the methods of every
    # model and gem name the same few files, and asking the file system
    # again for each took a tenth of a boot's reading.
    # @rbs path: String
    #: (String) -> String?
    def self.real(path)
      resolved = (@resolved ||= {}) #: Hash[String, String]
      resolved[path] ||= File.realpath(path)
    rescue SystemCallError
      nil
    end

    # A class the app defines in its own files: under app/models, or
    # elsewhere under the root, such as a model in lib/ that extends a
    # library's namespace. vendor/ holds gems, whose models are the gems'.
    # @rbs klass: untyped
    # @rbs root: String
    #: (untyped, String) -> bool
    def self.own?(klass, root)
      return false unless klass.name

      file, = Object.const_source_location(klass.name)
      return false if file.nil?

      real = File.realpath(file)
      real.start_with?("#{root}/") && !real.start_with?(File.join(root, "vendor/"))
    rescue NameError, Errno::ENOENT
      false
    end

    # Where a model is defined: under the app's root, or under the gem that
    # defines it, which names no place on this machine.
    # @rbs file: String
    # @rbs root: String
    #: (String, String) -> String
    def self.model_path(file, root)
      return file.delete_prefix("#{root}/") if file.start_with?("#{root}/")

      spec = Gem.loaded_specs.each_value.find { file.start_with?("#{File.realpath(_1.full_gem_path)}/") }
      spec ? "#{spec.name}/#{file.delete_prefix("#{File.realpath(spec.full_gem_path)}/")}" : File.basename(file)
    rescue Errno::ENOENT
      File.basename(file)
    end

    # Whether the class is a model of a library that sigfactory writes as
    # one: not the app's own, not abstract, and with a table. The table is
    # what the signature is read from, and a library the app does not use
    # has none here.
    # @rbs klass: untyped
    # @rbs root: String
    # @rbs declared: Set[String]
    #: (untyped, String, Set[String]) -> bool
    def self.library_model?(klass, root, declared)
      name = Namespaces::MODULE_NAME.bind_call(klass)
      return false unless name && !own?(klass, root) && !klass.abstract_class?
      # A signature that gives the model its relation types it as a model.
      return false if declared.include?("#{name}::ActiveRecord_Relation")

      klass.table_exists?
    rescue StandardError
      false
    end

    # The nearest ancestor the signatures can name: ActiveRecord::Base, a
    # class of the app's own, or one a signature declares.
    # @rbs klass: untyped
    # @rbs own: Array[untyped]
    #: (untyped, Array[untyped]) -> String
    def self.superclass_of(klass, own)
      parent = klass.superclass
      parent = parent.superclass until parent == ActiveRecord::Base || own.include?(parent)
      parent.name
    end

    # @rbs klass: untyped
    # @rbs root: String
    # @rbs own: Array[untyped]
    # @rbs models: Array[untyped]
    # @rbs dirs: Array[String]
    #: (untyped, String, Array[untyped], Array[untyped], Array[String]) -> Hash[Symbol, untyped]
    def self.model(klass, root, own, models, dirs)
      untyped = [] #: Array[Hash[Symbol, untyped]]
      keys = Array(klass.primary_key)
      if klass.primary_key.nil? || keys.size > 1
        reason = klass.primary_key.nil? ? "the table has no primary key" : "a composite primary key"
        untyped << { subject: "primary key", reason: reason, fix: nil }
      end
      columns = klass.columns.map(&:name)
      # An attribute with no column holds nil until something sets it.
      virtual = (klass.attribute_types.keys - columns).map { Virtual.new(name: _1, null: true) }
      file, = Object.const_source_location(klass.name)
      raise ArgumentError, "#{klass.name} has no source file" unless file

      enums = enums(klass, untyped)
      unshown, shown = unshown_scopes(klass, scopes(klass, enums), root, dirs)
      unshown.each { untyped << { subject: "scope #{_1}", reason: _2, fix: nil } }
      untyped.concat(grouping(klass, models, root, shown))
      relation_methods = delegated(klass, dirs, ActiveRecord::Relation)
      proxy_methods = delegated(klass, dirs, ActiveRecord::Associations::CollectionProxy)
      {
        name: klass.name,
        superclass: superclass_of(klass, own),
        table: klass.table_name,
        primary_key: keys.size == 1 ? keys.first : klass.primary_key,
        path: model_path(File.realpath(file), root),
        attributes: klass.columns.map { attribute(klass, _1, keys, untyped) },
        virtual_attributes: virtual.map { attribute(klass, _1, keys, untyped) },
        aliases: klass.attribute_aliases.sort.to_h,
        associations: associations(klass, models, untyped),
        enums: enums,
        scopes: scopes(klass, enums),
        scope_extensions: scope_extensions(klass),
        relation_methods: relation_methods,
        proxy_methods: proxy_methods,
        class_method_owners: class_method_owners(klass, (relation_methods + proxy_methods).map { _1.fetch(:name) }),
        generated_methods: model_generated(klass, dirs),
        accessors: accessors(klass, untyped),
        unsaved: { callbacks: callbacks(klass, root), defined: defined(klass, root) },
        untyped: untyped
      }
    end

    # The chains whose callbacks can run while the row does not exist
    # yet, or holds other values than the record, and the kinds of each
    # that run before the row is written: every kind of validate, before
    # and after validation, before and around save, create, and update,
    # and after initialize. A record from `new` is in this state too.
    CHAINS = { validate: %i[before after around], validation: %i[before after], save: %i[before around],
               create: %i[before around], update: %i[before around], initialize: %i[after] }.freeze #: Hash[Symbol, Array[Symbol]]

    # The callbacks of CHAINS that the model holds, from its own class
    # body, its concerns, its superclasses, and gems alike: the booted
    # class is the one place that has them all. A callback that is a
    # method of the record names it; one that is a block of the app's
    # code names where it is written. Another object, such as a
    # validator, runs its own code with the record as an argument, which
    # a walk of calls on self does not follow, so it is left out, as is a
    # block outside the app's code. The `if` and `unless` conditions run
    # at the same time, so each is a callback of its own.
    # @rbs klass: untyped
    # @rbs root: String
    #: (untyped, String) -> Array[Hash[Symbol, untyped]]
    def self.callbacks(klass, root)
      CHAINS.flat_map do |chain, kinds|
        chain_of = klass.__callbacks[chain] or next []
        chain_of.flat_map do |callback|
          next [] unless kinds.include?(callback.kind)

          # Active Support keeps the conditions in these two variables and
          # gives no reader for them.
          conditions = { "if" => callback.instance_variable_get(:@if), "unless" => callback.instance_variable_get(:@unless) }
          [callback(chain, callback.kind, callback.filter, root, nil),
           *conditions.flat_map { |side, list| Array(list).map { callback(chain, callback.kind, _1, root, side) } }].compact
        end
      end.uniq
    end

    # @rbs chain: Symbol
    # @rbs kind: Symbol
    # @rbs filter: untyped
    # @rbs root: String
    # @rbs condition: String?
    #: (Symbol, Symbol, untyped, String, String?) -> Hash[Symbol, untyped]?
    def self.callback(chain, kind, filter, root, condition)
      row = { chain: chain.to_s, kind: kind.to_s } #: Hash[Symbol, untyped]
      row[:condition] = condition if condition
      case filter
      when Symbol, String then row.merge(method: filter.to_s)
      when Proc
        place = place(filter.source_location, root)
        row.merge(place) if place
      end
    end

    # The controllers and mailers the app defines, each with the actions
    # Rails runs on it, its before_action callbacks in the order the chain
    # runs them, and where each instance method is written in the app's
    # code. An abstract class runs no action, but its callbacks and
    # methods are its subclasses' too.
    # @rbs root: String
    #: (String) -> Array[Hash[Symbol, untyped]]
    def self.controllers(root)
      return [] unless defined?(AbstractController::Base)

      AbstractController::Base.descendants.select { own?(_1, root) }.sort_by(&:name).map do |klass|
        actions = klass.abstract? ? [] : klass.action_methods.to_a.sort #: Array[String]
        { name: "::#{klass.name}", actions:,
          callbacks: action_callbacks(klass), defined: defined(klass, root), after_raise: after_raise?(klass, root) }
      end
    end

    # The directories, relative to the root, that Action View finds the
    # app's templates in, there or not yet: the view paths of controllers and mailers that
    # are inside the root and not a gem's.
    # @rbs root: String
    #: (String) -> Array[String]
    def self.view_roots(root)
      # The paths the app configures, which Rails hands each controller and
      # mailer as its view paths: asking a controller class for them would
      # load it, and loading runs load hooks that the facts record. A path
      # with no folder yet is among them, so the first template there reads
      # the app again.
      gems = [*Gem.path, (Bundler.bundle_path.to_s if defined?(Bundler))].compact.filter_map { real(_1) }
      dirs = Rails.application.config.paths["app/views"].expanded.map { real(_1) || File.expand_path(_1) } #: Array[String]
      dirs.filter_map do |dir|
        next unless dir.start_with?("#{root}/")
        next if gems.any? { dir == _1 || dir.start_with?("#{_1}/") }

        relative = dir.delete_prefix("#{root}/")
        relative unless relative == "vendor" || relative.start_with?("vendor/")
      end.uniq.sort
    end

    # Each template under the view roots, as the Ruby its handler writes:
    # the step Action View takes before it renders a template the first
    # time, and nothing more, so no template is rendered, no view is
    # built, and no data is read. A file whose name ends in no handler's
    # extension is no template. The text is compiled as it is written, with
    # a strict locals comment left in place, so the Ruby keeps the
    # template's lines; the comment's text is kept beside it. A template
    # belongs to the controller or the mailer whose controller_path is its
    # folder, and a layout to the one its name is; any other has no owner.
    # A template whose handler fails is kept with the error's first line.
    # @rbs root: String
    # @rbs dirs: Array[String]
    #: (String, Array[String]) -> Array[Hash[Symbol, untyped]]
    def self.templates(root, dirs)
      return [] unless defined?(ActionView::Template) && defined?(ActionView::Resolver::PathParser)

      parser = ActionView::Resolver::PathParser.new
      owners = owners_by_path(root)
      contexts = view_contexts(owners)
      places = {} #: Hash[String, untyped]
      facts = dirs.flat_map do |dir|
        Dir.glob("**/*", base: File.join(root, dir)).sort.filter_map do |inside|
          file = File.join(root, dir, inside)
          next unless File.file?(file)

          parsed = parser.parse(inside)
          handler_name = parsed.details.handler or next
          places["#{dir}/#{inside}"] = parsed.path
          template_fact(file, "#{dir}/#{inside}", parsed, handler_name, owners)
        end
      end
      rendered = renderers(root, facts, places, owners)
      # Turbo's stream builder renders a partial too, but only a shipped
      # contract on turbo-rails says it renders in the view it is called
      # from, and whether that contract stands is decided after the app
      # answers. So the views those renders give are kept beside the
      # others, for each template whose views they change. Action View's
      # own render is the same: a shipped contract on actionview says a
      # partial runs in the view that renders it, so the view a partial
      # has where no render counts, the view of no one owner, is kept too.
      streamed = renderers(root, facts, places, owners, streams: true)
      facts.each do |fact|
        place = places.fetch(fact[:path])
        partial = place.respond_to?(:partial?) && place.partial?
        fact[:owners], fact[:rendered_by], fact[:undeclared_locals] = in_views(fact, place, partial, rendered, contexts)
        other = in_views(fact, place, partial, streamed, contexts)
        same = other == [fact[:owners], fact[:rendered_by], fact[:undeclared_locals]]
        fact[:streamed] = same ? nil : { owners: other[0], rendered_by: other[1], undeclared_locals: other[2] }
        fact[:unrendered] = unrendered(fact, partial, contexts) if fact[:rendered_by] || fact[:streamed]&.[](:rendered_by)
        fact[:default_render] = partial ? [] : default_render(root, fact[:path], place)
        # A partial that no render Reflect reads names, in a folder no
        # owner holds, runs where a render with a name Reflect cannot read
        # puts it, or nowhere. The view of no one owner would refuse the
        # helpers of whatever view that is, so the checker does not read it.
        next unless partial && fact[:owner].nil? && fact[:code] && !rendered.key?(place.virtual) && !streamed.key?(place.virtual)

        fact.merge!(code: nil, undeclared_locals: nil, streamed: nil, unrendered: nil,
                    unread: "no render sigfactory reads names it and its folder is no controller's or mailer's, so the views it runs in are not known")
      end
      facts
    end

    # A controller can inherit a view directory. Only a view path on
    # that controller and a matching action make this a default render.
    # @rbs root: String
    # @rbs path: String
    # @rbs place: untyped
    #: (String, String, untyped) -> Array[String]
    def self.default_render(root, path, place)
      return [] unless defined?(AbstractController::Base)

      AbstractController::Base.descendants.filter_map do |klass|
        next if klass.abstract? || !klass.respond_to?(:view_paths) || !klass.respond_to?(:_prefixes)
        next unless klass.action_methods.include?(place.name) && own?(klass, root)
        next unless klass._prefixes.include?(place.prefix)
        next unless klass.view_paths.any? { |view| view.respond_to?(:path) && File.dirname(File.join(root, path)) == File.join(view.path.to_s, place.prefix) }

        "::#{klass.name}##{place.name}"
      end.sort
    end

    # The owners a template runs in by the renders given, who renders it
    # when it is a partial they reach, and the locals of a partial with no
    # strict locals in those views.
    # @rbs fact: Hash[Symbol, untyped]
    # @rbs place: untyped
    # @rbs partial: bool
    # @rbs rendered: Hash[String, Array[[String?, String?]]]
    # @rbs contexts: Hash[String, untyped]
    #: (Hash[Symbol, untyped], untyped, bool, Hash[String, Array[[String?, String?]]], Hash[String, untyped]) -> [Array[String], Array[String]?, Array[String]?]
    def self.in_views(fact, place, partial, rendered, contexts)
      calls = partial ? rendered.fetch(place.virtual, []) : [] #: Array[[String?, String?]]
      owners = [fact[:owner]].compact #: Array[String]
      by = nil #: Array[String]?
      # A caller whose view is not known, such as a helper or a template no
      # owner renders, could run the partial in any view. Then the partial
      # keeps the view of its folder's owner, as it did before Reflect
      # asked the owners for their prefixes, or, in a folder no one owns,
      # the views of the callers that are known: the view of no one owner
      # would refuse the helpers every real caller has.
      known = calls.filter_map(&:first).uniq.sort
      unless known.empty? || (owners.any? && calls.any? { _1.first.nil? })
        owners = known
        by = calls.select(&:first).filter_map(&:last).uniq.sort
      end
      locals = undeclared_locals(fact[:code], owners, contexts) if fact[:code] && partial && fact[:locals].nil?
      [owners, by, locals]
    end

    # The views of a partial whose owners come from what renders it, where
    # no render counts: the view of no one owner, and the locals of a
    # partial with no strict locals there.
    # @rbs fact: Hash[Symbol, untyped]
    # @rbs partial: bool
    # @rbs contexts: Hash[String, untyped]
    #: (Hash[Symbol, untyped], bool, Hash[String, untyped]) -> Hash[Symbol, untyped]
    def self.unrendered(fact, partial, contexts)
      locals = undeclared_locals(fact[:code], [], contexts) if fact[:code] && partial && fact[:locals].nil?
      { owners: [], rendered_by: nil, undeclared_locals: locals }
    end

    # A shared partial runs once in each caller's view. Keep that view
    # beside the call site: the same bare name can reach different files
    # from the very same line. A helper may run in a view we do not know.
    # @rbs root: String
    # @rbs facts: Array[Hash[Symbol, untyped]]
    # @rbs places: Hash[String, untyped]
    # @rbs owners: Hash[String, String]
    # @rbs streams: bool
    #: (String, Array[Hash[Symbol, untyped]], Hash[String, untyped], Hash[String, String], ?streams: bool) -> Hash[String, Array[[String?, String?]]]
    def self.renderers(root, facts, places, owners, streams: false)
      prefixes = owners.values.to_h do |owner|
        klass = Object.const_get(owner.delete_prefix("::")) #: untyped
        [owner, klass._prefixes]
      rescue StandardError
        [owner, nil]
      end #: Hash[String, Array[String]?]
      partials = Hash.new { |hash, key| hash[key] = [] } #: Hash[String, Array[[String, Array[String]]]]
      # Each call keeps the folder of the code that makes it: where the
      # caller's view is not known, a bare name is read in that folder and
      # then in application/, as Reflect read every name before it asked
      # the owners for their prefixes.
      pending = [] #: Array[[String, String?, String?, String]]
      facts.each do |fact|
        place = places.fetch(fact[:path])
        names = fact[:code] ? partial_names(template_tree(fact[:code]), bare: true, streams:) : [] #: Array[String]
        if place.respond_to?(:partial?) && place.partial?
          partials[place.virtual] << [fact[:path], names]
        else
          names.each { pending << [_1, fact[:owner], fact[:path], place.prefix.to_s] }
        end
      end
      { "app/controllers" => "_controller", "app/mailers" => "", "app/helpers" => nil }.each do |dir, suffix|
        Dir.glob("**/*.rb", base: File.join(root, dir)).sort.each do |inside|
          text = File.read(File.join(root, dir, inside), encoding: "UTF-8")
          prefix = suffix && inside.delete_suffix(".rb").delete_suffix(suffix)
          renderer = prefix && owners[prefix]
          partial_names(Ripper.sexp(text), bare: false, streams:).each { pending << [_1, renderer, renderer, prefix.to_s] }
        rescue StandardError
          next
        end
      end
      pending.concat(assigned(root, facts, owners))

      found = Hash.new { |hash, key| hash[key] = [] } #: Hash[String, Array[[String?, String?]]]
      paths = partials.keys.to_set
      # First follow the known entry points. Only then do we know which
      # partials have no caller to give their nested renders a view.
      2.times do |pass|
        if pass == 1
          partials.each do |path, files|
            next if found.key?(path)

            files.each { |file, names| names.each { pending << [_1, nil, file, places.fetch(file).prefix.to_s] } }
          end
        end
        while (call = pending.shift)
          name, owner, source, folder = call
          folders = owner && prefixes[owner]
          owner = nil unless folders || name.include?("/")
          partial_paths(name, folders || [folder, "application"].uniq, paths).each do |path|
            # Follow a cycle just once per owner, keeping every source.
            seen = found[path].any? { _1.first == owner }
            found[path] << [owner, source]
            next if seen

            partials.fetch(path).each { |file, names| names.each { pending << [_1, owner, file, places.fetch(file).prefix.to_s] } }
          end
        end
      end
      found
    end

    # The partials a template renders through an instance variable, as
    # `render @above` or `render partial: @above`, each as a call of the
    # controller that writes the name: the controller hands its variables
    # to its view, and the partial runs in that view. Each write of such a
    # variable must be a literal: a name, or a hash with a literal
    # `partial:`, which `render @x` renders. Any other
    # write, a write outside a controller that owns templates, or one in a
    # controller that another owner inherits from leaves the variable out:
    # a name could then reach a view that no write says.
    # @rbs root: String
    # @rbs facts: Array[Hash[Symbol, untyped]]
    # @rbs owners: Hash[String, String]
    #: (String, Array[Hash[Symbol, untyped]], Hash[String, String]) -> Array[[String, String?, String?, String]]
    def self.assigned(root, facts, owners)
      reads = Set.new #: Set[String]
      trees = facts.filter_map { _1[:code] && template_tree(_1[:code]) }
      trees.each { rendered_variables(_1, reads) }
      return [] if reads.empty?

      left = Set.new #: Set[String]
      trees.each { |tree| variable_writes(tree).each { left << _1.first } }
      classes = owners.values.uniq.to_h { [_1, owner_class(_1)] } #: Hash[String, untyped]
      calls = [] #: Array[[String, [String, String?, String?, String]]]
      Dir.glob("{app,lib}/**/*.rb", base: root).sort.each do |path|
        text = File.read(File.join(root, path), encoding: "UTF-8")
        next unless reads.any? { text.include?(_1) }

        writes = variable_writes(Ripper.sexp(text)).select { reads.include?(_1.first) }
        prefix = path.start_with?("app/controllers/") ? path.delete_prefix("app/controllers/").delete_suffix("_controller.rb") : nil
        owner = prefix && owners[prefix]
        klass = owner && classes[owner]
        heir = klass.is_a?(Class) && classes.values.any? { _1.is_a?(Class) && _1 < klass }
        writes.each do |variable, value|
          name = string_literal(value) || partial_option(value)
          next left << variable unless name && owner && prefix && klass.is_a?(Class) && !heir

          calls << [variable, [name, owner, owner, prefix]]
        end
      rescue StandardError
        reads.each { left << _1 }
      end
      calls.filter_map { |variable, call| call unless left.include?(variable) }
    end

    # The class of an owner by its name, nil when the app has none.
    # @rbs owner: String
    #: (String) -> untyped
    def self.owner_class(owner)
      Object.const_get(owner.delete_prefix("::"))
    rescue StandardError
      nil
    end

    # Each instance variable a template renders, as `render @x` or
    # `render partial: @x`.
    # @rbs node: untyped
    # @rbs found: Set[String]
    #: (untyped, Set[String]) -> Set[String]
    def self.rendered_variables(node, found)
      return found unless node.is_a?(Array)

      args = nil #: untyped
      if node[0] == :command && render_name?(node[1])
        args = node[2]
      elsif node[0] == :method_add_arg && node[1].is_a?(Array) && node[1][0] == :fcall && render_name?(node[1][1]) && node[2].is_a?(Array) && node[2][0] == :arg_paren
        args = node[2][1]
      end
      list = args.is_a?(Array) && args[0] == :args_add_block ? args[1] : args
      if list.is_a?(Array)
        (variable = instance_variable(list.first)) && found << variable
        list.each do |item|
          next unless item.is_a?(Array) && %i[bare_assoc_hash hash].include?(item[0])

          pairs = item[0] == :hash ? item[1]&.[](1) : item[1]
          entries = pairs.is_a?(Array) ? pairs : [] #: Array[untyped]
          entries.each do |pair|
            next unless pair.is_a?(Array) && pair[0] == :assoc_new && option_name(pair[1]) == "partial"

            (variable = instance_variable(pair[2])) && found << variable
          end
        end
      end
      node.each { rendered_variables(_1, found) }
      found
    end

    # The name of an instance variable a node reads, else nil.
    # @rbs node: untyped
    #: (untyped) -> String?
    def self.instance_variable(node)
      node.is_a?(Array) && node[0] == :var_ref && node[1].is_a?(Array) && node[1][0] == :@ivar ? node[1][1] : nil
    end

    # Each write of an instance variable in a tree, with the value of a
    # plain assignment, or nil for any other write (`||=`, a multiple
    # assignment), whose value is not one literal.
    # @rbs node: untyped
    # @rbs found: Array[[String, untyped]]
    #: (untyped, ?Array[[String, untyped]]) -> Array[[String, untyped]]
    def self.variable_writes(node, found = [])
      return found unless node.is_a?(Array)

      if node[0] == :var_field && node[1].is_a?(Array) && node[1][0] == :@ivar
        found << [node[1][1], nil]
      elsif node[0] == :assign && node[1].is_a?(Array) && node[1][0] == :var_field && node[1][1].is_a?(Array) && node[1][1][0] == :@ivar
        found << [node[1][1][1], node[2]]
        return variable_writes(node[2], found)
      end
      node.each { variable_writes(_1, found) }
      found
    end

    # The literal `partial:` of a hash literal, else nil.
    # @rbs node: untyped
    #: (untyped) -> String?
    def self.partial_option(node)
      return nil unless node.is_a?(Array) && node[0] == :hash

      pairs = node[1]&.[](1)
      entries = pairs.is_a?(Array) ? pairs : [] #: Array[untyped]
      pair = entries.find { _1.is_a?(Array) && _1[0] == :assoc_new && option_name(_1[1]) == "partial" }
      pair && string_literal(pair[2])
    end

    # The partial a name finds: a name with a folder in that folder, and a
    # bare name in the first of the folders that holds it.
    # @rbs name: String
    # @rbs folders: Array[String]
    # @rbs paths: Set[String]
    #: (String, Array[String], Set[String]) -> Array[String]
    def self.partial_paths(name, folders, paths)
      if name.include?("/")
        folder, name = File.split(name)
        folders = [folder]
      end
      folders.each do |folder|
        path = "#{folder}/_#{name}".delete_prefix("/")
        return [path] if paths.include?(path)
      end
      []
    end

    # The partial names a Ripper tree renders as literals: the name of a
    # `partial:` option, and in a template the first argument when it is a
    # string, which a template renders as a partial. With streams, also
    # the name of a `partial:` option of a stream action (STREAM_ACTIONS)
    # called on `turbo_stream`, whose first argument is a target and no
    # partial.
    # @rbs node: untyped
    # @rbs bare: bool
    # @rbs streams: bool
    # @rbs found: Array[String]
    #: (untyped, bare: bool, ?streams: bool, ?found: Array[String]) -> Array[String]
    def self.partial_names(node, bare:, streams: false, found: [])
      return found unless node.is_a?(Array)

      # An action given a block renders the block's content: some versions
      # of Turbo leave `partial:` out then.
      if streams && node[0] == :method_add_block && stream_call?(node[1])
        node[1].each { partial_names(_1, bare:, streams:, found:) }
        return partial_names(node[2], bare:, streams:, found:)
      end
      args = nil #: untyped
      stream = false
      if node[0] == :command && render_name?(node[1])
        args = node[2]
      elsif node[0] == :method_add_arg && node[1].is_a?(Array) && node[1][0] == :fcall && render_name?(node[1][1]) && node[2].is_a?(Array) && node[2][0] == :arg_paren
        args = node[2][1]
      elsif streams && node[0] == :command_call && stream_action?(node[1], node[3])
        args = node[4]
        stream = true
      elsif streams && node[0] == :method_add_arg && node[1].is_a?(Array) && node[1][0] == :call && stream_action?(node[1][1], node[1][3]) &&
            node[2].is_a?(Array) && node[2][0] == :arg_paren
        args = node[2][1]
        stream = true
      end
      if args
        list = args.is_a?(Array) && args[0] == :args_add_block ? args[1] : args
        if list.is_a?(Array)
          first = list.first
          name = string_literal(first)
          found << name if bare && name && !stream
          # Turbo renders `partial:` only when no content follows the
          # target: content is what it renders then.
          positional = list.count { !(_1.is_a?(Array) && %i[bare_assoc_hash hash].include?(_1[0])) }
          items = stream && positional != 1 ? [] : list #: Array[untyped]
          items.each do |item|
            next unless item.is_a?(Array) && %i[bare_assoc_hash hash].include?(item[0])

            pairs = item[0] == :hash ? item[1]&.[](1) : item[1]
            entries = pairs.is_a?(Array) ? pairs : [] #: Array[untyped]
            entries.each do |pair|
              next unless pair.is_a?(Array) && pair[0] == :assoc_new && option_name(pair[1]) == "partial"

              (value = string_literal(pair[2])) && found << value
            end
          end
        end
      end
      node.each { partial_names(_1, bare:, streams:, found:) }
      found
    end

    # @rbs node: untyped
    #: (untyped) -> bool
    def self.render_name?(node) = node.is_a?(Array) && node[0] == :@ident && node[1] == "render"

    # The actions of Turbo's stream builder that render their `partial:`
    # option, as the contract on turbo-rails names them.
    STREAM_ACTIONS = %w[replace replace_all update update_all append append_all prepend prepend_all before before_all after after_all].freeze #: Array[String]

    # Whether a call is one of those actions on `turbo_stream`, the
    # helper that makes the builder for the view it is called in.
    # @rbs receiver: untyped
    # @rbs name: untyped
    #: (untyped, untyped) -> bool
    def self.stream_action?(receiver, name)
      receiver.is_a?(Array) && %i[vcall var_ref].include?(receiver[0]) && receiver[1].is_a?(Array) && receiver[1][0] == :@ident && receiver[1][1] == "turbo_stream" &&
        name.is_a?(Array) && name[0] == :@ident && STREAM_ACTIONS.include?(name[1])
    end

    # Whether a node is a call of one of those actions on `turbo_stream`.
    # @rbs node: untyped
    #: (untyped) -> bool
    def self.stream_call?(node)
      return false unless node.is_a?(Array)
      return stream_action?(node[1], node[3]) if %i[command_call call].include?(node[0])

      node[0] == :method_add_arg && node[1].is_a?(Array) && node[1][0] == :call && stream_action?(node[1][1], node[1][3])
    end

    # The Ripper tree of a template's code. The code is the body of the
    # method Action View makes, so it can yield, as a layout or a partial
    # that takes a block does, and Ruby refuses a yield outside a method:
    # read at the top, such a template gave no tree, and no name in it was
    # read. Start the def on line zero to keep each token on its line.
    # @rbs code: String
    #: (String) -> untyped
    def self.template_tree(code) = Ripper.sexp("def template\n#{code}\nend", "(template)", 0)

    # The text of a string literal with no interpolation, else nil.
    # @rbs node: untyped
    #: (untyped) -> String?
    def self.string_literal(node)
      return nil unless node.is_a?(Array) && node[0] == :string_literal

      content = node[1]
      return nil unless content.is_a?(Array) && content[0] == :string_content && content.size == 2

      part = content[1]
      part.is_a?(Array) && part[0] == :@tstring_content ? part[1] : nil
    end

    # The name of a hash key written as `name:` or `:name =>`.
    # @rbs node: untyped
    #: (untyped) -> String?
    def self.option_name(node)
      return nil unless node.is_a?(Array)
      return node[1].delete_suffix(":") if node[0] == :@label
      return nil unless node[0] == :symbol_literal && node[1].is_a?(Array) && node[1][0] == :symbol

      ident = node[1][1]
      ident.is_a?(Array) ? ident[1] : nil
    end

    # One template's fact. Reflect asks the handler only for its Ruby.
    # @rbs file: String
    # @rbs path: String
    # @rbs parsed: untyped
    # @rbs handler_name: Symbol
    # @rbs owners: Hash[String, String]
    #: (String, String, untyped, Symbol, Hash[String, String]) -> Hash[Symbol, untyped]
    def self.template_fact(file, path, parsed, handler_name, owners)
      prefix = parsed.path.prefix
      owner = prefix == "layouts" ? owners[parsed.path.name] : owners[prefix]
      fact = { path:, handler: handler_name.to_s, format: parsed.details.format&.to_s, owner:, owners: [], rendered_by: nil, locals: nil, undeclared_locals: nil, streamed: nil, unrendered: nil, code: nil, unread: nil } #: Hash[Symbol, untyped]
      source = File.binread(file).force_encoding(Encoding::UTF_8)
      return fact.merge(unread: "it is not UTF-8") unless source.valid_encoding?

      fact[:locals] = source[ActionView::Template::STRICT_LOCALS_REGEX, 1]&.rstrip if defined?(ActionView::Template::STRICT_LOCALS_REGEX)
      begin
        handler = ActionView::Template.handler_for_extension(handler_name)
        template = ActionView::Template.new(source.dup, file, handler, locals: [], format: parsed.details.format, variant: parsed.details.variant, virtual_path: parsed.path.virtual)
        fact.merge(code: handler.call(template, source.dup).to_s)
      rescue StandardError, ScriptError => e
        fact.merge(unread: "its handler (#{handler_name}) raised #{e.class}: #{e.message.lines.first.to_s.strip}")
      end
    end

    # The bare names a partial with no strict locals reads that its view
    # does not answer: Action View makes each local a render passes a
    # local variable of the compiled method, so such a name is a local and
    # not a call. The view of a partial no one owns is any owner's. Where
    # no view is known, every bare name stays a call.
    # @rbs code: String
    # @rbs owners: Array[String]
    # @rbs contexts: Hash[String, untyped]
    #: (String, Array[String], Hash[String, untyped]) -> Array[String]
    def self.undeclared_locals(code, owners, contexts)
      views = owners.empty? ? contexts.values : owners.filter_map { contexts[_1] }
      return [] if views.empty?

      bare_names(template_tree(code)).uniq.reject { |name| views.all? { _1.method_defined?(name) || _1.private_method_defined?(name) } }.sort
    end

    # Whether the class or module of the name answers a call it does not
    # define, through a method_missing of its own on either side. A
    # skeleton of it would refuse calls that work, as the tags a Builder
    # template writes.
    # @rbs name: String
    #: (String) -> bool
    def self.answers_any?(name)
      mod = Object.const_get(name)
      sides = mod.is_a?(Class) ? [mod, mod.singleton_class] : [mod.singleton_class]
      sides.any? { _1.instance_method(:method_missing).owner != BasicObject }
    rescue StandardError, ScriptError
      true
    end

    # The constants a Ripper tree names, each as written, a path such as
    # Net::HTTP as one. A template is a method body, so no class or module
    # around a name changes what it means.
    # @rbs node: untyped
    # @rbs found: Array[String]
    #: (untyped, ?Array[String]) -> Array[String]
    def self.constant_paths(node, found = [])
      return found unless node.is_a?(Array)

      path = constant_path(node)
      return found << path if path

      node.each { constant_paths(_1, found) }
      found
    end

    # The path a constant node of a Ripper tree writes, or nil for any
    # other node, as one whose head is not a constant.
    # @rbs node: untyped
    #: (untyped) -> String?
    def self.constant_path(node)
      return nil unless node.is_a?(Array)

      kind = node[0]
      last = node.last
      name = last[1] if last.is_a?(Array) && last[0] == :@const && last[1].is_a?(String)
      return nil unless name

      case kind
      when :var_ref then name
      when :top_const_ref then "::#{name}"
      when :const_path_ref then (head = constant_path(node[1])) && "#{head}::#{name}"
      end
    end

    # The names in a Ripper tree that are written bare, with no receiver,
    # no arguments, and no parentheses, as a local variable is read.
    # @rbs node: untyped
    # @rbs found: Array[String]
    #: (untyped, ?Array[String]) -> Array[String]
    def self.bare_names(node, found = [])
      return found unless node.is_a?(Array)

      found << node[1][1] if node[0] == :vcall && node[1].is_a?(Array) && node[1][0] == :@ident
      node.each { bare_names(_1, found) }
      found
    end

    # The class each controller and mailer renders its views in, by the
    # owner's name: the class Action View builds once from the helpers, and
    # no instance of it.
    # @rbs owners: Hash[String, String]
    #: (Hash[String, String]) -> Hash[String, untyped]
    def self.view_contexts(owners)
      owners.values.filter_map do |name|
        klass = Object.const_get(name.delete_prefix("::"))
        [name, klass.view_context_class] if klass.respond_to?(:view_context_class)
      rescue StandardError, ScriptError
        nil
      end.to_h
    end

    # The app's controllers and mailers by their controller_path, the
    # folder Action View looks in for their templates.
    # @rbs root: String
    #: (String) -> Hash[String, String]
    def self.owners_by_path(root)
      return {} unless defined?(AbstractController::Base)

      AbstractController::Base.descendants.select { own?(_1, root) && _1.respond_to?(:controller_path) }.sort_by(&:name).to_h do |klass|
        [klass.controller_path, "::#{klass.name}"]
      end
    end

    # The before callbacks of the chain Rails runs around an action. Rails
    # turns only: and except: into conditions that hold the action names;
    # any other condition, or more than one of either, is told as one the
    # actions alone do not decide.
    # @rbs klass: untyped
    #: (untyped) -> Array[Hash[Symbol, untyped]]
    def self.action_callbacks(klass)
      filter = defined?(AbstractController::Callbacks::ActionFilter) ? AbstractController::Callbacks::ActionFilter : nil #: Class?
      chain = klass.__callbacks[:process_action] or return []
      chain.filter_map do |callback|
        next unless callback.kind == :before

        # Active Support keeps the conditions in these two variables and
        # gives no reader for them.
        ifs = Array(callback.instance_variable_get(:@if)) #: Array[untyped]
        unlesses = Array(callback.instance_variable_get(:@unless)) #: Array[untyped]
        only, others = ifs.partition { filter ? _1.is_a?(filter) : false }
        except, rest = unlesses.partition { filter ? _1.is_a?(filter) : false }
        # ActionFilter keeps its actions in this variable and gives no reader.
        names = ->(found) { found.instance_variable_get(:@actions).to_a.map(&:to_s).sort }
        { method: callback.filter.is_a?(Symbol) ? callback.filter.to_s : nil,
          only: only.empty? ? nil : names.(only.first),
          except: except.flat_map { names.(_1) }.uniq.sort,
          conditional: !others.empty? || !rest.empty? || only.size > 1 }
      end
    end

    # Whether code of the app's can run on the controller once an action
    # has raised: a handler rescue_from names, or an around callback of the
    # app's own, whose code after the action can sit in an ensure. Without
    # either, an error leaves the controller for the exceptions app, which
    # reads none of its state. A library's around callback, such as an error
    # reporter's, counts as reading none of the app's variables, as a
    # library method called on self does for Assigned.
    # @rbs klass: untyped
    # @rbs root: String
    #: (untyped, String) -> bool
    def self.after_raise?(klass, root)
      return true if klass.respond_to?(:rescue_handlers) && !klass.rescue_handlers.empty?

      chain = klass.__callbacks[:process_action] or return false
      chain.any? do |callback|
        next false unless callback.kind == :around

        filter = callback.filter
        location = case filter
                   when Symbol, String
                     (klass.instance_method(filter).source_location if klass.method_defined?(filter) || klass.private_method_defined?(filter))
                   when Proc then filter.source_location
                   end
        # A callback whose code cannot be found is taken to be the app's.
        location.nil? || !place(location, root).nil?
      end
    end

    # Where each instance method of the class is defined, for a method
    # whose definition is in the app's code: a call on self finds its def
    # through this, across the concerns and superclasses that hold it.
    # @rbs klass: untyped
    # @rbs root: String
    #: (untyped, String) -> Hash[String, Hash[Symbol, untyped]]
    def self.defined(klass, root)
      names = klass.public_instance_methods + klass.private_instance_methods + klass.protected_instance_methods
      names.uniq.sort.filter_map do |name|
        place = place(klass.instance_method(name).source_location, root)
        [name.to_s, place] if place
      end.to_h
    end

    # A source location under the app's root and outside vendor/, as a
    # path under the root and a line.
    # @rbs location: Array[untyped]?
    # @rbs root: String
    #: (Array[untyped]?, String) -> Hash[Symbol, untyped]?
    def self.place(location, root)
      path, line = location
      real = path && real(path)
      return unless real&.start_with?("#{root}/") && !real.start_with?(File.join(root, "vendor/"))

      { path: real.delete_prefix("#{root}/"), line: line }
    end

    # The public class methods the app's own files give the model, its
    # superclasses, and the modules it extends, that a relation of the given
    # class answers by calling the model's: Active Record hands a relation
    # any method the model answers and the relation does not define. So
    # are the ones Rails defines on the model's own class for a macro, such
    # as find_by_password_reset_token for has_secure_password, which no
    # library signature can know; one every model answers is the libraries'.
    # @rbs klass: untyped
    # @rbs dirs: Array[String]
    # @rbs relation: untyped
    #: (untyped, Array[String], untyped) -> Array[Hash[Symbol, untyped]]
    def self.delegated(klass, dirs, relation)
      klass.singleton_class.public_instance_methods.sort.filter_map do |name|
        next if relation.method_defined?(name)

        method = klass.method(name)
        file = method.source_location&.first
        real = file && real(file)
        next unless real
        next unless dirs.any? { real.start_with?("#{_1}/") } || macro?(klass, name, method)

        method_fact(name, false, "public", method)
      end
    end

    # The class or module whose method the model's class answers each name
    # with: the singleton of the model or of a superclass (singleton), or a
    # module the model extends, such as a concern's ClassMethods. A relation
    # answers the name by calling that method on the model, so the method
    # sigfactory types from its body types the relation's call too. A
    # method of an anonymous module, or of a class no constant names, has
    # no owner here.
    # @rbs klass: untyped
    # @rbs names: Array[String]
    #: (untyped, Array[String]) -> Hash[String, Hash[Symbol, untyped]]
    def self.class_method_owners(klass, names)
      names.uniq.sort.filter_map do |name|
        owner = klass.method(name).owner
        singleton = owner.singleton_class?
        target = singleton ? owner.attached_object : owner
        next unless target.is_a?(Module) && public_constant?(target)

        [name, { owner: Namespaces::MODULE_NAME.bind_call(target), singleton: singleton }]
      end.to_h
    end

    # Whether Rails defined the class method on the model or a superclass
    # of the app's, rather than on Active Record for every model.
    # @rbs klass: untyped
    # @rbs name: Symbol
    # @rbs method: untyped
    #: (untyped, Symbol, untyped) -> bool
    def self.macro?(klass, name, method)
      return false if name.start_with?("_") || ActiveRecord::Base.respond_to?(name, true)

      owner = method.owner
      owner.singleton_class? && klass.ancestors.any? { _1.singleton_class.equal?(owner) && !_1.equal?(ActiveRecord::Base) }
    end

    # Whether the module is a public constant under its own name: one only
    # Rails can name, such as a model's generated attribute methods, is a
    # private constant.
    # @rbs mod: untyped
    #: (untyped) -> bool
    def self.public_constant?(mod)
      # A library module can define a `name` of its own, as REXML's table of
      # XPath functions does, and that one raises here. Module's cannot be
      # redefined away.
      name = Namespaces::MODULE_NAME.bind_call(mod)
      return false unless name

      *path, last = name.split("::")
      parent = path.empty? ? Object : Object.const_get(path.join("::"))
      parent.constants(false).include?(last.to_sym) && parent.const_get(last, false).equal?(mod)
    rescue StandardError, ScriptError
      # A class that failed to load part way, as a gem's can in an
      # environment that lacks its database, loads again when asked for, and
      # fails again.
      false
    end

    # The model's generated instance methods. The modules Rails keeps a
    # model's attribute and association methods in are left out, because
    # the columns and the associations give those their types, except for
    # the writers accepts_nested_attributes_for adds there. The autosave and
    # validation callbacks of each association are Rails' own hooks.
    # @rbs klass: untyped
    # @rbs dirs: Array[String]
    #: (untyped, Array[String]) -> Array[Hash[Symbol, untyped]]
    def self.model_generated(klass, dirs)
      nested = klass.nested_attributes_options.keys.map { "#{_1}_attributes=" }
      instance = generated(klass, dirs) do |name, owner|
        name.start_with?("autosave_associated_records_for_", "validate_associated_records_for_") ||
          (owner.name&.end_with?("::GeneratedAttributeMethods", "::GeneratedAssociationMethods") && !nested.include?(name))
      end
      instance + generated_class_methods(klass, dirs)
    end

    # The class methods a macro of a library defines on the class itself,
    # such as the reader and writer of thread_mattr_accessor, which its
    # superclass does not answer. Signatures leaves out the ones a model's
    # signature already writes, such as its scopes.
    # @rbs klass: untyped
    # @rbs dirs: Array[String]
    #: (untyped, Array[String]) -> Array[Hash[Symbol, untyped]]
    def self.generated_class_methods(klass, dirs)
      klass.singleton_class.public_instance_methods(false).sort.filter_map do |name|
        method = klass.method(name)
        # respond_to? on an abstract model loads its schema, which it has none of.
        next if name.start_with?("_") || klass.superclass.singleton_class.method_defined?(name) || !outside?(method, dirs)

        method_fact(name, true, "public", method)
      end
    end

    # The instance methods Rails generates for the class, which no
    # signature of a library can know: those defined on the class itself or
    # in a module that is not a public constant, by a file outside the app's
    # own. A name that starts with an underscore is Rails' own hook. The
    # block leaves out a method by its name and the module that defines it.
    # @rbs klass: untyped
    # @rbs dirs: Array[String]
    # @rbs &skip: (String, untyped) -> boolish
    #: (untyped, Array[String]) { (String, untyped) -> boolish } -> Array[Hash[Symbol, untyped]]
    def self.generated(klass, dirs, &skip)
      %i[public private].flat_map do |visibility|
        klass.public_send(:"#{visibility}_instance_methods").sort.filter_map do |name|
          next if name.start_with?("_")

          method = klass.instance_method(name)
          owner = method.owner
          next unless owner.equal?(klass) || !public_constant?(owner)
          next if skip.call(name.to_s, owner) || !outside?(method, dirs)

          method_fact(name, false, visibility, method)
        end
      end
    end

    # Why each scope of the model is not shown to give its relation, by
    # name. Rails returns what a scope's body gives, and the relation only
    # where that is nil or false, so a scope is the relation only where the
    # text of its body shows it (ScopeBodies), and the scopes it calls on
    # self are too. ScopeBodies needs Prism, which is loaded here only.
    # @rbs klass: untyped
    # @rbs names: Array[String]
    # @rbs root: String
    # @rbs dirs: Array[String]
    #: (untyped, Array[String], String, Array[String]) -> [Hash[String, String], Set[String]]
    def self.unshown_scopes(klass, names, root, dirs)
      return [{}, Set.new] if names.empty?

      require_relative "scope_bodies"
      texts = {} #: Hash[String, String?]
      readings = names.to_h { [_1, scope_reading(klass, _1, dirs, texts)] }
      # A scope that calls others on self is a relation once they all are,
      # so the shown ones grow until nothing changes; a cycle stays unshown.
      # A scope of another model that a merge leans on (`Model.name`) is
      # settled first, by that model's own reading.
      readings = readings.transform_values do |reading|
        reading.with(scopes: reading.scopes.map { |dependency| dependency.split(".", 2).then { |model, scope| scope && model_named(klass, model.to_s) == klass ? scope : dependency } })
      end
      shown = Set.new #: Set[String]
      readings.each_value.flat_map(&:scopes).uniq.each do |dependency|
        model, scope = dependency.split(".", 2)
        other = scope && model_named(klass, model.to_s)
        shown << dependency if other && shown_scopes(other, root, dirs).include?(scope)
      end
      loop do
        grown = readings.select { |name, reading| !shown.include?(name) && reading.reason.nil? && reading.scopes.all? { shown.include?(_1) } }.keys
        break if grown.empty?

        shown.merge(grown)
      end
      unshown = readings.reject { |name, _| shown.include?(name) }.to_h do |name, reading|
        [name, "#{unshown_reason(reading, shown)}, so sigfactory leaves it untyped"]
      end
      SHOWN[klass] = shown
      [unshown, shown]
    end

    # How Reflect reads the body of the scope of this name on the model.
    # @rbs klass: untyped
    # @rbs name: String
    # @rbs dirs: Array[String]
    # @rbs texts: Hash[String, String?]
    #: (untyped, String, Array[String], Hash[String, String?]) -> ScopeBodies::Reading
    def self.scope_reading(klass, name, dirs, texts)
      # Rails defines a scope's method on the class that calls scope, so
      # the method's owner says whose body the model runs.
      owner = (klass.method(name).owner if klass.respond_to?(name)) #: untyped
      definer = (owner.attached_object if owner&.singleton_class?) #: untyped
      return ScopeBodies.refused("its method is not one that scope defines on a class, so sigfactory cannot read its body") unless definer.is_a?(Class)

      recorded = SCOPE_BODIES[definer]
      if recorded&.key?(name)
        place = recorded.fetch(name)
        return ScopeBodies.refused("its body is not a block, so its value is whatever the object's call gives") unless place
      else
        place = written_scope_place(definer, name, dirs, texts)
        return ScopeBodies.refused("sigfactory did not see the scope defined, and the app's files do not write one `scope :#{name}` in #{definer.name}, so it cannot read its body") unless place
      end

      read_body(place, name, :scope, texts)
    end

    # The model a constant written in the model's class names, as Ruby
    # finds it from there, nil where it names no model.
    # @rbs klass: untyped
    # @rbs name: String
    #: (untyped, String) -> untyped
    def self.model_named(klass, name)
      found = klass.const_get(name)
      found.is_a?(Class) && found < ActiveRecord::Base ? found : nil
    rescue NameError
      nil
    end

    # The scopes of a model shown to give its relation, read once a run.
    # A model whose reading is under way, as in a cycle of merges, shows
    # none to the model that asks.
    SHOWN = {} #: Hash[untyped, Set[String]?]

    # @rbs klass: untyped
    # @rbs root: String
    # @rbs dirs: Array[String]
    #: (untyped, String, Array[String]) -> Set[String]
    def self.shown_scopes(klass, root, dirs)
      return SHOWN[klass] || Set.new if SHOWN.key?(klass)

      SHOWN[klass] = nil
      SHOWN[klass] = unshown_scopes(klass, scopes(klass, enums(klass, [])), root, dirs).last
    end

    # Where the app's files write the scope's body in the class, for a
    # class Ruby loaded before Reflect could see its scopes defined: the
    # one `scope :name` call in a body of the class across the files under
    # the directories the app autoloads from, nil where there is none or
    # more than one.
    # @rbs klass: untyped
    # @rbs name: String
    # @rbs dirs: Array[String]
    # @rbs texts: Hash[String, String?]
    #: (untyped, String, Array[String], Hash[String, String?]) -> [String, Integer]?
    def self.written_scope_place(klass, name, dirs, texts)
      return nil unless klass.name

      places = dirs.flat_map { Dir.glob(File.join(_1, "**/*.rb")) }.uniq.flat_map do |file|
        text = texts.fetch(file) { texts[file] = File.read(file, encoding: "UTF-8") }
        next [] unless text&.include?(name)

        ScopeBodies.places(text, klass.name, name).map { [file, _1] } #: Array[[String, Integer]]
      end
      places.size == 1 ? places.first : nil
    end

    # Why a body is not shown to give the relation, nil when it is.
    # @rbs reading: ScopeBodies::Reading
    # @rbs shown: Set[String]
    #: (ScopeBodies::Reading, Set[String]) -> String?
    def self.unshown_reason(reading, shown)
      return reading.reason if reading.reason

      left = reading.scopes.reject { shown.include?(_1) }
      "its body calls #{left.join(", ")}, which is not shown to be a scope that gives the relation" unless left.empty?
    end

    # The body at a place a proc gives, read as ScopeBodies reads one of
    # the kind. A library's file is read as the app's is: a scope that a
    # library's macro defines, as Active Storage's `with_attached_` ones,
    # runs the body written there.
    # @rbs place: [String, Integer]
    # @rbs name: String
    # @rbs kind: Symbol
    # @rbs texts: Hash[String, String?]
    #: ([String, Integer], String, Symbol, Hash[String, String?]) -> ScopeBodies::Reading
    def self.read_body(place, name, kind, texts)
      file, line = place
      text = texts.fetch(file) { texts[file] = File.file?(file) ? File.read(file, encoding: "UTF-8") : nil }
      return ScopeBodies.refused("the file Ruby gives for its body cannot be read") unless text

      ScopeBodies.read(text, line, name, kind)
    end

    # The reads of a relation or a proxy of the model that may be grouped.
    # A grouped relation answers minimum, maximum, count, and size with a
    # Hash by the group's values, so where the model's default scope, or
    # the scope of an association whose records are the model's, is not
    # shown to give a relation that nothing groups (ScopeBodies, with the
    # model's scopes that are shown), those reads stay untyped: the default
    # scope on the class, its relation, and its proxy, an association's
    # scope on the proxy, which every association of the model shares.
    # @rbs klass: untyped
    # @rbs models: Array[untyped]
    # @rbs root: String
    # @rbs shown: Set[String]
    #: (untyped, Array[untyped], String, Set[String]) -> Array[Hash[Symbol, untyped]]
    def self.grouping(klass, models, root, shown)
      require_relative "scope_bodies"
      texts = {} #: Hash[String, String?]
      entries = [] #: Array[Hash[Symbol, untyped]]
      default = default_scope_reason(klass, root, shown, texts)
      entries << { subject: "grouped relation", reason: "its default scope is not shown to give a relation that nothing groups (#{default}), so it may be grouped, and minimum, maximum, count, and size on the model, its relation, and its associations stay untyped", fix: nil } if default
      found = models.flat_map do |model|
        model.reflect_on_all_associations.filter_map do |reflection|
          next unless reflection.collection? && target?(reflection, klass)

          reason = association_scope_reason(reflection, klass, root, shown, texts)
          reason && "the scope of #{model.name}##{reflection.name} is not shown to give a relation that nothing groups (#{reason})"
        end
      end
      entries << { subject: "grouped proxy", reason: "#{found.first}, so an association of the model may be grouped, and minimum, maximum, count, and size on it stay untyped", fix: nil } if found.any?
      entries
    end

    # Whether the association's records are the model's. A class Ruby
    # cannot load is compared by the name the association gives, and where
    # Active Record cannot give that either, the answer is unknown.
    # @rbs reflection: untyped
    # @rbs klass: untyped
    # @rbs unknown: bool
    #: (untyped, untyped, ?unknown: bool) -> bool
    def self.target?(reflection, klass, unknown: true)
      return false if unreachable?(reflection)

      reflection.klass == klass
    rescue StandardError, LoadError
      begin
        reflection.class_name.to_s.delete_prefix("::") == klass.name
      rescue StandardError, LoadError
        unknown
      end
    end

    # Whether the association goes through one the model does not have.
    # Active Record raises HasManyThroughAssociationNotFoundError on every
    # read of it (check_validity!), so it gives no records, and its klass
    # and class_name raise NoMethodError.
    # @rbs reflection: untyped
    #: (untyped) -> bool
    def self.unreachable?(reflection)
      reflection.through_reflection? && reflection.through_reflection.nil?
    rescue StandardError, LoadError
      false
    end

    # Why the model's default scope is not shown to give an ungrouped
    # relation, nil when it is or when there is none.
    # @rbs klass: untyped
    # @rbs root: String
    # @rbs shown: Set[String]
    # @rbs texts: Hash[String, String?]
    #: (untyped, String, Set[String], Hash[String, String?]) -> String?
    def self.default_scope_reason(klass, root, shown, texts)
      # Active Record calls a default_scope method of the app's own in
      # place of the bodies, the same test it makes.
      return "it is a method of its own" unless ActiveRecord::Base.is_a?(klass.method(:default_scope).owner)

      klass.default_scopes.each do |scope|
        body = scope.scope
        place = body.is_a?(Proc) ? body.source_location : nil
        return "it is not a block, so it gives whatever the object's call gives" unless place

        reason = unshown_reason(read_body([place[0], place[1]], "", :default_scope, texts), shown)
        return reason if reason
      end
      nil
    end

    # Why the scopes an association runs on its records are not shown to
    # give an ungrouped relation, nil when they are or when it has none.
    # A through association runs the scope of each reflection on its way.
    # A scope it calls is the model's own only on a step whose records are
    # the model's; on another step none is taken as shown.
    # @rbs reflection: untyped
    # @rbs klass: untyped
    # @rbs root: String
    # @rbs shown: Set[String]
    # @rbs texts: Hash[String, String?]
    #: (untyped, untyped, String, Set[String], Hash[String, String?]) -> String?
    def self.association_scope_reason(reflection, klass, root, shown, texts)
      steps(reflection).each do |step|
        body = step.scope&.then { written_scope(_1) } or next
        place = body.is_a?(Proc) ? body.source_location : nil
        return "it is not a block, so it gives whatever the object's call gives" unless place

        known = target?(step, klass, unknown: false) ? shown : Set.new
        reason = unshown_reason(read_body([place[0], place[1]], step.name.to_s, :association, texts), known)
        return reason if reason
      end
      nil
    rescue StandardError, LoadError => error
      "Active Record cannot give the associations it reads through (#{error.class})"
    end

    # The block the app wrote for an association's scope. Active Record
    # wraps a block that takes no argument in one of its own, which runs
    # the app's with instance_exec, so the place Ruby gives is the wrapper's.
    # @rbs body: untyped
    #: (untyped) -> untyped
    def self.written_scope(body)
      file, = ActiveRecord::Associations::Builder::Association.method(:build_scope).source_location
      return body unless body.is_a?(Proc) && body.source_location&.first == file && body.binding.local_variable_defined?(:scope)

      written = body.binding.local_variable_get(:scope)
      written.is_a?(Proc) ? written : body
    end

    # The reflection, and for a through one the reflections it goes
    # through and the one it takes its records from, each the same way.
    # @rbs reflection: untyped
    #: (untyped) -> Array[untyped]
    def self.steps(reflection)
      return [reflection].compact unless reflection&.through_reflection?

      [reflection, *steps(reflection.through_reflection), *steps(reflection.source_reflection)].uniq
    end

    # The public methods of each scope's block, for the scopes the model
    # answers: its own and those of its superclasses.
    # @rbs klass: untyped
    #: (untyped) -> Array[Hash[Symbol, untyped]]
    def self.scope_extensions(klass)
      found = {} #: Hash[String, Module?]
      klass.ancestors.reverse_each { SCOPE_EXTENSIONS[_1]&.then { |scopes| found.merge!(scopes) } }
      found.sort.filter_map do |scope, extension|
        next unless extension

        methods = extension.public_instance_methods(false).sort.map { method_fact(_1, false, :public, extension.instance_method(_1)) }
        { scope: scope, defined_methods: methods }
      end
    end

    # The methods a model hands to the target of delegate_missing_to: each
    # public method of the target's class that the model does not answer
    # itself, as Ruby calls method_missing for those only. Only an
    # association to one model names that class; for any other target,
    # untyped says why the model declares none of them.
    # @rbs klass: untyped
    # @rbs untyped: Array[Hash[Symbol, untyped]]
    #: (untyped, Array[Hash[Symbol, untyped]]) -> Array[Hash[Symbol, untyped]]
    def self.missing_delegated(klass, untyped)
      owner = klass.ancestors.find { MISSING_TARGETS.key?(_1) } or return []
      target = MISSING_TARGETS.fetch(owner)
      reflection = klass.reflect_on_association(target.to_sym)
      if reflection.nil? || reflection.polymorphic? || reflection.collection?
        untyped << { subject: "delegate_missing_to #{target}",
                     reason: "the target is not an association to one model, so sigfactory cannot know the methods the model hands it, and a call to one is an error",
                     fix: "declare the methods #{klass.name} hands to #{target} in a signature file under sig/" }
        return []
      end

      other = reflection.klass
      # Rails defines the attribute methods on first use; both sides need
      # theirs to say which methods reach method_missing.
      [klass, other].each(&:define_attribute_methods)
      (other.public_instance_methods - klass.public_instance_methods).sort.map do |name|
        method_fact(name, false, :public, other.instance_method(name))
      end
    end

    # Whether a file outside the app's own directories defines the method.
    # @rbs method: untyped
    # @rbs dirs: Array[String]
    #: (untyped, Array[String]) -> bool
    def self.outside?(method, dirs)
      file = method.source_location&.first
      real = file && real(file)
      !real.nil? && dirs.none? { real.start_with?("#{_1}/") }
    end

    # The classes the types of the models' attributes name, such as
    # ActiveSupport::TimeWithZone for a time in the app's zone. Where no
    # signature declares one, it is read as any class outside the app that
    # the app leans on, so the type sigfactory writes names a class that
    # something declares.
    # @rbs models: Array[Hash[Symbol, untyped]]
    #: (Array[Hash[Symbol, untyped]]) -> Array[String]
    def self.value_classes(models)
      types = models.flat_map { _1[:attributes] + _1[:virtual_attributes] }.flat_map { [_1[:reads], _1[:writes]] }.compact
      types.flat_map { |type| type.scan(/::([A-Z]\w*(?:::[A-Z]\w*)*)/).flatten }.uniq.sort
    end

    # A method as the facts hold it.
    # @rbs name: Symbol | String
    # @rbs singleton: bool
    # @rbs visibility: Symbol | String
    # @rbs method: untyped
    #: (Symbol | String, bool, Symbol | String, untyped) -> Hash[Symbol, untyped]
    def self.method_fact(name, singleton, visibility, method)
      parameters = method.parameters.map { |kind, parameter| parameter ? [kind.to_s, parameter.to_s] : [kind.to_s] }
      { name: name.to_s, singleton: singleton, visibility: visibility.to_s, parameters: parameters }
    end

    # Methods a model answers that no column or association declares a type
    # for: the keys of a store and Active Storage attachments. They are
    # written untyped so a call to one is not reported as a missing method.
    # @rbs klass: untyped
    # @rbs untyped: Array[Hash[Symbol, untyped]]
    #: (untyped, Array[Hash[Symbol, untyped]]) -> Array[String]
    def self.accessors(klass, untyped)
      stored = klass.stored_attributes.flat_map do |store, keys|
        keys.map do |key|
          untyped << { subject: "store accessor #{key}", reason: "the store #{store} declares no type for its keys", fix: nil }
          key.to_s
        end
      end
      # An app without Active Storage loaded has no attachment_reflections.
      attached = klass.try(:attachment_reflections)&.keys&.map(&:to_s) || [] #: Array[String]
      attached.each do |name|
        untyped << { subject: "attachment #{name}", reason: "Active Storage's models are outside app/models, so sigfactory reads none of them", fix: nil }
      end
      (stored + attached).uniq.sort
    end

    # @rbs klass: untyped
    # @rbs column: untyped
    # @rbs keys: Array[String]
    # @rbs untyped: Array[Hash[Symbol, untyped]]
    #: (untyped, untyped, Array[String], Array[Hash[Symbol, untyped]]) -> Hash[Symbol, untyped]
    def self.attribute(klass, column, keys, untyped)
      name = column.name
      type = unwrap(klass.attribute_types.fetch(name))
      type_name = type.class.name.to_s
      # A record read from the database has its key, so a key column reads as present.
      row = { name: name, null: column.null && !keys.include?(name), reads: nil, writes: nil, type: type_name } #: Hash[Symbol, untyped]
      unless name.match?(KEYWORD)
        untyped << { subject: "keyword #{name}", reason: "RBS cannot spell the name as a keyword, so conditions and assignments leave it out", fix: nil }
      end
      if type_name == ENUM_TYPE
        labels = klass.defined_enums.fetch(name).keys
        row[:reads] = labels.map(&:inspect).join(" | ")
        row[:writes] = (labels.map(&:inspect) + labels.map { _1.to_sym.inspect }).join(" | ")
      elsif (declared = DECLARED.fetch(type_name, nil))
        spelled = declared.call(type)
        row[:reads] = spell(spelled.fetch(:reads))
        row[:writes] = spell(spelled.fetch(:writes))
      elsif type_name == TIME_ZONE_CONVERTER && ZONED.include?(type.__getobj__.class.name)
        row[:reads], row[:writes] = IN_ZONE
      elsif (built_in = BUILT_IN.fetch(type_name, nil))
        row[:reads], row[:writes] = built_in
      else
        reason = SHAPELESS.fetch(type_name, nil)
        fix = if reason
          # A serialized column's coder, such as a store's, is what reads it;
          # a type class of its own would replace the coder.
          unless type_name == "ActiveRecord::Type::Serialized"
            "give the attribute a type class of its own (attribute :#{name}, YourType.new), then declare it in config/sigfactory.rb"
          end
        else
          reason = "#{type_name} is a type sigfactory does not know"
          "add to config/sigfactory.rb: Sigfactory.attribute_type #{type_name.inspect}, reads: <class a read returns>, writes: [<classes an assignment accepts>]"
        end
        row[:untyped] = reason
        untyped << { subject: "attribute #{name}", reason: reason, fix: fix }
      end
      row
    end

    # @rbs type: untyped
    #: (untyped) -> untyped
    def self.unwrap(type)
      type = type.cast_type while WRAPPERS.include?(type.class.name)
      type
    end

    # A class, an RBS type string, or an array of either, as one RBS type.
    # @rbs value: untyped
    #: (untyped) -> String
    def self.spell(value)
      case value
      when Module then "::#{value.name}"
      when String then value
      when Array then value.map { spell(_1) }.join(" | ")
      else raise ArgumentError, "config/sigfactory.rb: #{value.inspect} is neither a class nor an RBS type"
      end
    end

    # @rbs klass: untyped
    # @rbs models: Array[untyped]
    # @rbs untyped: Array[Hash[Symbol, untyped]]
    #: (untyped, Array[untyped], Array[Hash[Symbol, untyped]]) -> Array[Hash[Symbol, untyped]]
    def self.associations(klass, models, untyped)
      reflections = klass.reflect_on_all_associations
      # One read of the table's foreign keys serves each belongs_to of the
      # model, and a model with none asks the database nothing.
      checked = [] #: Array[[String, String, String]]
      checked = checked_references(klass) if reflections.any? { _1.macro == :belongs_to }
      reflections.map { association(klass, _1, models, untyped, checked) }
    end

    # The foreign keys of the model's table that the database checks for
    # every row, each as the column, the table it names, and the key
    # there. One that was added with no validation, or that waits for the
    # end of the transaction, can stand beside a row that names no target,
    # and one of several columns is no single key, so those are left out.
    # A database with no foreign keys, or one that cannot list them, gives
    # none.
    # @rbs klass: untyped
    #: (untyped) -> Array[[String, String, String]]
    def self.checked_references(klass)
      keys = klass.connection_pool.with_connection do |connection|
        connection.foreign_keys(klass.table_name) if connection.supports_foreign_keys?
      end #: Array[untyped]?
      (keys || []).filter_map do |key|
        next unless key.column.is_a?(String) && key.primary_key.is_a?(String)
        next unless key.validated? && !key.deferrable

        [key.column, key.to_table.to_s, key.primary_key]
      end
    rescue NotImplementedError
      []
    end

    # Whether a saved record of the model always reads a record through a
    # belongs_to. The database refuses a row whose key is NULL or names no
    # row of the target's table, so the row is there, and the reader finds
    # it when nothing narrows the read: no scope on the association, no
    # default scope on the target, and no type condition, which a subclass
    # that shares its parent's table adds. optional: is not asked, because
    # the database refuses the row either way. A record whose row is not
    # written yet reads nil, and Signatures gives that state its own type.
    # @rbs klass: untyped
    # @rbs reflection: untyped
    # @rbs target: String?
    # @rbs checked: Array[[String, String, String]]
    #: (untyped, untyped, String?, Array[[String, String, String]]) -> bool
    def self.held?(klass, reflection, target, checked)
      return false unless reflection.macro == :belongs_to && target && reflection.scope.nil?

      key = reflection.foreign_key
      return false unless key.is_a?(String)

      column = klass.columns_hash[key] #: untyped
      return false if column.nil? || column.null

      other = reflection.klass
      return false if other.finder_needs_type_condition? || default_scoped?(other)
      # A table of another database can share the name of one here.
      return false unless other.connection_specification_name == klass.connection_specification_name

      # The key the reader looks the target up by. association_primary_key
      # gives the same, and raises where the target has no key.
      read = (reflection.options[:primary_key] || other.primary_key).to_s
      checked.include?([key, other.table_name, read])
    end

    # What Active Record's build_default_scope asks: a scope that a macro,
    # a concern, a parent class, or a gem added, or a default_scope class
    # method that is not Active Record's own.
    # @rbs klass: untyped
    #: (untyped) -> bool
    def self.default_scoped?(klass)
      klass.default_scopes.any? || !ActiveRecord::Base.is_a?(klass.method(:default_scope).owner)
    end

    # @rbs klass: untyped
    # @rbs reflection: untyped
    # @rbs models: Array[untyped]
    # @rbs untyped: Array[Hash[Symbol, untyped]]
    # @rbs checked: Array[[String, String, String]]
    #: (untyped, untyped, Array[untyped], Array[Hash[Symbol, untyped]], Array[[String, String, String]]) -> Hash[Symbol, untyped]
    def self.association(klass, reflection, models, untyped, checked)
      name = reflection.name.to_s
      broken = broken_through(klass, reflection)
      untyped << { subject: "association #{name}", reason: broken, fix: "name an association of #{klass.name} in through:" } if broken
      target = broken ? nil : target_of(reflection, models, untyped)
      collection = reflection.collection?
      if collection && reflection.options[:disable_joins] && target
        untyped << { subject: "association #{name}", reason: "it has disable_joins, so its queries, and #{target}'s own inside its scoping, " \
                                                               "give a relation of a class the signatures do not name, or an array after limit", fix: nil }
      end
      # A broken through association has no source, so no foreign key.
      foreign_key = broken ? [] : reflection.foreign_key #: untyped
      {
        name: name,
        macro: reflection.macro.to_s,
        model: target,
        foreign_key: foreign_key.is_a?(Array) ? foreign_key.map(&:to_s) : foreign_key.to_s,
        optional: optional?(klass, reflection),
        scoped: !reflection.scope.nil?,
        defaulted: reflection.options[:default].is_a?(Proc),
        held: held?(klass, reflection, target, checked),
        collection: collection,
        # A loaded collection whose macro names inverse_of finds by a scan of
        # its records (CollectionAssociation#find), which Signatures reads.
        inverse_of: collection && reflection.options[:inverse_of] ? true : false,
        # Rails defines build_ and create_ for a belongs_to or has_one only
        # unless it is polymorphic (Builder::SingularAssociation).
        polymorphic: reflection.polymorphic? ? true : false,
        # A collection with disable_joins reads through a scope that
        # DisableJoinsAssociationScope builds, a plain relation or a
        # DisableJoinsAssociationRelation, never the association relation.
        disable_joins: collection && reflection.options[:disable_joins] ? true : false,
        ids: collection ? "#{name.singularize}_ids" : nil,
        extensions: extensions(reflection, untyped)
      }
    end

    # Why a through association cannot load, or nil. Rails defines its reader
    # even when through: names no association of the model, and the reader
    # raises HasManyThroughAssociationNotFoundError when it is called, so the
    # association is kept with an untyped target.
    # @rbs klass: untyped
    # @rbs reflection: untyped
    #: (untyped, untyped) -> String?
    def self.broken_through(klass, reflection)
      return nil unless reflection.through_reflection?
      return nil if reflection.through_reflection

      "it goes through #{reflection.options[:through]}, which #{klass.name} does not define, so Rails raises when it is read"
    end

    # The modules an association's proxy extends: the extend option's and
    # the one Rails names for the association's block. One with no name
    # RBS can write is left out, with the reason.
    # @rbs reflection: untyped
    # @rbs untyped: Array[Hash[Symbol, untyped]]
    #: (untyped, Array[Hash[Symbol, untyped]]) -> Array[String]
    def self.extensions(reflection, untyped)
      reflection.extensions.filter_map do |mod|
        next Namespaces::MODULE_NAME.bind_call(mod) if public_constant?(mod)

        untyped << { subject: "association #{reflection.name}", reason: "it extends a module with no name, so its proxy answers none of that module's methods", fix: "name the module with a constant" }
        nil
      end
    end

    # The model an association holds, or nil when it holds one sigfactory
    # cannot name, with the reason recorded.
    # @rbs reflection: untyped
    # @rbs models: Array[untyped]
    # @rbs untyped: Array[Hash[Symbol, untyped]]
    #: (untyped, Array[untyped], Array[Hash[Symbol, untyped]]) -> String?
    def self.target_of(reflection, models, untyped)
      subject = "association #{reflection.name}"
      if reflection.polymorphic?
        untyped << { subject: subject, reason: "a polymorphic association can hold a record of any model", fix: nil }
        return nil
      end
      target = reflection.klass
      return target.name if models.include?(target)

      untyped << { subject: subject, reason: "#{target.name} is not a model sigfactory reads (it is abstract, has no table, or is a gem's that no signature declares)", fix: nil }
      nil
    rescue NameError => e
      untyped << { subject: subject, reason: "its class cannot be loaded: #{e.message}", fix: nil }
      nil
    end

    # @rbs klass: untyped
    # @rbs reflection: untyped
    #: (untyped, untyped) -> bool
    def self.optional?(klass, reflection)
      return reflection.macro == :has_one unless reflection.macro == :belongs_to

      options = reflection.options
      return options[:optional] ? true : false if options.key?(:optional)
      return !options[:required] if options.key?(:required)

      !klass.belongs_to_required_by_default
    end

    # @rbs klass: untyped
    # @rbs untyped: Array[Hash[Symbol, untyped]]
    #: (untyped, Array[Hash[Symbol, untyped]]) -> Array[Hash[Symbol, untyped]]
    def self.enums(klass, untyped)
      klass.defined_enums.filter_map do |name, mapping|
        options = klass.ancestors.lazy.filter_map { ENUM_OPTIONS.dig(_1, name) }.first
        unless options
          untyped << { subject: "enum #{name}", reason: "the model was loaded before sigfactory could read the options of its enum", fix: "do not load models from an initializer" }
          next
        end
        {
          attribute: name,
          plural: name.pluralize,
          values: mapping.keys,
          prefix: affix(options[:prefix], name),
          suffix: affix(options[:suffix], name),
          scopes: options.fetch(:scopes, true) ? true : false,
          instance_methods: options.fetch(:instance_methods, true) ? true : false
        }
      end
    end

    # Reads every class and module the app's own code defines, with what a
    # skeleton signature needs: its shape, not its types. A constant is the
    # app's when an autoloader loads it from one of the app's directories, or
    # when it is a public constant of one of those that names a class or
    # module by its own path, such as Order::Id or a concern's ClassMethods.
    # A method is the app's when its source location is one of the files
    # under those directories.
    class Namespaces
      # @rbs @files: Set[String]
      # @rbs @dirs: Array[String]
      # @rbs @root: String
      # @rbs @real: Hash[String, String?]
      # @rbs @classes: Array[untyped]
      # @rbs @shipped_dirs: Array[String]?
      # @rbs @url_helpers: Hash[String, untyped]
      # @rbs @expected: Set[String]?
      # @rbs @gems: Array[[String, String]]?
      # @rbs @helpers: Set[untyped]?

      VISIBILITIES = %i[public protected private].freeze #: Array[Symbol]

      MODULE_NAME = Module.instance_method(:name) #: UnboundMethod

      # The self of a helper module, which Rails mixes into every view.
      VIEW = "ActionView::Base" #: String

      # @rbs root: String
      # @rbs roots: Array[String]
      def initialize(root, roots) #: void
        @files = roots.flat_map { |dir| Dir.glob("#{dir}/**/*.rb", base: root).filter_map { Reflect.real(File.join(root, _1)) } }.to_set #: Set[String]
        @dirs = roots.map { File.join(root, _1) } #: Array[String]
        @root = root
        @real = {} #: Hash[String, String?]
        @route_extensions = []
        @classes = ObjectSpace.each_object(Class).to_a #: Array[untyped]
        routes = Rails.application.routes
        # The modules Rails includes for the named routes: a controller's
        # answers _path and _url helpers, a mailer's only _url ones. An
        # engine's controller has the engine's, but main_app all the same.
        @url_helpers = { "paths" => routes.url_helpers(true), "urls" => routes.url_helpers(false), "mounted" => routes.mounted_helpers } #: Hash[String, untyped]
      end

      #: () -> Array[Hash[Symbol, untyped]]
      def read
        @route_extensions.clear
        found = {} #: Hash[String, untyped]
        queue = tops
        while (mod = queue.shift)
          name = MODULE_NAME.bind_call(mod)
          next if name.nil? || found.key?(name)

          found[name] = mod
          @route_extensions << name if mod.singleton_class.include?(@url_helpers.fetch("paths"))
          queue.concat(nested(mod))
        end
        found.sort_by(&:first).map { |_, mod| namespace(mod) }
      end

      # The module has no Ruby name. Keep its hosts so the text can
      # distinguish an explicit mixin from one inherited through a parent.
      attr_reader :route_extensions #: Array[String]

      # The constants the app's files set at the top whose value is not a
      # class or module, such as a list in a model's file or a string in an
      # initializer. Their values come from running the app's code, so each
      # is written untyped. Only the files every process of the app loads
      # count: bin/rails sets APP_PATH, and a test run that does not start
      # there has none.
      #: () -> Array[String]
      def values
        config = File.join(@root, "config/")
        Object.constants.sort.filter_map do |constant|
          next if Object.autoload?(constant)

          name = constant.to_s
          file, = Object.const_source_location(name)
          next unless own_file?(file) || (file && real(file)&.start_with?(config))

          name unless Module === Object.const_get(name)
        rescue StandardError, ScriptError
          nil
        end
      end

      # The classes and modules outside the app's own code that the read
      # ones mix in, descend from, or take as their self type, and in turn
      # theirs and the ones that hold them, leaving out what declared
      # names. Each comes with the library that defines it.
      # named adds the classes and modules the app's code names.
      # @rbs read: Array[Hash[Symbol, untyped]]
      # @rbs declared: Set[String]
      # @rbs named: Array[String]
      #: (Array[Hash[Symbol, untyped]], Set[String], ?Array[String]) -> Array[Hash[Symbol, untyped]]
      def outside(read, declared, named = [])
        own = read.to_set { _1[:name] }
        queue = read.flat_map { [_1[:superclass], *_1[:includes], *_1[:extends], _1[:self_type]] }.compact + named
        found = {} #: Hash[String, Hash[Symbol, untyped]]
        while (name = queue.shift)
          next if own.include?(name) || declared.include?(name) || found.key?(name) || app_module?(name, @dirs)

          mod = lookup(name) or next
          described = namespace(mod, outside: true)
          found[name] = { library: library(mod), namespace: described, app_methods: defined_methods([mod], app: true) }
          parts = name.split("::")
          queue.concat([described[:superclass], *described[:includes], *described[:extends]].compact)
          queue.concat((1...parts.size).map { parts.take(_1).join("::") })
        end
        found.sort.map(&:last)
      end

      # The library classes the app's classes stand on, and the view its
      # helpers run in, each with the modules a gem mixes into it that no
      # signature declares, such as a pagination gem's controller methods
      # in ActionController::Base, and the library classes the app mixes a
      # module of its own into: Ruby shows them among the class's own
      # mixins, and the library's signatures cannot know them. The classes
      # and modules of Ruby's own come with them, whatever the app stands
      # on: any code of the app can call what a gem added to Integer.
      # @rbs read: Array[Hash[Symbol, untyped]]
      # @rbs declared: Set[String]
      #: (Array[Hash[Symbol, untyped]], Set[String]) -> Array[Hash[Symbol, untyped]]
      def patches(read, declared)
        own = read.to_set { _1[:name] }
        bases = read.any? { _1[:self_type] == VIEW } ? [VIEW] : [] #: Array[String]
        read.each do |namespace|
          klass = namespace[:superclass] && lookup(namespace[:superclass])
          while klass.is_a?(Class) && klass.name && !klass.equal?(Object) && !klass.equal?(BasicObject)
            bases << klass.name unless own.include?(klass.name)
            klass = klass.superclass || break
          end
        end
        # A module of the app's own that the app mixes into a library class
        # no class of the app stands on, as an initializer does with
        # `ActiveStorage::Attachment.include M`.
        # A class can answer `name` itself, so Module#name gives its name.
        mixed = @classes.filter_map do |klass|
          name = Namespaces::MODULE_NAME.bind_call(klass)
          next unless name && declared.include?(name) && !own.include?(name)

          name if direct(own_mixins(klass)).any? { app_module?(_1) } || !app_methods(klass).empty?
        end
        bases.concat(mixed)
        bases.concat(rubys(declared, own))
        bases.uniq.sort.filter_map { patch_of(_1, declared) }
      end

      # Each loaded class and module a signature declares, by name, with
      # the names of what it and its singleton class are built from. Read
      # before and after a require, it says what the require mixed in.
      # @rbs declared: Set[String]
      #: (Set[String]) -> Hash[String, Set[String]]
      def mixed(declared)
        found = {} #: Hash[String, Set[String]]
        ObjectSpace.each_object(Module) do |mod|
          next if mod.singleton_class?

          name = MODULE_NAME.bind_call(mod)
          next unless name && declared.include?(name)

          found[name] = Set.new([*mod.ancestors, *mod.singleton_class.ancestors].filter_map { MODULE_NAME.bind_call(_1) })
        end
        found
      end

      # The patch of the class or module named, which a signature declares,
      # or nil when it has none. With added, only the mixins among those,
      # and no methods: what one require added after the boot.
      # @rbs name: String
      # @rbs declared: Set[String]
      # @rbs added: Set[String]?
      #: (String, Set[String], ?Set[String]?) -> Hash[Symbol, untyped]?
      def patch_of(name, declared, added = nil)
        klass = lookup(name)
        return nil unless klass.is_a?(Module) && declared.include?(name)

        parent = klass.is_a?(Class) ? klass.superclass : nil
        # A module of the class's own library that no signature declares
        # is the library's inside, not a patch: writing it would only add
        # an untyped skeleton under a namespace the signatures may not
        # declare. A declared one is kept, since a signature can leave out
        # the mixin, as railties' does for Rails::Railtie's
        # `extend Rails::Initializable::ClassMethods`; Signatures drops the
        # ones the signatures already mix in. Reflect's own recorders are
        # mixed in only while it reads the app.
        # Another gem's module under the same root, such as the
        # ActiveJob::ConcurrencyControls that Solid Queue mixes into
        # ActiveJob::Base, is a patch all the same.
        root = "#{name.split("::").first}::"
        owner_library = library(klass)
        ruby = ruby?(name)
        skip = lambda do |mixin|
          mixin.start_with?("Sigfactory::") ||
            # What Ruby mixes into its own classes is its signatures' to
            # say, as Kernel in Object is.
            (ruby && ruby?(mixin)) ||
            (!declared.include?(mixin) && mixin.start_with?(root) && !app_module?(mixin) && ((found = lookup(mixin)).nil? || library(found) == owner_library))
        end
        # A class that prepends a module comes after it among its own
        # ancestors.
        includes = direct(klass.ancestors.drop_while { !_1.equal?(klass) }.drop(1) - (parent&.ancestors || [])).reject(&skip)
        # A module prepended to the singleton comes before it.
        # The class above BasicObject's singleton is Class, and a
        # module's is Module: what those mix in is theirs.
        above = klass.is_a?(Class) ? parent ? parent.singleton_class.ancestors : Class.ancestors : Module.ancestors
        extends = direct(klass.singleton_class.ancestors - [klass.singleton_class] - above).reject(&skip)
        prepends = direct(prepended(klass)).reject(&skip)
        none = [] #: Array[Hash[Symbol, untyped]]
        methods = added ? none : app_methods(klass)
        library = added ? none : library_methods(klass)
        if added
          includes = includes.select { added.include?(_1) }
          extends = extends.select { added.include?(_1) }
          prepends = prepends.select { added.include?(_1) }
        end
        return nil if includes.empty? && extends.empty? && prepends.empty? && methods.empty? && library.empty?

        { name: name, kind: klass.is_a?(Class) ? "class" : "module", library: library(klass), includes: includes, extends: extends, prepends: prepends, methods: methods, library_methods: library,
          # A class of Ruby's own has no library to name: what it has
          # beyond Ruby's is what libraries added.
          ruby: ruby,
          # Where a signature may declare one of those methods: Ruby's
          # ancestors for an instance method; for a class method, the
          # classes above it and the modules it extends.
          ancestors: names_of(klass.ancestors), superclasses: names_of(klass.is_a?(Class) ? klass.ancestors.grep(Class) : [klass]), extended: names_of(klass.singleton_class.ancestors.grep_v(Class)) }
      end

      # The loaded classes and modules of Ruby's own that a signature
      # declares, by name. A gem adds methods to them, as Active Support
      # does to Integer and to Module, and the app can too. Ruby's own
      # signatures cannot know those, and they close each class: a call to
      # an added method would be a missing method.
      # @rbs declared: Set[String]
      # @rbs own: Set[String]
      #: (Set[String], Set[String]) -> Array[String]
      def rubys(declared, own)
        ObjectSpace.each_object(Module).filter_map do |mod|
          next if mod.singleton_class?

          name = Namespaces::MODULE_NAME.bind_call(mod)
          name if name && declared.include?(name) && !own.include?(name) && ruby?(name) && Reflect.public_constant?(mod)
        end
      end

      # Whether the class or module named is Ruby's own: no file but one
      # Ruby ships sets its constant or the constant of a namespace around
      # it. A class written in C has no file, or line 0 of whatever was
      # loading then: the ruby command or the main script for Ruby's own,
      # and the gem's compiled file for a gem's. One a gem writes in C
      # under its own module, such as a parser's node, is the gem's, since
      # a file of the gem sets that module.
      # @rbs name: String
      #: (String) -> bool
      def ruby?(name)
        parts = name.split("::")
        (1..parts.size).all? do |size|
          file, line = Object.const_source_location(parts.take(size).join("::"))
          file.nil? || shipped?(file) || (line == 0 && gem_of(file).nil?)
        end
      rescue NameError
        false
      end

      # Whether Ruby ships the file: its prelude, its library, or a gem
      # that comes with Ruby by default, such as Bundler or did_you_mean,
      # whichever version of it the bundle picked. What such a file adds
      # to a class of Ruby's is Ruby's inside, not something a library
      # added.
      # @rbs file: String
      #: (String) -> bool
      def shipped?(file)
        return true if file.start_with?("<internal:")

        real = real(file) or return false
        shipped_dirs.any? { real.start_with?(_1) }
      end

      #: () -> Array[String]
      def shipped_dirs
        @shipped_dirs ||= begin
          library = RbConfig::CONFIG.values_at("rubylibdir", "sitelibdir", "vendorlibdir").compact
          names = Gem::Specification.default_stubs.to_set(&:name)
          gems = Gem.loaded_specs.values.select { names.include?(_1.name) }.map(&:full_gem_path)
          (library + gems).filter_map { Reflect.real(_1) }.map { "#{_1}/" }
        end
      end

      # The methods the app's own files define on a library class, as an
      # initializer does in `ActiveSupport.on_load(:active_storage_blob) do`
      # or a file in lib/ that reopens the class: the library's signatures
      # cannot know them.
      # @rbs klass: untyped
      #: (untyped) -> Array[Hash[Symbol, untyped]]
      def app_methods(klass)
        [[klass, false], [klass.singleton_class, true]].flat_map do |owner, singleton|
          names = owner.public_instance_methods(false) + owner.protected_instance_methods(false) + owner.private_instance_methods(false)
          names.sort.filter_map do |name|
            method = owner.instance_method(name)
            # A prepended module's methods are listed as the class's own.
            next unless method.owner.equal?(owner)

            file, = method.source_location
            next unless file && app_file?(file)

            visibility = owner.private_method_defined?(name) ? :private : owner.protected_method_defined?(name) ? :protected : :public
            Reflect.method_fact(name, singleton, visibility, method)
          end
        end
      end

      # The public methods a library class defines on itself, as
      # class_attribute or `class << self; delegate` do, which its signature
      # may leave out, as the collection's ActiveSupport::CurrentAttributes
      # leaves out `set`. Signatures writes the ones no signature declares.
      # @rbs klass: untyped
      #: (untyped) -> Array[Hash[Symbol, untyped]]
      def library_methods(klass)
        [[klass, false], [klass.singleton_class, true]].flat_map do |owner, singleton|
          owner.public_instance_methods(false).sort.filter_map do |name|
            # RBS gives new from initialize.
            next if name.start_with?("_") || (singleton && %i[new allocate].include?(name))

            # A module prepended to the class can define the method too,
            # as Reflect's own recorder does for delegate_missing_to: the
            # class's own definition is the one below it.
            method = owner.instance_method(name) #: untyped
            method = method.super_method while method && !method.owner.equal?(owner)
            next unless method

            # A method written in C or in a file Ruby ships is Ruby's,
            # which RBS's core declares and which differs between Ruby
            # versions; one of a standard library is the Steepfile's to name.
            # An alias of a method written in C or in the prelude has the
            # same place, and anyone can have written it, as Active
            # Support writes String#starts_with?: where it is Ruby's own,
            # RBS declares it and Signatures leaves it out. An alias of a
            # method in a library Ruby ships stays Ruby's: those libraries
            # alias their own methods more often than their signatures say.
            file, = method.source_location
            next if file.nil? || file.start_with?("<internal:") ? method.original_name == method.name : app_file?(file) || shipped?(file)

            Reflect.method_fact(name, singleton, :public, method)
          end
        end
      end

      # @rbs modules: Array[untyped]
      #: (Array[untyped]) -> Array[String]
      def names_of(modules) = (modules - RECORDERS).filter_map { Namespaces::MODULE_NAME.bind_call(_1) }.uniq

      # The modules a class mixes in itself: Ruby puts the ones it prepends
      # before it among its ancestors, and the ones it includes after it.
      # @rbs klass: untyped
      #: (untyped) -> Array[untyped]
      def own_mixins(klass)
        prepended(klass) + klass.ancestors.drop_while { !_1.equal?(klass) }.drop(1) - (klass.superclass&.ancestors || [])
      end

      # @rbs klass: untyped
      #: (untyped) -> Array[untyped]
      def prepended(klass) = klass.ancestors.take_while { !_1.equal?(klass) }

      # Whether the module named is one the app's own files define, in one
      # of dirs. A module in an autoloaded directory that Reflect does not
      # read, as one the autoloaders ignore, is read from its source.
      # @rbs name: String
      # @rbs dirs: Array[String]
      #: (String, ?Array[String]) -> bool
      def app_module?(name, dirs = [@root])
        file, = Object.const_source_location(name)
        !file.nil? && app_file?(file, dirs)
      rescue NameError
        false
      end

      # Whether the file is one of the app's own, in one of dirs, outside
      # vendor/.
      # @rbs file: String
      # @rbs dirs: Array[String]
      #: (String, ?Array[String]) -> bool
      def app_file?(file, dirs = [@root])
        real = real(file)
        !real.nil? && dirs.any? { real.start_with?("#{_1}/") } && !real.start_with?("#{@root}/vendor/")
      end

      # The name of the class or module a constant means where it is
      # written, as Ruby looks it up: in the classes and modules around it,
      # innermost first, then in the ancestors of the innermost one and at
      # the top; each later part of a path is looked up in the one before.
      # A path that ends in a value, such as Options::DEFAULT, means the
      # module that holds the value, whose signature declares it. nil when
      # it means none, or something that is not a named class or module.
      # A path that ends in `[number]`, as Outline.indexed writes a
      # superclass such as `ActiveRecord::Migration[8.0]`, means the class
      # the class it names gives for that number: the class statement makes
      # the same call when its file loads, and only the booted app knows
      # its answer (Active Record's is a class of Migration::Compatibility).
      # @rbs path: String
      # @rbs nesting: Array[String]
      #: (String, Array[String]) -> String?
      def resolve(path, nesting)
        if (indexed = path.match(/\A(?<path>.+)\[(?<number>[0-9][0-9_]*(?:\.[0-9_]+)?)\]\z/))
          base = resolve(indexed[:path], nesting) or return nil
          klass = lookup(base)
          number = indexed[:number]
          return nil unless klass.is_a?(Class) && klass.respond_to?(:[])

          given = klass.public_send(:[], number.include?(".") ? Float(number) : Integer(number)) #: untyped
          return Class === given && (name = MODULE_NAME.bind_call(given)) ? name : nil
        end
        head, *rest = path.delete_prefix("::").split("::")
        return nil unless head

        value =
          if path.start_with?("::")
            Object.const_get(head, false)
          else
            # A class or module around it that the booted app has not
            # loaded, as one in a file nothing requires, holds no constant
            # there: Ruby would go on to the next one, and to the top.
            scopes = nesting.filter_map { lookup(_1) }

            around = scopes.find { _1.const_defined?(head, false) }
            around ? around.const_get(head, false) : (scopes.first || Object).const_get(head)
          end
        holder = nil #: Module?
        rest.each do |segment|
          return nil unless Module === value && value.const_defined?(segment, false)

          holder = value
          value = value.const_get(segment, false)
        end
        value = holder unless Module === value
        Module === value && (name = MODULE_NAME.bind_call(value)) ? name : nil
      rescue StandardError, ScriptError
        nil
      end

      # What the views of each of the app's controllers and mailers answer,
      # by the owner whose view it is:
      # the helper modules its helper module mixes in that are the app's, by
      # the names given, or that no signature declares, such as a gem's
      # `turbo_frame_tag`, and the methods helper_method defines on the
      # helper modules of the class and its superclasses. A gem's helper is
      # in every view of the classes that mix it in, and in no other, so
      # it goes with the app's own rather than onto ActionView::Base.
      # @rbs helpers: Set[String]
      # @rbs own: Set[String]
      # @rbs declared: Set[String]?
      #: (Set[String], Set[String], Set[String]?) -> Array[Hash[Symbol, untyped]]
      def views(helpers, own, declared)
        holders = @classes.select { !_1.singleton_class? && _1.respond_to?(:_helpers) }
        generated = holders.map(&:_helpers).to_set
        gem = ->(name) { declared && !own.include?(name) && !declared.include?(name) && !name.start_with?("Sigfactory::") }
        # Rails mixes the app's helpers into a gem's controller too, as
        # into any class that inherits from ActionController::Base, but the
        # gem's templates call none of them, so only the app's own classes
        # say what a helper's views answer.
        holders.filter_map { (name = MODULE_NAME.bind_call(_1)) && app_module?(name) ? [name, _1] : nil }.map do |owner, klass|
          ancestors = klass._helpers.ancestors
          # The helper modules Rails makes for helper_method are told by
          # their methods below, not as a gem's. The helpers keep the order
          # Ruby looks them up in, nearest first: where two define a name,
          # the view answers the nearer one's.
          names = ancestors.filter_map do |mod|
            name = MODULE_NAME.bind_call(mod)
            name if name && (helpers.include?(name) || (!generated.include?(mod) && gem.(name)))
          end.uniq
          methods = ancestors.select { generated.include?(_1) }.flat_map do |mod|
            mod.public_instance_methods(false).map { Reflect.method_fact(_1, false, "public", mod.instance_method(_1)) }
          end
          { owner: "::#{owner}", helpers: names, helper_methods: methods.uniq { _1[:name] }.sort_by { _1[:name] } }
        end.sort_by { _1[:owner] }
      rescue StandardError, ScriptError
        []
      end

      # Whether the name is a class or module the process holds by it.
      # @rbs name: String
      #: (String) -> bool
      def holds?(name) = !lookup(name).nil?

      # The concerns the named concern depends on, which a class that
      # includes it includes first (ActiveSupport::Concern#append_features)
      # and which the concern keeps out of its own ancestors till then:
      # transitively, each before the ones that depend on it, as the
      # include puts them. One with no name RBS can write is left out, as
      # a mixin with no name is.
      # @rbs name: String
      #: (String) -> Array[String]
      def concern_dependencies(name)
        found = [] #: Array[String]
        add_dependencies(lookup(name), found)
        found
      end

      # @rbs mod: untyped
      # @rbs found: Array[String]
      #: (untyped, Array[String]) -> void
      def add_dependencies(mod, found)
        return unless mod.is_a?(Module) && mod.instance_variable_defined?(:@_dependencies)

        listed = mod.instance_variable_get(:@_dependencies) #: Array[untyped]
        listed.each do |dependency|
          add_dependencies(dependency, found)
          named = Reflect.public_constant?(dependency) && MODULE_NAME.bind_call(dependency)
          found << named if named && !found.include?(named)
        end
      end

      # A require can load the module without mixing it into the adapter.
      #: () -> bool
      def rspec_mocks?
        adapter = lookup("RSpec::Core::MockingAdapters::RSpec")
        methods = lookup("RSpec::Mocks::ExampleMethods")
        !!(adapter && methods && adapter.include?(methods))
      end

      # The modules an object is extended with, by name, beyond what its
      # class brings: Rake's main, for one, is extended with Rake's DSL.
      # @rbs object: untyped
      #: (untyped) -> Array[String]
      def extended(object)
        singleton = object.singleton_class
        direct(singleton.ancestors.take_while { !_1.equal?(object.class) } - [singleton])
      end

      private

      # What the autoloaders load from the app's directories. A directory
      # with no file of its own is a namespace Zeitwerk makes, and is here too.
      #: () -> Array[untyped]
      def tops
        cpaths = Rails.autoloaders.flat_map do |loader|
          raise "sigfactory reads the app's classes through Zeitwerk's Loader#all_expected_cpaths, which this Zeitwerk lacks; update zeitwerk" unless loader.respond_to?(:all_expected_cpaths)

          loader.all_expected_cpaths.filter_map { |path, cpath| cpath if cpath != "Object" && inside?(path) }
        end
        @expected = cpaths.to_set #: Set[String]?
        cpaths.uniq.sort.filter_map { named(Object.const_get(_1), _1) } + extra_tops
      end

      # The classes and modules a file the autoloaders load defines at the
      # top beside the one its name says, as `class LoginError <
      # StandardError; end` above a controller: Zeitwerk does not expect
      # them, yet they are there once the file is loaded.
      #: () -> Array[untyped]
      def extra_tops
        expected = @expected || Set.new
        Object.constants.sort.filter_map do |constant|
          name = constant.to_s
          next if expected.include?(name) || Object.autoload?(constant)

          file, = Object.const_source_location(name)
          next unless own_file?(file)

          named(Object.const_get(name), name)
        rescue StandardError, ScriptError
          nil
        end
      end

      # The classes and modules in one the app reads. In a gem's namespace
      # that the app opens too, as with a lib/<gem>/ directory of its own,
      # a module the gem defines is the gem's, unless the app's files define
      # a method in it: it is read from outside, with its methods, and not
      # as the app's, whose methods it has none of. In the app's own class,
      # a module that Rails makes, such as an association's extension, is
      # the app's.
      # @rbs mod: untyped
      #: (untyped) -> Array[untyped]
      def nested(mod)
        expected = @expected || Set.new
        shared = library_module?(mod.name)
        loadable(mod).filter_map do |name, value|
          path = "#{mod.name}::#{name}"
          found = named(value, path)
          found if found && (!shared || expected.include?(path) || !library_module?(path) || reopened?(found))
        end
      end

      # Whether the app's files define a method in the class or module.
      # @rbs mod: untyped
      #: (untyped) -> bool
      def reopened?(mod)
        [mod, mod.singleton_class].any? do |owner|
          (owner.instance_methods(false) + owner.private_instance_methods(false)).any? do |name|
            file, = owner.instance_method(name).source_location
            file && app_file?(file)
          end
        end
      end

      # Whether the class or module named is first defined in a file outside
      # the app, as a gem's is.
      # @rbs name: String
      #: (String) -> bool
      def library_module?(name)
        file, = Object.const_source_location(name)
        !file.nil? && !file.empty? && !app_file?(file)
      rescue StandardError, ScriptError
        false
      end

      # The constants of the module with their values, sorted by name,
      # leaving out each one that cannot load: a gem's autoload under a
      # namespace the app opens can require a library the bundle does not
      # hold, and such a constant is the gem's, not the app's.
      # @rbs mod: untyped
      #: (untyped) -> Array[[Symbol, untyped]]
      def loadable(mod)
        mod.constants(false).sort.filter_map do |name|
          [name, mod.const_get(name, false)]
        rescue StandardError, ScriptError
          nil
        end
      end

      # The value when it is a class or module whose name is the path: not an
      # alias of one named elsewhere. A constant can hold any object, one
      # that answers neither is_a? nor name among them, so the value is
      # asked nothing itself.
      # @rbs value: untyped
      # @rbs path: String
      #: (untyped, String) -> untyped
      def named(value, path) = Module === value && MODULE_NAME.bind_call(value) == path ? value : nil

      # @rbs path: String
      #: (String) -> bool
      def inside?(path)
        real = real(path) or return false
        @dirs.any? { real == _1 || real.start_with?("#{_1}/") }
      end

      # @rbs path: String?
      #: (String?) -> bool
      def own_file?(path)
        return false unless path

        real = real(path)
        !real.nil? && @files.include?(real)
      end

      # @rbs path: String
      #: (String) -> String?
      def real(path) = @real.fetch(path) { @real[path] = Reflect.real(path) }

      # @rbs mod: untyped
      # @rbs outside: bool
      #: (untyped, ?outside: bool) -> Hash[Symbol, untyped]
      def namespace(mod, outside: false)
        klass = Class === mod
        # A library module can define a name method of its own, so the name
        # is the one Ruby gave it.
        name = MODULE_NAME.bind_call(mod) #: String
        # An anonymous superclass, such as the one Data.define returns, has
        # no name RBS can write, so the class stands on the nearest named one
        # and takes the anonymous ones' members as its own.
        chain = [mod] #: Array[untyped]
        stop = klass ? mod.superclass : nil #: untyped
        while stop && MODULE_NAME.bind_call(stop).nil?
          chain << stop
          stop = stop.superclass
        end
        # A module that Object itself mixes in cannot have Object for its
        # self, which RBS gives a module that names none: the two would be
        # each other's ancestors. Ruby's own Kernel names BasicObject.
        self_type = if klass then nil
                    elsif outside then Object.include?(mod) ? "BasicObject" : nil
                    else self_type(mod)
                    end
        # A view answers the route helpers, so a helper module may call them.
        # Rails includes them in each controller class it makes, not in
        # ActionController::Base, so a concern may call them when every
        # class that includes it has them.
        view = if self_type == VIEW
                 "paths"
               elsif self_type && (holders = @classes.select { !_1.singleton_class? && _1 < mod }).any?
                 @url_helpers.find { |_, helpers| holders.all? { _1.include?(helpers) } }&.first
               end
        {
          name: name,
          kind: klass ? "class" : "module",
          superclass: stop.nil? || stop.equal?(Object) ? nil : MODULE_NAME.bind_call(stop),
          includes: direct(mod.ancestors.drop_while { !_1.equal?(mod) }.drop(1) - (stop&.ancestors || [])),
          extends: direct(mod.singleton_class.ancestors - [mod.singleton_class] - (klass ? stop.singleton_class : Module).ancestors),
          self_type: self_type,
          constants: loadable(mod).reject { |constant, value| named(value, "#{name}::#{constant}") }.map { _1.first.to_s },
          # A gem's module that the app opens too keeps the gem's methods,
          # as one read from outside does.
          defined_methods: defined_methods(chain, anywhere: outside || library_module?(name)),
          gem_methods: outside || !library_module?(name) ? [] : gem_methods(chain),
          record: record(mod),
          url_helpers: outside ? nil : @url_helpers.find { |_, helpers| mod.include?(helpers) }&.first || view,
          generated_methods: outside ? [] : generated(mod),
          mailer_actions: outside ? [] : mailer_actions(mod),
          mailer_prefixes: outside ? [] : mailer_prefixes(mod),
          prepends: direct(prepended(mod))
        }
      end

      # The class or module of the name, nil when there is none or the name
      # is not its own.
      # @rbs name: String
      #: (String) -> untyped
      def lookup(name)
        value = Object.const_get(name)
        # Through Module's own methods, so a constant that stands in for
        # another, such as a deprecated one, answers for itself and warns
        # nothing.
        Module === value && MODULE_NAME.bind_call(value) == name ? value : nil
      rescue NameError, LoadError
        nil
      end

      # The gem that defines the class or module, by where its constant was
      # first set; for a file of Ruby's own library, the feature that file
      # belongs to, the shortest path above it that is a file of its own,
      # with "-" for "/", as RBS names its standard libraries: net/http.rb
      # and net/http/requests.rb are both net-http.
      # @rbs mod: untyped
      #: (untyped) -> String?
      def library(mod)
        name = MODULE_NAME.bind_call(mod) or return nil
        file = Object.const_source_location(name)&.first
        # Active Support's class_methods sets ClassMethods in its own file,
        # so the methods say where such a module comes from.
        if file&.end_with?("/active_support/concern.rb")
          file = mod.instance_methods(false).filter_map { mod.instance_method(_1).source_location&.first }.first || file
        end
        real = file && real(file) or return nil
        gem = gem_of(real)
        # Zeitwerk sets the module of a directory with no file of its own,
        # which says nothing of the gem that the directory belongs to.
        return nil if gem == "zeitwerk" && !name.start_with?("Zeitwerk")
        return gem if gem

        lib = Reflect.real(RbConfig::CONFIG["rubylibdir"])
        return nil unless lib && real.start_with?("#{lib}/")

        parts = real.delete_prefix("#{lib}/").delete_suffix(".rb").split("/")
        feature = (1..parts.size).map { parts.take(_1) }.find { File.file?(File.join(lib, "#{_1.join("/")}.rb")) }
        feature&.join("-")
      end

      # The loaded gem the file belongs to.
      # @rbs file: String
      #: (String) -> String?
      def gem_of(file)
        real = real(file) or return nil
        gems = @gems ||= Gem.loaded_specs.values.filter_map do |spec|
          path = Reflect.real(spec.full_gem_path)
          [spec.name, "#{path}/"] if path #: [String, String]?
        end
        gems.find { |_, dir| real.start_with?(dir) }&.first
      end

      # The methods Rails generates for a class that is not a model, which
      # writes its models' own: instance methods by the rule of
      # Reflect.generated, except the ones the route helpers bring, and class
      # methods defined on the class itself that its superclass does not
      # answer. A CurrentAttributes class answers each public method of its
      # instance through method_missing, so those are class methods too.
      # @rbs mod: untyped
      #: (untyped) -> Array[Hash[Symbol, untyped]]
      def generated(mod)
        return [] unless mod.is_a?(Class) && !(defined?(ActiveRecord::Base) && mod < ActiveRecord::Base)

        instance = Reflect.generated(mod, @dirs) { |_, owner| @url_helpers.values.any? { _1 <= owner } }
        instance + Reflect.generated_class_methods(mod, @dirs) + forwarded(mod) + identifiers(mod)
      end

      # Action Cable defines each identifier the connection declares with
      # identified_by on every channel instance as it subscribes, so a
      # channel answers current_user. Nothing defines it on the class.
      # @rbs mod: untyped
      #: (untyped) -> Array[Hash[Symbol, untyped]]
      def identifiers(mod)
        return [] unless defined?(ActionCable::Channel::Base) && mod < ActionCable::Channel::Base

        connection = ActionCable.server.config.connection_class&.call
        return [] unless connection.respond_to?(:identifiers)

        connection.identifiers.map(&:to_s).sort.reject { mod.method_defined?(_1) || mod.private_method_defined?(_1) }.map do |name|
          parameters = [] #: Array[untyped]
          { name: name, singleton: false, visibility: "public", parameters: parameters }
        end
      rescue StandardError, ScriptError
        []
      end

      # @rbs mod: untyped
      #: (untyped) -> Array[Hash[Symbol, untyped]]
      def forwarded(mod)
        return [] unless defined?(ActiveSupport::CurrentAttributes) && mod < ActiveSupport::CurrentAttributes

        (mod.public_instance_methods - ActiveSupport::CurrentAttributes.public_instance_methods).sort.filter_map do |name|
          next if mod.singleton_class.method_defined?(name)

          Reflect.method_fact(name, true, "public", mod.instance_method(name))
        end
      end

      # Only Rails knows the lookup order, including inherited views.
      #: (untyped) -> Array[String]
      def mailer_prefixes(mod)
        return [] unless defined?(ActionMailer::Base) && mod < ActionMailer::Base
        return [] unless %i[method_missing respond_to_missing? action_methods].all? { mod.method(_1).owner == ActionMailer::Base.singleton_class }

        mod._prefixes
      end

      # A mailer answers each of its actions as a class method that returns
      # the delivery, through method_missing. Rails decides which methods
      # are actions.
      # @rbs mod: untyped
      #: (untyped) -> Array[Hash[Symbol, untyped]]
      def mailer_actions(mod)
        return [] unless defined?(ActionMailer::Base) && mod < ActionMailer::Base

        mod.action_methods.sort.filter_map do |name|
          # A real class method wins before method_missing can run.
          next if mod.singleton_class.method_defined?(name) || mod.singleton_class.private_method_defined?(name)

          Reflect.method_fact(name, true, "public", mod.instance_method(name))
        end
      end

      # The modules among the ancestors that no other of them brings in, in
      # the order they were mixed in. The ancestors come without the
      # superclass's, which also holds what a gem prepends to Object or to
      # Module. A module only Rails can name, such as a model's generated
      # attribute methods, is a private constant and is left out.
      # @rbs ancestors: Array[untyped]
      #: (Array[untyped]) -> Array[String]
      def direct(ancestors)
        # A module with no name, such as the one a Rails engine's `helpers`
        # gives, cannot be written, so it covers none of what it includes.
        modules = (ancestors - RECORDERS).reject { _1.is_a?(Class) }.select { |mod| Reflect.public_constant?(mod) }
        modules.reject { |mod| modules.any? { !_1.equal?(mod) && _1.include?(mod) } }.reverse.map { MODULE_NAME.bind_call(_1) }
      end

      # Every class that includes the module descends from this one, and
      # this one does not include it: RBS counts a self type among the
      # module's ancestors, so a class that includes the module cannot be
      # its self type. A module that something extends has no one class for
      # self.
      # @rbs mod: untyped
      #: (untyped) -> String?
      def self_type(mod)
        # A view class Rails builds for a controller or a mailer, as eager
        # loading or a call of view_context_class does, includes the
        # helpers too. It is where they run, so it holds no helper away
        # from the view.
        view = lookup(VIEW)
        holders = @classes.select { _1 < mod && !(view && _1 < view) }
        # Rails mixes the app's helpers into every view through a module,
        # never into a class of the app's, so a view is their self.
        return VIEW if holders.empty? && helper?(mod)
        # A helper that a class includes too runs in a view and in that
        # class, which share no class but Object.
        return nil if holders.empty? || holders.any?(&:singleton_class?) || helper?(mod)

        common = holders.first
        common = common.superclass until common.nil? || holders.all? { _1 <= common }
        common = common.superclass while common && (common.name.nil? || common < mod)
        common.nil? || common.equal?(Object) || common.equal?(BasicObject) ? nil : common.name
      end

      # Whether the helper module of a controller's or a mailer's views
      # mixes the module in.
      # @rbs mod: untyped
      #: (untyped) -> bool
      def helper?(mod)
        helpers = @helpers ||= @classes.select { !_1.singleton_class? && _1.respond_to?(:_helpers) }.flat_map { _1._helpers.ancestors }.to_set
        helpers.include?(mod)
      end

      # The methods of a gem's module that the app opens which no file of
      # the app defines, as "name" or "self.name": the gem's own, which the
      # skeleton declares and which are no methods of the app's to decide.
      # @rbs chain: Array[untyped]
      #: (Array[untyped]) -> Array[String]
      def gem_methods(chain)
        key = ->(method) { "#{"self." if method[:singleton]}#{method[:name]}" }
        (defined_methods(chain, anywhere: true).map(&key) - defined_methods(chain, app: true).map(&key)).sort
      end

      # The methods the chain defines in the app's own files, or anywhere.
      # app takes every file under the app's root for the app's own, also
      # one the autoloaders do not read, such as an initializer: the checker
      # may read any of them.
      # @rbs chain: Array[untyped]
      # @rbs anywhere: bool
      # @rbs app: bool
      #: (Array[untyped], ?anywhere: bool, ?app: bool) -> Array[Hash[Symbol, untyped]]
      def defined_methods(chain, anywhere: false, app: false)
        found = {} #: Hash[[bool, Symbol], Hash[Symbol, untyped]]
        chain.each do |owner|
          [[owner, false], [owner.singleton_class, true]].each do |holder, singleton|
            VISIBILITIES.each do |visibility|
              holder.public_send(:"#{visibility}_instance_methods", false).each do |name|
                method = holder.instance_method(name) #: untyped
                # A module the app prepends can define the method too, and
                # the question is who wrote the class's own definition,
                # which is the one below it.
                method = method.super_method while app && method && !method.owner.equal?(holder)
                next unless method

                file = method.source_location&.first
                next unless anywhere || (app ? !file.nil? && app_file?(file) : own_file?(file))

                entry = {
                  name: name.to_s, singleton: singleton, visibility: visibility.to_s,
                  parameters: method.parameters.map { |kind, parameter| parameter ? [kind.to_s, parameter.to_s] : [kind.to_s] }
                } #: Hash[Symbol, untyped]
                # As in Definitions.reads, a source rules out C methods and
                # an instruction sequence rules out a Ruby body, even one
                # with a destructured (and thus anonymous) argument.
                if !anywhere && !app && !singleton && file && name.to_s.match?(/\A[a-z_]\w*=\z/) &&
                   method.owner.equal?(holder) && method.original_name == name &&
                   method.arity == 1 && method.parameters == [[:req]] &&
                   defined?(RubyVM::InstructionSequence) && !RubyVM::InstructionSequence.of(method)
                  entry[:attribute_writer] = true
                end
                found[[singleton, name]] ||= entry
              end
            end
          end
        end
        found.values.sort_by { [_1[:singleton] ? 1 : 0, _1[:name]] }
      end

      # @rbs mod: untyped
      #: (untyped) -> Hash[Symbol, untyped]?
      def record(mod)
        return nil unless mod.is_a?(Class)

        # The RBS of a Data class's singleton has no members, though Ruby's
        # does.
        record = mod #: untyped
        if mod < Data
          { kind: "data", fields: record.members.map(&:to_s), keyword_init: nil }
        elsif mod < Struct
          { kind: "struct", fields: record.members.map(&:to_s), keyword_init: record.keyword_init? }
        end
      end
    end

    # What the loaded app answers about each name sigfactory asks about: the
    # classes and modules the app's own signature files declare, and the
    # methods and constants they declare of each. A class or module is
    # looked up one segment at a time, each in the one before alone, so a
    # name the app does not define is not found through an ancestor, as
    # Object.const_get("A::String") finds ::String.
    class Answers
      # @rbs @request: Hash[String, Hash[String, untyped]]
      # @rbs @modules: Array[untyped]?

      # What a lookup gives when loading the constant raised.
      UNLOADABLE = Object.new.freeze #: Object

      # The names of the classes and modules a name of the app's is looked
      # up in, and the methods and constants asked about each.
      # @rbs request: Hash[String, Hash[String, untyped]]
      def initialize(request) #: void
        @request = request
        @modules = nil #: Array[untyped]?
      end

      #: () -> Array[Hash[Symbol, untyped]]
      def read = @request.sort.map { |name, asked| answer(name, asked) }

      private

      # @rbs name: String
      # @rbs asked: Hash[String, untyped]
      #: (String, Hash[String, untyped]) -> Hash[Symbol, untyped]
      def answer(name, asked)
        instance = asked.fetch("instance") #: Array[String]
        singleton = asked.fetch("singleton") #: Array[String]
        constants = asked.fetch("constants") #: Array[String]
        none = [] #: Array[String]
        ancestors = asked.fetch("ancestors") ? none : nil
        found = lookup(name)
        unless Module === found
          return { name: name, kind: found.equal?(UNLOADABLE) ? "unloadable" : "missing", superclass: nil, ancestors: ancestors, singleton_ancestors: ancestors,
                   method_missing: false, singleton_method_missing: false, descendants: false,
                   instance_methods: instance.to_h { [_1, nil] }, singleton_methods: singleton.to_h { [_1, nil] }, constants: constants.to_h { [_1, false] } }
        end

        define_attribute_methods(found)
        below = modules.select { _1 < found }
        {
          name: name,
          kind: found.is_a?(Class) ? "class" : "module",
          superclass: superclass_of(found),
          ancestors: ancestors && names(found.ancestors),
          singleton_ancestors: ancestors && names(found.singleton_class.ancestors),
          method_missing: missing?(found.ancestors),
          singleton_method_missing: missing?(found.singleton_class.ancestors),
          descendants: !below.empty?,
          instance_methods: instance.to_h { [_1, reply(found, _1, false, below)] },
          singleton_methods: singleton.to_h { [_1, reply(found, _1, true, below)] },
          constants: constants.to_h { [_1, constant?(found, _1)] }
        }
      end

      # The class or module of the name, nil when the app defines none, and
      # UNLOADABLE when loading it raised.
      # @rbs name: String
      #: (String) -> untyped
      def lookup(name)
        found = Object #: untyped
        name.split("::").each do |segment|
          return nil unless Module === found && found.const_defined?(segment, false)

          found = found.const_get(segment, false)
        end
        Module === found ? found : nil
      rescue StandardError, ScriptError
        UNLOADABLE
      end

      # Every module and class in the process, read once: a method missing
      # on one may be defined below it.
      #: () -> Array[untyped]
      def modules = @modules ||= ObjectSpace.each_object(Module).to_a

      # A model defines the methods of its attributes on first use; the
      # answer is about the model as a record of it sees it.
      # @rbs mod: untyped
      #: (untyped) -> void
      def define_attribute_methods(mod)
        return unless defined?(ActiveRecord::Base) && ActiveRecord::Base > mod

        mod.define_attribute_methods if !mod.abstract_class? && mod.table_exists?
      end

      # A class can override name, so it is read as Module defines it.
      # @rbs mod: untyped
      #: (untyped) -> String?
      def name_of(mod) = Module.instance_method(:name).bind_call(mod)

      # The names of the named modules, without the ones Reflect itself
      # prepends to record what Rails keeps no record of.
      # @rbs modules: Array[untyped]
      #: (Array[untyped]) -> Array[String]
      def names(modules) = (modules - RECORDERS).filter_map { name_of(_1) }

      # The nearest named superclass: an anonymous one, such as the one
      # Data.define makes, has no name a signature can write.
      # @rbs mod: untyped
      #: (untyped) -> String?
      def superclass_of(mod)
        return nil unless mod.is_a?(Class)

        parent = mod.superclass
        while parent
          name = name_of(parent)
          return name if name

          parent = parent.superclass || break
        end
        nil
      end

      # Whether one of the ancestors below Object defines method_missing:
      # BasicObject's raises, and a gem's on Object or Kernel would make
      # every class answer every name.
      # @rbs ancestors: Array[untyped]
      #: (Array[untyped]) -> bool
      def missing?(ancestors)
        ancestors.take_while { !_1.equal?(Object) && !_1.equal?(BasicObject) }.any? do
          _1.method_defined?(:method_missing, false) || _1.private_method_defined?(:method_missing, false)
        end
      end

      # The method of the name on one side, "below" when the class or
      # module has none but one below it does, and nil otherwise. Class#new
      # hands its arguments to initialize, so its parameters are those.
      # @rbs mod: untyped
      # @rbs name: String
      # @rbs singleton: bool
      # @rbs below: Array[untyped]
      #: (untyped, String, bool, Array[untyped]) -> (Hash[Symbol, untyped] | String | nil)
      def reply(mod, name, singleton, below)
        holder = singleton ? mod.singleton_class : mod
        visibility = %w[public protected private].find { holder.public_send(:"#{_1}_method_defined?", name) }
        unless visibility
          return below?(mod, name, singleton, below) ? "below" : nil
        end

        method = holder.instance_method(name)
        method = mod.instance_method(:initialize) if singleton && name == "new" && method.owner.equal?(Class)
        Reflect.method_fact(name, singleton, visibility, method)
      end

      # Whether a class or module that descends from the given one or
      # includes it defines the method. A module's singleton methods reach
      # nothing that includes it, and a class's reach only its subclasses.
      # @rbs mod: untyped
      # @rbs name: String
      # @rbs singleton: bool
      # @rbs below: Array[untyped]
      #: (untyped, String, bool, Array[untyped]) -> bool
      def below?(mod, name, singleton, below)
        return false if singleton && !mod.is_a?(Class)

        below.any? do |lower|
          next false if singleton && (!lower.is_a?(Class) || lower.singleton_class?)

          holder = singleton ? lower.singleton_class : lower
          holder.method_defined?(name) || holder.private_method_defined?(name)
        end
      end

      # A constant the class or module reaches by its own name: its own, or
      # an ancestor's below Object, as Ruby finds A::B.
      # @rbs mod: untyped
      # @rbs name: String
      #: (untyped, String) -> bool
      def constant?(mod, name)
        [mod, *mod.ancestors.take_while { !_1.equal?(Object) }].any? { _1.const_defined?(name, false) }
      rescue NameError
        false
      end
    end

    # @rbs option: untyped
    # @rbs name: String
    #: (untyped, String) -> String?
    def self.affix(option, name)
      return nil unless option

      option == true ? name : option.to_s
    end

    # Scopes are the class methods `scope` defined. An enum's own scopes are
    # the enum's, so they are left out.
    # @rbs klass: untyped
    # @rbs enums: Array[Hash[Symbol, untyped]]
    #: (untyped, Array[Hash[Symbol, untyped]]) -> Array[String]
    def self.scopes(klass, enums)
      named = klass.methods.select do |name|
        method = klass.method(name)
        file, = method.source_location
        file&.end_with?("active_record/scoping/named.rb") && method.owner.singleton_class?
      end
      enum_scopes = enums.select { _1[:scopes] }.flat_map do |enum|
        enum[:values].flat_map do |label|
          base = "#{enum[:prefix]&.then { "#{_1}_" }}#{label.gsub(/[\W&&[:ascii:]]+/, "_")}#{enum[:suffix]&.then { "_#{_1}" }}"
          [base, "not_#{base}"]
        end
      end
      (named.map(&:to_s) - enum_scopes).sort
    end
  end
end
