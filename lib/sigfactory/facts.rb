# frozen_string_literal: true
# rbs_inline: enabled

require "json"
require "rbs"
require_relative "inputs"

module Sigfactory
  # What Reflect read from a booted app, or what the text of a project
  # with no Rails app says, as typed values. JSON from
  # .sigfactory/facts.json is parsed and checked here, once; everything after
  # trusts these types and never loads Rails.
  # read_from says which: "app" for a booted app, "text" for a project
  # whose code sigfactory reads and never runs, where the parts that only a
  # booted Rails app answers are empty.
  Facts = Data.define(
    :read_from, #: String
    :ruby, #: String
    :rails, #: String
    :inputs, #: Inputs
    :route_extensions, #: Array[String]
    :route_helpers, #: Array[String]
    :routes, #: Array[Facts::Route]
    :namespaces, #: Array[Facts::Namespace]
    :constants, #: Array[String]
    :models, #: Array[Facts::Model]
    :tableless, #: Array[Facts::Tableless]
    :unloaded, #: Array[String]
    :outside, #: Array[Facts::Outside]?
    :referenced, #: Array[Facts::Reference]?
    :indexed, #: Hash[String, String]
    :delegate_links, #: Hash[String, String]
    :installations, #: Hash[String, String]
    :libraries, #: Facts::Libraries?
    :bodies, #: Array[Facts::Body]?
    :typed_methods, #: Array[Facts::TypedMethod]?
    :expansions, #: Hash[String, Array[Hash[String, String]]]?
    :patches, #: Array[Facts::Patch]
    :views, #: Array[Facts::View]
    :controllers, #: Array[Facts::Controller]
    :templates, #: Array[Facts::Template]
    :config_options, #: Array[String]
    :load_hooks, #: Array[Facts::LoadHook]
    :answers, #: Array[Facts::Answer]
    :types_from_bodies, #: bool
    :check_templates, #: bool
    :check_tests, #: bool
    :check_db, #: bool
    :check_tasks, #: bool
    :check_scripts, #: bool
    :check_config, #: bool
    :spec_constants, #: bool
    :untyped_constants, #: Array[String]
    :anonymous_concerns, #: Array[Facts::AnonymousConcern]
    :application_object, #: Facts::ApplicationObject?
    :test_libraries, #: Array[Facts::TestLibrary]?
    :rake_files #: Facts::RakeFiles?
  )

  class Facts
    # The facts format. A change that an older sigfactory cannot read raises it.
    FORMAT = 73 #: Integer

    # A route either names a call at its source line or says why it cannot.
    Route = Data.define(
      :lines, #: Integer
      :path, #: String?
      :line, #: Integer?
      :controller, #: String
      :action, #: String
      :reason #: String?
    )

    # How the facts were read: by booting the app, or from the text alone.
    READ_FROM = %w[app text].freeze #: Array[String]

    # The JSON is not facts this sigfactory can read.
    class Invalid < StandardError; end

    # The kinds Method#parameters gives a parameter.
    PARAMETER_KINDS = %w[req opt rest keyreq key keyrest block nokey].freeze #: Array[String]

    VISIBILITIES = %w[public protected private].freeze #: Array[String]

    # One parameter as Method#parameters gives it; name is nil where Ruby
    # gives none, as for an attribute writer's.
    Parameter = Data.define(
      :kind, #: String
      :name #: String?
    )

    # A method the app's own files define, by its source location.
    Method = Data.define(
      :name, #: String
      :singleton, #: bool
      :visibility, #: String
      :parameters, #: Array[Parameter]
      :attribute_writer #: bool
    )

    class Method
      # @rbs name: String
      # @rbs singleton: bool
      # @rbs visibility: String
      # @rbs parameters: Array[Parameter]
      # @rbs attribute_writer: bool
      #: (name: String, singleton: bool, visibility: String, parameters: Array[Parameter], ?attribute_writer: bool) -> void
      def initialize(name:, singleton:, visibility:, parameters:, attribute_writer: false) = super

      # The method as facts.json writes it, each parameter as
      # Method#parameters gives it.
      #: () -> Hash[Symbol, untyped]
      def to_json_value
        row = to_h.merge(parameters: parameters.map { [_1.kind, _1.name].compact })
        row.delete(:attribute_writer) unless attribute_writer
        row
      end
    end

    # A Data or a Struct class: its fields are its members, in order.
    # keyword_init is Struct's keyword_init?: true takes keywords only,
    # false positions only, and nil either; a Data class always takes either.
    Record = Data.define(
      :kind, #: String
      :fields, #: Array[String]
      :keyword_init #: bool?
    )

    # A class or module the app's own code defines. superclass is the
    # nearest named one, nil for Object; includes and extends are the
    # modules it mixes in directly, in the order Ruby mixed them in; a
    # module's self_type is the nearest class that every class including it
    # descends from, nil when that is Object or when something extends it.
    # url_helpers is "paths" when it includes the app's _path and _url
    # helpers, "urls" when it includes only the _url ones, as a mailer does,
    # and "mounted" when it includes only the mounted helpers, such as
    # main_app, as an engine's controller does.
    # generated_methods are what Rails gives a class that is not a model and
    # no library signature can know, and mailer_actions are a mailer's
    # actions, which the class answers too.
    Namespace = Data.define(
      :name, #: String
      :kind, #: String
      :superclass, #: String?
      :includes, #: Array[String]
      :extends, #: Array[String]
      :self_type, #: String?
      :constants, #: Array[String]
      :defined_methods, #: Array[Method]
      :record, #: Record?
      :url_helpers, #: String?
      :generated_methods, #: Array[Method]
      :mailer_actions, #: Array[Method]
      :mailer_prefixes, #: Array[String]
      :prepends, #: Array[String]
      :gem_methods #: Array[String]
    )

    class Namespace
      # gem_methods are, for a gem's module that the app opens, the
      # methods of defined_methods that no file of the app defines, as
      # "name" or "self.name".

      # Whether the gem, not a file of the app, defines the method.
      # @rbs method: Method
      #: (Method) -> bool
      def gem_method?(method) = gem_methods.include?("#{"self." if method.singleton}#{method.name}")

      # Whether the class or module includes or prepends the module named.
      # @rbs name: String
      #: (String) -> bool
      def mixes_in?(name) = includes.include?(name) || prepends.include?(name)
    end

    # One column. reads is what a read returns and writes what an assignment
    # or a query condition accepts, both as RBS; nil when untyped says why.
    Attribute = Data.define(
      :name, #: String
      :null, #: bool
      :reads, #: String?
      :writes, #: String?
      :type, #: String
      :untyped #: String?
    )

    # model is nil when sigfactory cannot name the model it holds; the model's
    # untyped list says why. ids is the ids reader of a collection.
    # extensions are the modules its proxy extends, by name. inverse_of says
    # a collection's macro names its inverse, so a loaded proxy finds by a
    # scan of its records. defaulted says a belongs_to takes a lambda as its
    # default, which Rails runs on the record.
    # held says a saved record always reads a record through a belongs_to:
    # the database refuses a row without the target, and nothing narrows
    # the read. polymorphic says a belongs_to names no one target model,
    # so Rails defines no build_ or create_ method for it. disable_joins
    # says a collection reads its records with a query per step of its
    # through chain, so its queries do not give the association relation.
    Association = Data.define(
      :name, #: String
      :macro, #: String
      :model, #: String?
      :foreign_key, #: String | Array[String]
      :optional, #: bool
      :scoped, #: bool
      :defaulted, #: bool
      :held, #: bool
      :collection, #: bool
      :inverse_of, #: bool
      :polymorphic, #: bool
      :disable_joins, #: bool
      :ids, #: String?
      :extensions #: Array[String]
    )

    # plural is the class method that returns the mapping.
    Enum = Data.define(
      :attribute, #: String
      :plural, #: String
      :values, #: Array[String]
      :prefix, #: String?
      :suffix, #: String?
      :scopes, #: bool
      :instance_methods #: bool
    )

    # A model class of the app's whose table does not exist in the database
    # Reflect read, so it has no columns to read.
    Tableless = Data.define(
      :name, #: String
      :table #: String
    )

    # The public methods of the module a scope's block makes, which extends
    # the relation the scope returns.
    ScopeExtension = Data.define(
      :scope, #: String
      :defined_methods #: Array[Method]
    )

    # What the booted app answers about one class or module that the app's
    # own signature files name, as sigfactory asked. kind is "class" or
    # "module"; "missing" when the loaded app defines no class or module
    # of the name; and "unloadable" when loading it raised, so the app
    # cannot say. superclass is the nearest named one. ancestors and
    # singleton_ancestors are the names of the named ones, of the class or
    # module and of its singleton class, nil when sigfactory did not ask for
    # them: it asks only when a signature mixes a module in. method_missing and
    # singleton_method_missing say whether it or an ancestor below Object
    # defines method_missing, on that side. descendants says whether a
    # class or module descends from it or includes it. Each method asked
    # about is the method; "below" when it has none of the name but a
    # class or module that descends from it or includes it does; or nil.
    # Each constant asked about is whether it or an ancestor below Object
    # defines it. The names asked about are the keys, so the answers keep
    # the request they answer.
    Answer = Data.define(
      :name, #: String
      :kind, #: String
      :superclass, #: String?
      :ancestors, #: Array[String]?
      :singleton_ancestors, #: Array[String]?
      :method_missing, #: bool
      :singleton_method_missing, #: bool
      :descendants, #: bool
      :instance_methods, #: Hash[String, Method | "below" | nil]
      :singleton_methods, #: Hash[String, Method | "below" | nil]
      :constants #: Hash[String, bool]
    )

    class Answer
      # The answer as facts.json writes it.
      #: () -> Hash[Symbol, untyped]
      def to_json_value
        to_h.merge(instance_methods: Answer.replies_value(instance_methods), singleton_methods: Answer.replies_value(singleton_methods))
      end

      # @rbs replies: Hash[String, Method | "below" | nil]
      #: (Hash[String, Method | "below" | nil]) -> Hash[String, untyped]
      def self.replies_value(replies) = replies.transform_values { _1.is_a?(Method) ? _1.to_json_value : _1 }
    end

    # A constant the app's checked code names that nothing sigfactory read
    # defines, as written, with the names of the classes and modules
    # lexically around it, innermost first. sigfactory asked the booted app
    # what each means, and the outside ones it means are described.
    # A class or module that the checked code defines and no signature
    # declares is asked about too, from the top (`::Name`): the code may
    # reopen one of a library.
    Reference = Data.define(
      :path, #: String
      :nesting #: Array[String]
    )

    # The standard libraries sigfactory asked the booted app about, by the
    # names RBS ships their signatures under; the ones the app can call,
    # because it has loaded a file of the library or its bundle holds the
    # gem; and, of those, the ones whose signatures sigfactory read when it
    # asked, so the classes they declare were among the declared ones: the
    # Steepfile named it, a collection locked it, or sigfactory read it
    # because earlier facts said the app can call it.
    Libraries = Data.define(
      :asked, #: Array[String]
      :loaded, #: Array[String]
      :read #: Array[String]
    )

    # What the booted app says of one method of a library that a shipped
    # contract stands on: the def with this key in this file of the gem,
    # the digest of its body, and whether Ruby runs it.
    #   active     the owner answers the name with this def
    #   displaced  another definition answers: a prepended module, a def
    #              of another file, or another def of the name in the file
    #   missing    the bundle has no such gem, or the app no such value
    #   unwritten  the gem has no such file, or the file no such def
    #   unloaded   the app cannot load the owner
    #   unread     the def holds syntax the digest form does not know
    #   unsettled  the key names no owner that Ruby can be asked about
    # detail says what was found where the state is not active. version is
    # nil for a gem the bundle does not hold, and digest is nil where no
    # def was read.
    Body = Data.define(
      :gem, #: String
      :version, #: String?
      :path, #: String
      :key, #: String
      :digest, #: String?
      :state, #: String
      :detail #: String?
    )

    BODY_STATES = %w[active displaced missing unloaded unread unsettled unwritten].freeze #: Array[String]

    # What the booted app holds of a method of a library that a shipped
    # contract types. state is "defined" where the owner defines the name
    # itself, "absent" where it does not, and "unloaded" where the app
    # cannot load the owner. gem and path name the file the definition is
    # written in: a gem and the path in it, or no gem and the path from
    # the app's folder, or neither. ahead lists what answers the name in
    # place of the owner for something that has the owner. defined_as says
    # what stands on the line Ruby names as the definition's source
    # location: "def" for a def of the name, "statement" for another
    # statement, such as a `delegate` call, whose digest is defined_by,
    # "generated" for a line inside the body of a def that defines the
    # method when it runs, as `class_eval` with `__FILE__` and `__LINE__`
    # names such a line, with that def's key (as Bodies writes it) in
    # defined_by,
    # "unread" where the line cannot be read, and "none" where the owner
    # does not define the name. reads is the instance variable the method
    # reads when it is Ruby's own attribute reader, as attr_reader and
    # attr_internal make one, and nil for any other method. parameters
    # are the def's, as Method#parameters gives them, for a class the
    # library made for a value of the app, whose own facts hold no
    # methods; nil for any other owner, whose facts hold them.
    TypedMethod = Data.define(
      :owner, #: String
      :name, #: String
      :state, #: String
      :gem, #: String?
      :path, #: String?
      :defined_as, #: String
      :defined_by, #: String?
      :reads, #: String?
      :ahead, #: Array[Facts::Ahead]
      :parameters #: Array[Parameter]?
    )

    class TypedMethod
      # @rbs owner: String
      # @rbs name: String
      # @rbs state: String
      # @rbs gem: String?
      # @rbs path: String?
      # @rbs defined_as: String
      # @rbs defined_by: String?
      # @rbs reads: String?
      # @rbs ahead: Array[Facts::Ahead]
      # @rbs parameters: Array[Parameter]?
      #: (owner: String, name: String, state: String, gem: String?, path: String?, defined_as: String, defined_by: String?, reads: String?, ahead: Array[Facts::Ahead], ?parameters: Array[Parameter]?) -> void
      def initialize(owner:, name:, state:, gem:, path:, defined_as:, defined_by:, reads:, ahead:, parameters: nil) = super

      # The answer as facts.json writes it: parameters only where the
      # answer has them.
      #: () -> Hash[Symbol, untyped]
      def to_json_value
        written = to_h.merge(ahead: ahead.map(&:to_h)) #: Hash[Symbol, untyped]
        given = parameters
        given ? written.merge(parameters: given.map { [_1.kind, _1.name].compact }) : written.except(:parameters)
      end

    end

    TYPED_STATES = %w[absent defined unloaded].freeze #: Array[String]

    DEFINITIONS = %w[def statement generated unread none].freeze #: Array[String]

    # The keys a value the booted app gave for a template of a contract
    # (Reflect::EXPANSIONS) can fill, each with its form: a scope and a
    # singular are parts of a method's name, and a model and a listed
    # class are class names, as is an application. A value holds the keys
    # of its expansion.
    EXPANSION_KEYS = {
      "scope" => /\A[a-z_]\w*\z/, "model" => /\A[A-Z]\w*(?:::[A-Z]\w*)*\z/,
      "listed" => /\A[A-Z]\w*(?:::[A-Z]\w*)*\z/, "singular" => /\A[a-z_]\w*\z/,
      "application" => /\A[A-Z]\w*(?:::[A-Z]\w*)*\z/, "accessor" => /\A[a-z_]\w*\z/,
      "names" => /\A(?::[a-z_]\w*|"[a-z_]\w*")(?: \| (?::[a-z_]\w*|"[a-z_]\w*"))*\z/,
      "statement" => /\A[a-z_]\w*[?!]?\z/, "strategy" => /\A[a-z_]\w*\z/, "definition" => /\A[A-Z]\w*(?:::[A-Z]\w*)*\z/, "table" => /\A[A-Z]\w*(?:::[A-Z]\w*)*\z/
    }.freeze #: Hash[String, Regexp]

    # A class or module that answers a name ahead of another. name is nil
    # for one with no name, as a singleton class has none. kind is
    # "class", "module", or "singleton".
    Ahead = Data.define(
      :name, #: String?
      :kind #: String
    )

    AHEAD_KINDS = %w[class module singleton].freeze #: Array[String]

    # A class or module outside the app's own code that one of the app's
    # mixes in, descends from, takes as its self type, or names, or that
    # holds one of those, which the signatures the app read when sigfactory asked did
    # not declare: its shape as Ruby reports it, every method it defines
    # itself, wherever the file. library names the gem that defines it, or
    # for a file of Ruby's own library the path under it with "-" for "/",
    # as RBS names its standard libraries; nil when it is neither.
    # app_methods are the ones of those methods that a file of the app
    # defines, as an initializer does: the checker may read their bodies,
    # and it never reads the body of a method the library wrote.
    Outside = Data.define(
      :library, #: String?
      :namespace, #: Namespace
      :app_methods #: Array[Method]
    )

    class Outside
      # @rbs library: String?
      # @rbs namespace: Namespace
      # @rbs app_methods: Array[Method]
      #: (library: String?, namespace: Namespace, ?app_methods: Array[Method]) -> void
      def initialize(library:, namespace:, app_methods: []) = super

      # Whether a file of the app defines the method.
      # @rbs singleton: bool
      # @rbs name: String
      #: (bool, String) -> bool
      def app_method?(singleton, name) = app_methods.any? { _1.singleton == singleton && _1.name == name }
    end

    # A name ActiveSupport.on_load takes, with the one class or module it
    # ran its blocks on, which is their self.
    LoadHook = Data.define(
      :name, #: String
      :base #: String
    )

    # A module with no name that extends ActiveSupport::Concern, such as one
    # a method makes with Module.new, by where its included block is
    # written: a path from the root and the line. Hosts are the classes
    # Ruby ran the block on, which is its self there; nil where the booted
    # app does not settle them, as when a module or a class with no name
    # takes the concern.
    AnonymousConcern = Data.define(
      :path, #: String
      :line, #: Integer
      :hosts #: Array[String]?
    )

    # The object Rails.application holds where it answers methods of its
    # own, as `class << Rails.application` gives it: the named class it is
    # an instance of, and the public methods the object itself answers,
    # with the parameters Ruby gives them. Its singleton class is a
    # subclass of that class, which Signatures writes in RBS alone as
    # APPLICATION_OBJECT, a name no Ruby code can hold.
    ApplicationObject = Data.define(
      :superclass, #: String
      :defined_methods #: Array[Method]
    )

    APPLICATION_OBJECT = "Sigfactory::ApplicationObject" #: String

    # A file a test helper of the app requires by a literal name, which the
    # app's boot need not load: the helper, the gem the file is in, nil
    # where it is in none, and why Reflect did not require it, or the class
    # of what the require raised. Otherwise Reflect required it once every
    # other fact was read, and the modules asked about that answered from
    # then on are described as outside ones, and so are the classes and
    # modules the checked code names that answer only once it is. A spec
    # group module that is a concern records the concerns it depends on,
    # which Ruby keeps out of its ancestors until a class includes it:
    # each group module with those modules, transitively, in the order an
    # include puts them in, the nearest last (group_dependencies).
    # The patch bodies and method answers are from the child, after all
    # the helper requires. They cannot replace a method the app boot saw.
    TestLibrary = Data.define(
      :feature, #: String
      :helper, #: String
      :gem, #: String?
      :skipped, #: String?
      :error, #: String?
      :modules, #: Array[String]
      :group_modules, #: Array[String]
      :group_bodies, #: Array[Body]
      :patch_bodies, #: Array[Body]
      :patch_methods, #: Array[TypedMethod]
      :group_dependencies, #: Hash[String, Array[String]]
      :outside, #: Array[Outside]
      :named, #: Array[Outside]
      :patches #: Array[Patch]
    )

    # The facts with the outside classes and modules of the test libraries
    # among the outside ones, less the ones the boot read already: the
    # ones the checked code names, and the modules asked about where a
    # spec group can include them.
    # @rbs groups: bool
    #: (groups: bool) -> Facts
    def tested(groups:)
      libraries = test_libraries or return self
      known = (outside || []).to_set { _1.namespace.name }
      added = libraries.flat_map { groups ? [*_1.outside, *_1.named] : _1.named }.reject { known.include?(_1.namespace.name) }.uniq { _1.namespace.name }
      added.empty? ? self : with(outside: [*outside, *added])
    end

# How the app's Rake files run, where the checked files hold one (a
# `.rake` file or a Rakefile): Rake loads each with `load`, so its top
# level runs on Ruby's main object, which Rake's own file extends with
# its DSL. The app's boot does not load Rake, so Reflect required it
# once every other fact was read, in a child that cannot reach a
# database, and kept the modules main is extended with from then on
# (extends), with the classes and modules those mix in and the ones the
# checked code names that answer only once Rake is loaded (outside).
# gem is the gem that holds the file, nil where none does, and skipped
# or error say why Reflect did not require it, or what the require
# raised; then extends and outside are empty.
RakeFiles = Data.define(
  :gem, #: String?
  :skipped, #: String?
  :error, #: String?
  :extends, #: Array[String]
  :outside #: Array[Outside]
)

# The facts with the outside classes and modules Rake's load gives
# among the outside ones, less the ones the boot read already.
#: () -> Facts
def raked
  found = rake_files or return self
  known = (outside || []).to_set { _1.namespace.name }
  added = found.outside.reject { known.include?(_1.namespace.name) }.uniq { _1.namespace.name }
  added.empty? ? self : with(outside: [*outside, *added])
end

    # The modules the test libraries answer for, in their order.
    #: () -> Array[String]
    def test_modules = (test_libraries || []).flat_map(&:modules)

    # What the test libraries' requires mixed into classes that were there
    # before them, in their order.
    #: () -> Array[Patch]
    def test_patches = (test_libraries || []).flat_map(&:patches)

    # A class of a library the app stands on, with the modules a gem mixes
    # into it, by name, that no signature declares: the ones it includes,
    # extends, and prepends; the gem or standard library that defines it, as
    # Outside names one; the methods the app's own files define on it;
    # the public methods the library defines on the class itself; and where
    # a signature may declare those: its ancestors for an instance method,
    # and for a class method the classes above it and the modules it
    # extends. A class or module of Ruby's own that a signature declares
    # is one too, whether or not the app stands on it: ruby says so, kind
    # says which of the two it is, and its methods are the ones a file
    # outside Ruby defines on it, as Active Support does on Integer.
    Patch = Data.define(
      :name, #: String
      :kind, #: String
      :library, #: String?
      :includes, #: Array[String]
      :extends, #: Array[String]
      :prepends, #: Array[String]
      :defined_methods, #: Array[Method]
      :library_methods, #: Array[Method]
      :ruby, #: bool
      :ancestors, #: Array[String]
      :superclasses, #: Array[String]
      :extended #: Array[String]
    )

    class Patch
      # The patch as facts.json writes it.
      #: () -> Hash[Symbol, untyped]
      def to_json_value
        { name: name, kind: kind, library: library, includes: includes, extends: extends, prepends: prepends, methods: defined_methods.map(&:to_json_value),
          library_methods: library_methods.map(&:to_json_value), ruby: ruby, ancestors: ancestors, superclasses: superclasses, extended: extended }
      end
    end
    
    # What the views of a controller or a mailer answer besides ActionView::Base:
    # the app's helper modules they mix in, by name, nearest first, and the
    # methods helper_method hands them from the controller. owner is the
    # controller or the mailer, as "::Name".
    View = Data.define(
      :owner, #: String
      :helpers, #: Array[String]
      :helper_methods #: Array[Method]
    )

    # Something sigfactory leaves untyped, why, and what the app can do about
    # it. A class or module of a library that no signature the app reads
    # declares names the library, so a reader can group them: there are
    # hundreds where the app reads no RBS collection, and none is the app's
    # to do.
    Untyped = Data.define(
      :subject, #: String
      :reason, #: String
      :fix, #: String?
      :library #: String?
    )

    # A callback of a model that runs before its row is written: its chain
    # and kind (`validate`, `before`), the condition it is when it is one
    # (`if` or `unless`), and either the method of the record it names or
    # the place of its block in the app's code.
    Callback = Data.define(
      :chain, #: String
      :kind, #: String
      :condition, #: String?
      :method, #: String?
      :path, #: String?
      :line #: Integer?
    )

    # Where a method is written: a path under the app's root, and a line.
    Place = Data.define(
      :path, #: String
      :line #: Integer
    )

    # What runs on a model's record before its row is written: the
    # callbacks the booted class holds, and where the app's code defines
    # each instance method, so a call on self in that code finds its def.
    Unsaved = Data.define(
      :callbacks, #: Array[Callback]
      :defined #: Hash[String, Place]
    )

    # A before_action of a controller, as the chain holds it: the method
    # it names, or nil for a block; the actions Rails resolved only: to,
    # or nil when every action runs it; the actions except: names; and
    # whether another condition (if: or unless:) decides it as well.
    ActionCallback = Data.define(
      :method, #: String?
      :only, #: Array[String]?
      :except, #: Array[String]
      :conditional #: bool
    )

    # A controller or a mailer that the app defines: the actions Rails
    # runs on it, its before_action callbacks in the order the chain runs
    # them, where each instance method is written in the app's code, and
    # whether code of its own can run once an action has raised (a
    # rescue_from handler or an around callback). Left out, that is taken
    # to be so, which is what a caller that does not ask can assume.
    Controller = Data.define(
      :name, #: String
      :actions, #: Array[String]
      :callbacks, #: Array[ActionCallback]
      :defined, #: Hash[String, Place]
      :after_raise #: bool
    )

    class Controller
      # @rbs name: String
      # @rbs actions: Array[String]
      # @rbs callbacks: Array[ActionCallback]
      # @rbs defined: Hash[String, Place]
      # @rbs after_raise: bool
      #: (name: String, actions: Array[String], callbacks: Array[ActionCallback], defined: Hash[String, Place], ?after_raise: bool) -> void
      def initialize(name:, actions:, callbacks:, defined:, after_raise: true) = super
    end

    # A template of the app, as its handler compiled it in the booted app:
    # its path under the root, its handler and format, the controller or
    # mailer whose views its folder makes it (nil when none is), the owners
    # whose views it runs in (none: the view of no one owner), and for a
    # partial whose owners come from what renders it, each template path or
    # owner that renders it, the text of its strict
    # locals comment, for a partial with none the bare names it reads that
    # its view does not answer, which are its locals and so untyped, and
    # either the Ruby the handler wrote, with the template's lines, or why
    # it is unread. streamed holds the owners, renderers, and locals the
    # template has once the partials Turbo's stream actions render are
    # counted, where those differ: they hold only where the shipped
    # contract on turbo-rails stands, which the app's answers decide.
    # unrendered holds the views of a partial whose owners come from what
    # renders it, where no render counts: they hold where the shipped
    # contract on actionview does not stand.
    Template = Data.define(
      :default_render, #: Array[String]
      :path, #: String
      :handler, #: String
      :format, #: String?
      :owner, #: String?
      :owners, #: Array[String]
      :rendered_by, #: Array[String]?
      :locals, #: String?
      :undeclared_locals, #: Array[String]?
      :streamed, #: Reading?
      :unrendered, #: Reading?
      :code, #: String?
      :unread #: String?
    )

    # The views of a template where other renders count than the ones
    # Reflect reads by default: once Turbo's stream actions count, or once
    # no render does.
    Reading = Data.define(
      :owners, #: Array[String]
      :rendered_by, #: Array[String]?
      :undeclared_locals #: Array[String]?
    )

    class Template
      #: () -> Hash[Symbol, untyped]
      def to_h = super.merge(streamed: streamed&.to_h, unrendered: unrendered&.to_h)

      # The template as it is where the stream actions render in the view
      # they are called from.
      #: () -> Template
      def streaming
        found = streamed or return self
        with(owners: found.owners, rendered_by: found.rendered_by, undeclared_locals: found.undeclared_locals, streamed: nil, unrendered: nil)
      end

      # The template as it is where no render counts: a partial that a
      # template or a controller renders runs in views that are not known,
      # so the checker does not read it, for the reason why. The view of no
      # one owner would refuse each method that only those views answer.
      # @rbs why: String
      #: (String) -> Template
      def unrendering(why)
        return with(streamed: nil) unless unrendered

        with(owners: [], rendered_by: nil, undeclared_locals: nil, streamed: nil, unrendered: nil, code: nil,
             unread: "#{why}, so the views that render it are not known")
      end
    end

    # The class or module whose method a model's class answers a name with:
    # the model's own or a superclass's (singleton), or a module the model
    # extends.
    MethodOwner = Data.define(
      :owner, #: String
      :singleton #: bool
    )

    # One model. accessors are methods it answers with no declared type, such
    # as the keys of a store; untyped says why each is so. attributes are
    # the columns; virtual_attributes are the attributes with no column,
    # which a record reads and assigns but a query cannot name. relation_methods
    # and proxy_methods are the class methods the app's own files define
    # that its relation and its association proxy answer by calling them,
    # and class_method_owners names, for each of them, whose method it is.
    # generated_methods are the instance methods Rails generates for it, such
    # as has_secure_password's, by their shape.
    # unsaved is what runs on its record before the row is written.
    Model = Data.define(
      :name, #: String
      :superclass, #: String
      :table, #: String
      :primary_key, #: String | Array[String] | nil
      :path, #: String
      :attributes, #: Array[Attribute]
      :virtual_attributes, #: Array[Attribute]
      :aliases, #: Hash[String, String]
      :associations, #: Array[Association]
      :enums, #: Array[Enum]
      :scopes, #: Array[String]
      :scope_extensions, #: Array[ScopeExtension]
      :relation_methods, #: Array[Method]
      :proxy_methods, #: Array[Method]
      :class_method_owners, #: Hash[String, MethodOwner]
      :generated_methods, #: Array[Method]
      :accessors, #: Array[String]
      :unsaved, #: Unsaved
      :untyped #: Array[Untyped]
    )

    class Model
      #: () -> Attribute?
      def key_attribute
        key = primary_key
        attributes.find { _1.name == key } if key.is_a?(String)
      end
    end

    # @rbs text: String
    #: (String) -> Facts
    def self.parse(text)
      Reader.new(JSON.parse(text), "facts").facts
    rescue JSON::ParserError => e
      raise Invalid, "facts: not JSON (#{e.message.lines.first&.strip})"
    end

    # @rbs path: String
    #: (String) -> Facts
    def self.load(path) = parse(File.read(path, encoding: "UTF-8"))

    # @rbs found: Outside
    #: (Outside) -> Hash[Symbol, untyped]
    def self.outside_value(found)
      { library: found.library, namespace: namespace_value(found.namespace), app_methods: found.app_methods.map(&:to_json_value) }
    end

    # @rbs namespace: Namespace
    #: (Namespace) -> Hash[Symbol, untyped]
    def self.namespace_value(namespace)
      namespace.to_h.merge(
        defined_methods: namespace.defined_methods.map(&:to_json_value),
        record: namespace.record&.to_h,
        generated_methods: namespace.generated_methods.map(&:to_json_value),
        mailer_actions: namespace.mailer_actions.map(&:to_json_value)
      )
    end

    #: () -> Hash[Symbol, untyped]
    def to_h
      {
        sigfactory: FORMAT,
        read_from: read_from,
        ruby: ruby,
        rails: rails,
        inputs: inputs.to_h,
        route_extensions: route_extensions,
        route_helpers: route_helpers,
        routes: routes.map(&:to_h),
        namespaces: namespaces.map { Facts.namespace_value(_1) },
        constants: constants,
        models: models.map do |model|
          model.to_h.merge(
            attributes: model.attributes.map { _1.to_h.compact.merge(reads: _1.reads, writes: _1.writes) },
            virtual_attributes: model.virtual_attributes.map { _1.to_h.compact.merge(reads: _1.reads, writes: _1.writes) },
            associations: model.associations.map(&:to_h),
            enums: model.enums.map(&:to_h),
            scope_extensions: model.scope_extensions.map { { scope: _1.scope, defined_methods: _1.defined_methods.map(&:to_json_value) } },
            relation_methods: model.relation_methods.map(&:to_json_value),
            proxy_methods: model.proxy_methods.map(&:to_json_value),
            class_method_owners: model.class_method_owners.transform_values(&:to_h),
            generated_methods: model.generated_methods.map(&:to_json_value),
            unsaved: { callbacks: model.unsaved.callbacks.map { _1.to_h.compact }, defined: model.unsaved.defined.transform_values(&:to_h) },
            untyped: model.untyped.map { _1.to_h.except(:library) }
          )
        end,
        tableless: tableless.map(&:to_h),
        unloaded: unloaded,
        outside: outside&.map { { library: _1.library, namespace: Facts.namespace_value(_1.namespace), app_methods: _1.app_methods.map(&:to_json_value) } },
        referenced: referenced&.map(&:to_h),
        indexed: indexed,
        delegate_links: delegate_links,
        installations: installations,
        libraries: libraries&.to_h,
        bodies: bodies&.map(&:to_h),
        typed_methods: typed_methods&.map { _1.to_json_value },
        expansions: expansions,
        patches: patches.map(&:to_json_value),
        config_options: config_options,
        load_hooks: load_hooks.map(&:to_h),
        views: views.map { { owner: _1.owner, helpers: _1.helpers, helper_methods: _1.helper_methods.map(&:to_json_value) } },
        controllers: controllers.map { _1.to_h.merge(callbacks: _1.callbacks.map(&:to_h), defined: _1.defined.transform_values(&:to_h)) },
        templates: templates.map(&:to_h),
        answers: answers.map(&:to_json_value),
        types_from_bodies: types_from_bodies,
        check_templates: check_templates,
        check_tests: check_tests,
        check_db: check_db,
        check_tasks: check_tasks,
        check_scripts: check_scripts,
        check_config: check_config,
        spec_constants: spec_constants,
        untyped_constants: untyped_constants,
        anonymous_concerns: anonymous_concerns.map(&:to_h),
        application_object: application_object && { superclass: application_object.superclass, methods: application_object.defined_methods.map(&:to_json_value) },
        test_libraries: test_libraries&.map { { feature: _1.feature, helper: _1.helper, gem: _1.gem, skipped: _1.skipped, error: _1.error, modules: _1.modules, group_modules: _1.group_modules, group_bodies: _1.group_bodies.map(&:to_h), patch_bodies: _1.patch_bodies.map(&:to_h), patch_methods: _1.patch_methods.map(&:to_json_value), group_dependencies: _1.group_dependencies, outside: _1.outside.map { |found| Facts.outside_value(found) }, named: _1.named.map { |found| Facts.outside_value(found) }, patches: _1.patches.map(&:to_json_value) } },
        rake_files: rake_files && { gem: rake_files.gem, skipped: rake_files.skipped, error: rake_files.error, extends: rake_files.extends, outside: rake_files.outside.map { Facts.outside_value(_1) } }
      }
    end

    #: () -> String
    def to_json = "#{JSON.pretty_generate(to_h)}\n"

    #: (String) -> Model?
    def model(name) = models.find { _1.name == name }

    #: (String) -> Namespace?
    def namespace(name) = namespaces.find { _1.name == name }

    # The attribute type classes Reflect did not know, which
    # config/sigfactory.rb can declare. Reflect says so, in these words, in
    # the reason an attribute is untyped.
    #: () -> Array[String]
    def unknown_attribute_types
      models.flat_map(&:attributes).filter_map { _1.type if _1.untyped == "#{_1.type} is a type sigfactory does not know" }.uniq.sort
    end

    # Reads one JSON value against the shape, and names the place that does
    # not fit, such as facts.models[2].attributes[0].reads.
    class Reader
      # @rbs value: untyped
      # @rbs at: String
      def initialize(value, at) #: void
        @value = value
        @at = at
      end

      #: () -> Facts
      def facts
        format = fetch("sigfactory", Integer)
        raise Invalid, "#{@at}.sigfactory: format #{format}, but this sigfactory reads format #{FORMAT}" unless format == FORMAT

        inputs = self["inputs"]
        files = inputs.fetch("files", Hash)
        Facts.new(
          read_from: one_of("read_from", READ_FROM),
          ruby: fetch("ruby", String),
          rails: fetch("rails", String),
          inputs: Inputs.new(
            digest: inputs.fetch("digest", String),
            patterns: inputs.each("patterns") { _1.as(String) },
            files: files.to_h { |path, sha| [path, Reader.new(sha, "#{inputs.at}.files[#{path.inspect}]").as(String)] }
          ),
          route_extensions: each("route_extensions") { _1.as(String) },
          route_helpers: each("route_helpers") { _1.as(String) },
          routes: each("routes") { _1.route },
          namespaces: each("namespaces") { _1.namespace },
          constants: names("constants"),
          models: each("models") { _1.model },
          tableless: each("tableless") { Tableless.new(name: _1.fetch("name", String), table: _1.fetch("table", String)) },
          unloaded: each("unloaded") { _1.as(String) },
          outside: self["outside"].value.nil? ? nil : each("outside") { Outside.new(library: _1.optional("library", String), namespace: _1["namespace"].namespace, app_methods: _1.each("app_methods") { |method| method.defined_method }) },
          referenced: self["referenced"].value.nil? ? nil : each("referenced") { Reference.new(path: _1.fetch("path", String), nesting: _1.each("nesting") { |name| name.as(String) }) },
          indexed: fetch("indexed", Hash).to_h { |text, name| [text, Reader.new(name, "facts.indexed[#{text.inspect}]").as(String)] },
          delegate_links: fetch("delegate_links", Hash).to_h { |text, name| [text, Reader.new(name, "facts.delegate_links[#{text.inspect}]").as(String)] },
          installations: fetch("installations", Hash).to_h { |text, name| [text, Reader.new(name, "facts.installations[#{text.inspect}]").as(String)] },
          libraries: self["libraries"].value.nil? ? nil : self["libraries"].then { |found| Libraries.new(asked: found.each("asked") { _1.as(String) }, loaded: found.each("loaded") { _1.as(String) }, read: found.each("read") { _1.as(String) }) },
          bodies: self["bodies"].value.nil? ? nil : each("bodies") { _1.body },
          typed_methods: self["typed_methods"].value.nil? ? nil : each("typed_methods") { _1.typed_method },

          expansions: self["expansions"].value.nil? ? nil : expansions,
          patches: each("patches") { _1.patch },
          config_options: each("config_options") { _1.as(String) },
          load_hooks: each("load_hooks") { LoadHook.new(name: _1.fetch("name", String), base: _1.fetch("base", String)) },
          views: each("views") { View.new(owner: _1.fetch("owner", String), helpers: _1.each("helpers") { |name| name.as(String) }, helper_methods: _1.each("helper_methods") { |method| method.defined_method }) },
          controllers: each("controllers") { _1.controller },
          templates: each("templates") { _1.template },
          answers: each("answers") { _1.answer },
          types_from_bodies: boolean("types_from_bodies"),
          check_templates: boolean("check_templates"),
          check_tests: boolean("check_tests"),
          check_db: boolean("check_db"),
          check_tasks: boolean("check_tasks"),
          check_scripts: boolean("check_scripts"),
          check_config: boolean("check_config"),
          spec_constants: boolean("spec_constants"),
          untyped_constants: names("untyped_constants"),
          anonymous_concerns: each("anonymous_concerns") { AnonymousConcern.new(path: _1.fetch("path", String), line: _1.fetch("line", Integer), hosts: _1["hosts"].value.nil? ? nil : _1.names("hosts")) },
          application_object: self["application_object"].value.nil? ? nil : self["application_object"].then { |found| ApplicationObject.new(superclass: found.fetch("superclass", String), defined_methods: found.each("methods") { _1.defined_method }) },
          test_libraries: self["test_libraries"].value.nil? ? nil : each("test_libraries") { TestLibrary.new(feature: _1.fetch("feature", String), helper: _1.fetch("helper", String), gem: _1.optional("gem", String), skipped: _1.optional("skipped", String), error: _1.optional("error", String), modules: _1.names("modules"), group_modules: _1.names("group_modules"), group_bodies: _1.each("group_bodies") { |item| item.body }, patch_bodies: _1.each("patch_bodies") { |item| item.body }, patch_methods: _1.each("patch_methods") { |item| item.typed_method }, group_dependencies: _1.dependencies("group_dependencies"), outside: _1.each("outside") { |found| found.test_outside }, named: _1.each("named") { |found| found.test_outside }, patches: _1.each("patches") { |found| found.patch }) },
          rake_files: self["rake_files"].value.nil? ? nil : self["rake_files"].then { |found| RakeFiles.new(gem: found.optional("gem", String), skipped: found.optional("skipped", String), error: found.optional("error", String), extends: found.names("extends"), outside: found.each("outside") { _1.test_outside }) }
        )
      end

      # The values of each expansion, each with keys that fit the forms a
      # template puts them in.
      #: () -> Hash[String, Array[Hash[String, String]]]
      def expansions
        fetch("expansions", Hash).keys.to_h do |name|
          values = self["expansions"].each(name) do |value|
            # A value that fills no key is a gate's: it says that the
            # app holds what a member needs, and names nothing.
            value.fetch_keys.to_h do |key|
              form = EXPANSION_KEYS.fetch(key) { raise Invalid, "#{value.at}.#{key}: no template is filled with #{key}" }
              text = value.fetch(key, String)
              raise Invalid, "#{value.at}.#{key}: #{text.inspect} is no #{key}" unless text.match?(form)

              [key, text]
            end
          end
          [name.to_s, values]
        end
      end

      #: () -> Answer
      def answer
        Answer.new(
          name: fetch("name", String),
          kind: one_of("kind", %w[class module missing unloadable]),
          superclass: optional("superclass", String),
          ancestors: self["ancestors"].value.nil? ? nil : each("ancestors") { _1.as(String) },
          singleton_ancestors: self["singleton_ancestors"].value.nil? ? nil : each("singleton_ancestors") { _1.as(String) },
          method_missing: boolean("method_missing"),
          singleton_method_missing: boolean("singleton_method_missing"),
          descendants: boolean("descendants"),
          instance_methods: replies("instance_methods"),
          singleton_methods: replies("singleton_methods"),
          constants: fetch("constants", Hash).to_h { |name, _| [name, self["constants"].boolean(name)] }
        )
      end

      # Each method asked about, by name: the method, "below", or nil.
      # @rbs key: String
      #: (String) -> Hash[String, Method | "below" | nil]
      def replies(key)
        reader = self[key]
        found = reader.as(Hash) #: Hash[String, untyped]
        found.to_h do |name, value|
          reply = Reader.new(value, "#{reader.at}[#{name.inspect}]")
          [name, value.nil? || value == "below" ? value : reply.defined_method]
        end
      end

      # An outside class or module a test library answers for.
      #: () -> Outside
      def test_outside
        Outside.new(library: optional("library", String), namespace: self["namespace"].namespace, app_methods: each("app_methods") { |method| method.defined_method })
      end

      #: () -> Patch
      def patch
        Patch.new(name: fetch("name", String), kind: fetch("kind", String), library: optional("library", String), includes: names("includes"), extends: names("extends"), prepends: names("prepends"),
                  defined_methods: each("methods") { _1.defined_method }, library_methods: each("library_methods") { _1.defined_method }, ruby: boolean("ruby"),
                  ancestors: names("ancestors"), superclasses: names("superclasses"), extended: names("extended"))
      end

      #: () -> Namespace
      def namespace
        Namespace.new(
          name: fetch("name", String),
          kind: one_of("kind", %w[class module]),
          superclass: optional("superclass", String),
          includes: each("includes") { _1.as(String) },
          extends: each("extends") { _1.as(String) },
          self_type: optional("self_type", String),
          constants: each("constants") { _1.as(String) },
          defined_methods: each("defined_methods") { _1.defined_method },
          record: self["record"].value.nil? ? nil : self["record"].record,
          url_helpers: self["url_helpers"].value.nil? ? nil : one_of("url_helpers", %w[paths urls mounted]),
          generated_methods: each("generated_methods") { _1.defined_method },
          mailer_actions: each("mailer_actions") { _1.defined_method },
          mailer_prefixes: each("mailer_prefixes") { _1.as(String) },
          prepends: each("prepends") { _1.as(String) },
          gem_methods: each("gem_methods") { _1.as(String) }
        )
      end

      #: () -> Method
      def defined_method
        Method.new(
          name: fetch("name", String),
          singleton: boolean("singleton"),
          visibility: one_of("visibility", VISIBILITIES),
          attribute_writer: as(Hash).key?("attribute_writer") && boolean("attribute_writer"),
          parameters: each("parameters") { _1.parameter }
        )
      end

      #: () -> Body
      def body
        Body.new(gem: fetch("gem", String), version: optional("version", String), path: fetch("path", String), key: fetch("key", String),
          digest: optional("digest", String), state: one_of("state", BODY_STATES), detail: optional("detail", String))
      end

      #: () -> TypedMethod
      def typed_method
        TypedMethod.new(owner: fetch("owner", String), name: fetch("name", String), state: one_of("state", TYPED_STATES),
          gem: optional("gem", String), path: optional("path", String),
          defined_as: one_of("defined_as", DEFINITIONS), defined_by: optional("defined_by", String), reads: optional("reads", String),
          ahead: each("ahead") { |found| Ahead.new(name: found.optional("name", String), kind: found.one_of("kind", AHEAD_KINDS)) },
          parameters: optional("parameters", Array) && each("parameters") { |found| found.parameter })
      end

      # A parameter is written as Method#parameters gives it: [kind] or
      # [kind, name].
      #: () -> Parameter
      def parameter
        pair = as(Array) #: Array[untyped]
        raise Invalid, "#{@at}: expected [kind] or [kind, name], got #{pair.inspect}" unless pair.size.between?(1, 2)

        kind = Reader.new(pair[0], "#{@at}[0]").as(String)
        raise Invalid, "#{@at}[0]: #{kind.inspect} is not a parameter kind" unless PARAMETER_KINDS.include?(kind)

        Parameter.new(kind: kind, name: pair.size == 2 ? Reader.new(pair[1], "#{@at}[1]").as(String) : nil)
      end

      #: () -> Record
      def record
        Record.new(
          kind: one_of("kind", %w[data struct]),
          fields: each("fields") { _1.as(String) },
          keyword_init: self["keyword_init"].value.nil? ? nil : boolean("keyword_init")
        )
      end

      # A string that must be one of the given values.
      # @rbs key: String
      # @rbs values: Array[String]
      #: (String, Array[String]) -> String
      def one_of(key, values)
        value = fetch(key, String)
        raise Invalid, "#{@at}.#{key}: expected one of #{values.join(", ")}, got #{value.inspect}" unless values.include?(value)

        value
      end

      #: () -> Model
      def model
        Model.new(
          name: fetch("name", String),
          superclass: fetch("superclass", String),
          table: fetch("table", String),
          primary_key: key,
          path: fetch("path", String),
          attributes: each("attributes") { _1.attribute },
          virtual_attributes: each("virtual_attributes") { _1.attribute },
          aliases: fetch("aliases", Hash).to_h { |name, target| [name, Reader.new(target, "#{@at}.aliases.#{name}").as(String)] },
          associations: each("associations") { _1.association },
          enums: each("enums") { _1.enum },
          scopes: each("scopes") { _1.as(String) },
          scope_extensions: each("scope_extensions") do
            ScopeExtension.new(scope: _1.fetch("scope", String), defined_methods: _1.each("defined_methods") { |method| method.defined_method })
          end,
          relation_methods: each("relation_methods") { _1.defined_method },
          proxy_methods: each("proxy_methods") { _1.defined_method },
          class_method_owners: fetch("class_method_owners", Hash).to_h do |name, owner|
            found = Reader.new(owner, "#{@at}.class_method_owners.#{name}")
            [name, MethodOwner.new(owner: found.fetch("owner", String), singleton: found.boolean("singleton"))]
          end,
          generated_methods: each("generated_methods") { _1.defined_method },
          accessors: each("accessors") { _1.as(String) },
          unsaved: self["unsaved"].unsaved,
          untyped: each("untyped") { Untyped.new(subject: _1.fetch("subject", String), reason: _1.fetch("reason", String), fix: _1.optional("fix", String), library: nil) }
        )
      end

      #: () -> Unsaved
      def unsaved = Unsaved.new(callbacks: each("callbacks") { _1.callback }, defined: places)

      # A settled route supplies a path in the output folder and a
      # line of generated Ruby. Check both before writing either.
      #: () -> Route
      def route
        path = optional("path", String)
        line = optional("line", Integer)
        lines = fetch("lines", Integer)
        controller = fetch("controller", String)
        action = fetch("action", String)
        reason = optional("reason", String)
        if path && (path.start_with?("/") || path.split("/").include?(".."))
          raise Invalid, "#{@at}: a route needs a path inside the app"
        end
        unless reason || (path && line && line.between?(1, lines) && controller.match?(/\A(?:::[A-Z]\w*)+\z/) && action.match?(/\A[a-zA-Z_]\w*[!?]?\z/))
          raise Invalid, "#{@at}: a route needs a call at a source line or a reason"
        end
        Route.new(lines:, path:, line:, controller:, action:, reason:)
      end

      #: () -> Controller
      def controller
        Controller.new(
          name: fetch("name", String),
          actions: each("actions") { _1.as(String) },
          callbacks: each("callbacks") do |found|
            only = found["only"].value.nil? ? nil : found.each("only") { _1.as(String) }
            ActionCallback.new(method: found.optional("method", String), only:, except: found.each("except") { _1.as(String) }, conditional: found.boolean("conditional"))
          end,
          defined: places,
          after_raise: boolean("after_raise")
        )
      end

      # A template has its Ruby or the reason it has none, never both.
      #: () -> Template
      def template
        code = optional("code", String)
        unread = optional("unread", String)
        raise Invalid, "#{@at}: a template has code or a reason it is unread, and this has #{code ? "both" : "neither"}" unless code.nil? ^ unread.nil?

        Template.new(default_render: names("default_render"), path: fetch("path", String), handler: fetch("handler", String), format: optional("format", String),
                     owner: optional("owner", String), owners: names("owners"), rendered_by: optional("rendered_by", Array) && names("rendered_by"), locals: optional("locals", String),
                     undeclared_locals: optional("undeclared_locals", Array) && names("undeclared_locals"),
                     streamed: optional("streamed", Hash) && self["streamed"].reading,
                     unrendered: optional("unrendered", Hash) && self["unrendered"].reading, code:, unread:)
      end

      # A template's views under another reading of its renders.
      #: () -> Reading
      def reading
        Reading.new(owners: names("owners"), rendered_by: optional("rendered_by", Array) && names("rendered_by"),
                     undeclared_locals: optional("undeclared_locals", Array) && names("undeclared_locals"))
      end

      # Where each method is written, by its name.
      #: () -> Hash[String, Place]
      def places
        fetch("defined", Hash).to_h do |name, place|
          reader = Reader.new(place, "#{@at}.defined.#{name}")
          [name, Place.new(path: reader.fetch("path", String), line: reader.fetch("line", Integer))]
        end
      end

      # A callback names a method or a block's place, never both.
      #: () -> Callback
      def callback
        method = optional("method", String)
        path = optional("path", String)
        line = optional("line", Integer)
        raise Invalid, "#{@at}: expected a method or a path and a line" unless method ? path.nil? && line.nil? : path && line

        Callback.new(chain: fetch("chain", String), kind: fetch("kind", String), condition: condition, method: method, path: path, line: line)
      end

      #: () -> String?
      def condition
        value = optional("condition", String)
        raise Invalid, "#{@at}.condition: expected if or unless, got #{value.inspect}" unless value.nil? || %w[if unless].include?(value)

        value
      end

      #: () -> Attribute
      def attribute
        Attribute.new(
          name: fetch("name", String),
          null: boolean("null"),
          reads: rbs("reads"),
          writes: rbs("writes"),
          type: fetch("type", String),
          untyped: optional("untyped", String)
        )
      end

      #: () -> Association
      def association
        Association.new(
          name: fetch("name", String),
          macro: fetch("macro", String),
          model: optional("model", String),
          foreign_key: self["foreign_key"].string_or_strings,
          optional: boolean("optional"),
          scoped: boolean("scoped"),
          defaulted: boolean("defaulted"),
          held: boolean("held"),
          collection: boolean("collection"),
          inverse_of: boolean("inverse_of"),
          polymorphic: boolean("polymorphic"),
          disable_joins: boolean("disable_joins"),
          ids: optional("ids", String),
          extensions: each("extensions") { _1.as(String) }
        )
      end

      #: () -> Enum
      def enum
        Enum.new(
          attribute: fetch("attribute", String),
          plural: fetch("plural", String),
          values: each("values") { _1.as(String) },
          prefix: optional("prefix", String),
          suffix: optional("suffix", String),
          scopes: boolean("scopes"),
          instance_methods: boolean("instance_methods")
        )
      end

      attr_reader :at #: String

      # @rbs key: String
      #: (String) -> Reader
      def [](key)
        hash = as(Hash) #: Hash[String, untyped]
        raise Invalid, "#{@at}.#{key}: missing" unless hash.key?(key)

        Reader.new(hash[key], "#{@at}.#{key}")
      end

      #: (String, singleton(String)) -> String
      #: (String, singleton(Integer)) -> Integer
      #: (String, singleton(Hash)) -> Hash[untyped, untyped]
      #: (String, singleton(Array)) -> Array[untyped]
      #: (String, Class) -> untyped
      def fetch(key, klass) = self[key].as(klass)

      # The keys of an object, in their order. JSON names every key with a
      # string.
      #: () -> Array[String]
      def fetch_keys
        hash = as(Hash) #: Hash[String, untyped]
        hash.keys
      end

      # Names, each with a list of names, as the group dependencies are.
      # @rbs key: String
      #: (String) -> Hash[String, Array[String]]
      def dependencies(key)
        found = fetch(key, Hash) #: Hash[untyped, untyped]
        found.to_h do |name, list|
          raise Invalid, "#{@at}.#{key}: expected names with lists of names, got #{list.inspect}" unless name.is_a?(String) && list.is_a?(Array) && list.all?(String)

          [name, list]
        end
      end

      # A list of names.
      # @rbs key: String
      #: (String) -> Array[String]
      def names(key)
        list = fetch(key, Array) #: Array[untyped]
        list.map { _1.is_a?(String) ? _1 : raise(Invalid, "#{@at}.#{key}: expected names, got #{_1.inspect}") }
      end

      # A key that may be absent or null.
      #: (String, singleton(String)) -> String?
      #: (String, singleton(Integer)) -> Integer?
      #: (String, singleton(Hash)) -> Hash[untyped, untyped]?
      #: (String, singleton(Array)) -> Array[untyped]?
      #: (String, Class) -> untyped
      def optional(key, klass)
        hash = as(Hash) #: Hash[String, untyped]
        hash[key].nil? ? nil : Reader.new(hash[key], "#{@at}.#{key}").as(klass)
      end

      # @rbs key: String
      #: (String) -> bool
      def boolean(key)
        value = self[key].value
        raise Invalid, "#{@at}.#{key}: expected true or false, got #{value.inspect}" unless value == true || value == false

        value
      end

      # An RBS type, checked by RBS's own parser so a bad declaration in
      # config/sigfactory.rb is named here and not as a broken signature later.
      # @rbs key: String
      #: (String) -> String?
      def rbs(key)
        type = optional(key, String)
        return nil if type.nil?

        RBS::Parser.parse_type(type, require_eof: true)
        type
      rescue RBS::ParsingError => e
        raise Invalid, "#{@at}.#{key}: #{type.inspect} is not an RBS type (#{e.message})"
      end

      # @rbs [T] key: String
      # @rbs &block: (Reader) -> T
      #: [T] (String) { (Reader) -> T } -> Array[T]
      def each(key, &block)
        reader = self[key]
        list = reader.as(Array) #: Array[untyped]
        list.each_with_index.map { |item, index| block.call(Reader.new(item, "#{reader.at}[#{index}]")) }
      end

      #: () -> (String | Array[String] | nil)
      def key
        reader = self["primary_key"]
        reader.value.nil? ? nil : reader.string_or_strings
      end

      #: () -> (String | Array[String])
      def string_or_strings
        return @value if @value.is_a?(String)

        list = as(Array) #: Array[untyped]
        list.each_with_index.map { |item, index| Reader.new(item, "#{@at}[#{index}]").as(String) }
      end

      attr_reader :value #: untyped

      # @rbs klass: Class
      #: (Class) -> untyped
      def as(klass)
        raise Invalid, "#{@at}: expected #{klass.name&.downcase}, got #{@value.inspect}" unless @value.is_a?(klass)

        @value
      end
    end
  end
end
