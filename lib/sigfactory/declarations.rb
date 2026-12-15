# frozen_string_literal: true
# rbs_inline: enabled

require "digest"
require "fileutils"
require "json"
require "rbs"
require_relative "false_signatures"
require_relative "inputs"

module Sigfactory
  # What the signatures outside sig/sigfactory/ already declare, by class or
  # module name: that it is declared, its type parameters, whether a
  # declaration names its superclass or a self type, and each member. What is
  # declared here wins: sigfactory writes none of it. It reads RBS and never
  # Ruby. The app's own signature files are the .rbs files under sig/ outside
  # sig/sigfactory/, and it parses them itself; the library signatures come as
  # the loaders Project builds from the Steepfile, and it reads their files
  # itself too, so that it knows each one it read. It also reads what the
  # app's own files claim, which FalseSignatures holds against the app.
  class Declarations
    # @rbs @namespaces: Array[FalseSignatures::Claims::Namespace]
    # @rbs @constants: Array[FalseSignatures::Claims::Constant]
    # @rbs @methods: Array[FalseSignatures::Claims::Method]
    # @rbs @written: Array[[String, String, RBS::TypeName, Array[String], FalseSignatures::Place, bool]]

    # A signature file that does not parse. Writing past it would declare
    # what it may already declare a second time.
    class Invalid < StandardError; end

    # RBS makes these instance methods private unless a member says
    # otherwise, as Ruby does.
    PRIVATE_BY_NAME = %w[initialize initialize_copy initialize_clone initialize_dup respond_to_missing?].freeze #: Array[String]

    # How the cache spells a member's kind.
    # A member is a method of each kind, a constant, a type alias, or a
    # module or an interface the declaration includes or extends, by the
    # name written.
    KINDS = { "instance" => :instance, "singleton" => :singleton, "constant" => :constant, "type" => :type, "include" => :include, "extend" => :extend,
              "prepend" => :prepend, "variable" => :variable }.freeze #: Hash[String, Symbol]

    # The app's own signature files under the app root, in path order.
    # @rbs root: String
    #: (String) -> Array[String]
    def self.app_files(root)
      Dir.glob(Inputs::APP_SIGNATURES, base: root).reject { _1.start_with?(Inputs::OUTPUT) }.sort
    end

    # Parses the app's own signature files first, so that one that does not
    # parse stops sigfactory before it reads the libraries. Parsing the library
    # files is most of the time a read takes, so with a cache path the
    # library part comes from the cache when its key still matches. The app's
    # own files are parsed every time: they change between two runs.
    # @rbs root: String
    # @rbs libraries: Array[RBS::EnvironmentLoader]
    # @rbs cache: String?
    #: (String, Array[RBS::EnvironmentLoader], ?cache: String?) -> Declarations
    def self.read(root, libraries, cache: nil)
      declarations = new
      app_files(root).each do |path|
        buffer = RBS::Buffer.new(name: Pathname(path), content: File.read(File.join(root, path), encoding: "UTF-8"))
        directives, decls = parse(buffer)
        declarations.add(decls, app: true, directives: !directives.empty?)
      end
      declarations.absorb(library(libraries, cache))
    end

    # What the library files declare, from the cache when the files are the
    # ones it was written from.
    # @rbs libraries: Array[RBS::EnvironmentLoader]
    # @rbs cache: String?
    #: (Array[RBS::EnvironmentLoader], String?) -> Hash[String, Hash[Symbol, untyped]]
    def self.library(libraries, cache)
      files = library_files(libraries)
      key = key_of(files)
      cached = cache && cached(cache, key)
      return cached if cached

      library = new
      files.each { |path, content| library.add(parse(RBS::Buffer.new(name: path, content: content)).last) }
      store(cache, key, library.entries) if cache
      library.entries
    end

    # Each library file with its text, in the order each loader's own
    # each_signature reads them: by directory, then by path, each file once
    # per loader. Reading them here rather than through each_signature is
    # what lets the cache key name every file a read depends on.
    # @rbs libraries: Array[RBS::EnvironmentLoader]
    #: (Array[RBS::EnvironmentLoader]) -> Array[[Pathname, String]]
    def self.library_files(libraries)
      libraries.flat_map do |loader|
        seen = Set.new #: Set[Pathname]
        files = [] #: Array[[Pathname, String]]
        loader.each_dir do |source, dir|
          RBS::FileFinder.each_file(dir, skip_hidden: !source.is_a?(Pathname)) do |path|
            files << [path, path.read(encoding: "UTF-8")] if seen.add?(path)
          end
        end
        files
      end
    end

    # Everything that decides what the library files declare: each file by
    # path and text, in the order they are read; the version of the parser
    # that reads them; and this file, whose code turns them into entries. A
    # change to the collection lock, the Steepfile, or an installed gem's
    # signatures changes the files the loaders find, so it changes the key.
    # @rbs files: Array[[Pathname, String]]
    #: (Array[[Pathname, String]]) -> String
    def self.key_of(files)
      digest = Digest::SHA256.new
      digest << "rbs #{RBS::VERSION}\0#{Digest::SHA256.file(__FILE__).hexdigest}\n"
      files.each { |path, content| digest << "#{path}\0#{Digest::SHA256.hexdigest(content)}\n" }
      digest.hexdigest
    end

    # The cached entries, or nil when there are none for this key. A file
    # that does not parse or has the wrong shape is a miss, not an error:
    # the libraries are read again and the file is written over.
    # @rbs path: String
    # @rbs key: String
    #: (String, String) -> Hash[String, Hash[Symbol, untyped]]?
    def self.cached(path, key)
      return unless File.file?(path)

      data = JSON.parse(File.read(path, encoding: "UTF-8"))
      return unless data.is_a?(Hash) && data["key"] == key && data["entries"].is_a?(Hash)

      entries = {} #: Hash[String, Hash[Symbol, untyped]]
      data["entries"].each do |name, entry|
        revived = revive(entry) or return nil
        entries[name] = revived
      end
      entries
    rescue JSON::ParserError
      nil
    end

    # One entry as the cache keeps it, or nil when it is not one.
    # @rbs entry: untyped
    #: (untyped) -> Hash[Symbol, untyped]?
    def self.revive(entry)
      return unless entry.is_a?(Hash)

      params, superclass, self_type, aliased, members = entry.values_at("type_params", "superclass", "self_type", "alias", "members")
      mod = entry["module"]
      return unless params.is_a?(Array) && params.all?(String) && [superclass, self_type, aliased, mod].all? { [true, false].include?(_1) }
      return unless members.is_a?(Array) && members.all? { _1.is_a?(Array) && _1.size == 2 && KINDS.key?(_1[0]) && _1[1].is_a?(String) }

      { type_params: params, superclass: superclass, self_type: self_type, alias: aliased, module: mod,
        members: Set.new(members.map { [KINDS.fetch(_1), _2] }) }
    end

    # Writes the cache beside a .gitignore that keeps the folder out of the
    # app's history: the key names files by their place on this machine. A
    # cache that cannot be written costs the next read its speed only, so a
    # failure to write it never stops sigfactory.
    # @rbs path: String
    # @rbs key: String
    # @rbs entries: Hash[String, Hash[Symbol, untyped]]
    #: (String, String, Hash[String, Hash[Symbol, untyped]]) -> void
    def self.store(path, key, entries)
      folder = File.dirname(path)
      FileUtils.mkdir_p(folder)
      ignore = File.join(folder, ".gitignore")
      File.write(ignore, "*\n") unless File.file?(ignore)
      written = entries.transform_values { |entry| entry.merge(members: entry[:members].to_a) }
      scratch = "#{path}.#{Process.pid}"
      File.write(scratch, JSON.generate({ key: key, entries: written }), encoding: "UTF-8")
      File.rename(scratch, path)
    rescue SystemCallError
      nil
    end

    # The file's directives, such as `use`, and its declarations.
    # @rbs buffer: RBS::Buffer
    #: (RBS::Buffer) -> [Array[RBS::AST::Directives::t], Array[RBS::AST::Declarations::t]]
    def self.parse(buffer)
      _, directives, decls = RBS::Parser.parse_signature(buffer)
      [directives, decls]
    rescue RBS::BaseError => e
      raise Invalid, "#{buffer.name} does not parse: #{e.message}"
    end

    # Each class or module as all of its declarations together say: its
    # type parameters, whether one names a superclass or a self type,
    # whether it is an alias, and its members.
    def initialize #: void
      @entries = {} #: Hash[String, Hash[Symbol, untyped]]
      @app_methods = Set.new #: Set[String]
      @namespaces = [] #: Array[FalseSignatures::Claims::Namespace]
      @constants = [] #: Array[FalseSignatures::Claims::Constant]
      @methods = [] #: Array[FalseSignatures::Claims::Method]
      # A superclass or a mixin as written, with the class or module it is
      # written in, how, the declarations around it, its place, and whether
      # its file has directives.
      @written = [] #: Array[[String, String, RBS::TypeName, Array[String], FalseSignatures::Place, bool]]
    end

    # Each class or module by name: its type parameters, whether a
    # declaration names its superclass or a self type, and its members.
    attr_reader :entries #: Hash[String, Hash[Symbol, untyped]]

    # The instance methods the app's own signature files declare, by name.
    attr_reader :app_methods #: Set[String]

    # Two reads that declare the same things are equal, whichever way each
    # read the library files.
    # @rbs other: untyped
    #: (untyped) -> bool
    def ==(other) = other.is_a?(Declarations) && entries == other.entries && app_methods == other.app_methods && claims == other.claims

    # Adds the entries of a later read, as if its declarations came after
    # these: a later list of type parameters wins, and the rest add up.
    # @rbs others: Hash[String, Hash[Symbol, untyped]]
    #: (Hash[String, Hash[Symbol, untyped]]) -> self
    def absorb(others)
      others.each do |name, other|
        params = [] #: Array[String]
        entry = @entries[name] ||= { type_params: params, superclass: false, self_type: false, alias: false, module: false, members: Set.new }
        entry[:type_params] = other[:type_params] unless other[:type_params].empty?
        entry[:superclass] ||= other[:superclass]
        entry[:module] ||= other[:module]
        entry[:self_type] ||= other[:self_type]
        entry[:alias] ||= other[:alias]
        entry[:members] = entry[:members] | other[:members]
      end
      self
    end

    # app says the declarations come from the app's own signature files,
    # and directives that their file has directives, such as `use`, which
    # change what a written name means there.
    # @rbs decls: Array[RBS::AST::Declarations::t]
    # @rbs app: bool
    # @rbs directives: bool
    #: (Array[RBS::AST::Declarations::t], ?app: bool, ?directives: bool) -> self
    def add(decls, app: false, directives: false)
      decls.each { walk(_1, RBS::Namespace.root) }
      return self unless app

      decls.each { collect_methods(_1) }
      decls.each { claim(_1, RBS::Namespace.root, [], directives) }
      self
    end

    # What the app's own signature files claim. A superclass or a mixin is
    # claimed by the absolute name RBS gives the written one: the first of
    # the declarations around it, innermost first, then the top, that
    # declares the head of the name, as RBS resolves a name. known says
    # what other signatures declare, such as sigfactory's own, which are not
    # among these declarations. A name that resolves to nothing, or to a
    # class or module alias, whose name is not the class's own, is claimed
    # with no name, and so is every one in a file with directives.
    # @rbs known: ^(String) -> bool
    #: (?^(String) -> bool) -> FalseSignatures::Claims
    def claims(known = ->(_) { false })
      relations = @written.map do |owner, how, written, context, at, directives|
        name = directives ? nil : resolve(written, context, known)
        FalseSignatures::Claims::Relation.new(owner: owner, how: how, name: name, at: at)
      end
      FalseSignatures::Claims.new(namespaces: @namespaces, relations: relations, constants: @constants, methods: @methods)
    end

    # Whether one of the app's own signature files declares an instance
    # method of the name anywhere: in a class, a module, or an interface.
    # @rbs name: String
    #: (String) -> bool
    def app_method?(name) = @app_methods.include?(name)

    # @rbs name: String
    #: (String) -> bool
    def declared?(name) = @entries.key?(name)

    # Every class and module the declarations name.
    #: () -> Array[String]
    def names = @entries.keys.sort

    # Whether the name is a class or module alias, such as `class A = B`.
    # @rbs name: String
    #: (String) -> bool
    def alias?(name) = @entries.dig(name, :alias) || false

    # The type parameters as RBS spells them, such as "out T < Integer".
    # @rbs name: String
    #: (String) -> Array[String]
    def type_params(name) = @entries.dig(name, :type_params) || []

    # @rbs name: String
    #: (String) -> bool
    def superclass?(name) = @entries.dig(name, :superclass) || false

    # Whether a signature declares the name as a module. No class can name
    # it as its superclass then, whatever the name is in Ruby: RBS refuses a
    # class that inherits from a module.
    # @rbs name: String
    #: (String) -> bool
    def module?(name) = @entries.dig(name, :module) || false

    # @rbs name: String
    #: (String) -> bool
    def self_type?(name) = @entries.dig(name, :self_type) || false

    # Whether the class or module declares the member: an :instance or a
    # :singleton method (an attribute or an alias declares its methods), a
    # :constant, a :type alias, or a :variable of the instance ("@name").
    # @rbs name: String
    # @rbs kind: Symbol
    # @rbs member: String
    #: (String, Symbol, String) -> bool
    def member?(name, kind, member) = @entries.dig(name, :members)&.include?([kind, member]) || false

    # Whether the class, module, or interface declares the method, or a
    # module or an interface it includes, for an :instance method, or
    # extends, for a :singleton one, declares it as an instance method. A
    # written name is tried in the namespaces of the owner's name, innermost
    # first, then at the top.
    # @rbs name: String
    # @rbs kind: Symbol
    # @rbs method: String
    # @rbs seen: Set[String]
    #: (String, Symbol, String, ?Set[String]) -> bool
    def answers?(name, kind, method, seen = Set.new)
      return false unless seen.add?("#{kind} #{name}")
      return true if member?(name, kind, method)

      how = kind == :singleton ? :extend : :include
      members = @entries.dig(name, :members) || Set.new #: Set[[Symbol, String]]
      members.any? do |member_kind, written|
        next false unless member_kind == how

        mixin = mixin_name(name, written) or next false
        answers?(mixin, :instance, method, seen)
      end
    end

    # Whether one of the classes or modules mixes the module in the way
    # given (:include, :extend, or :prepend), as a signature writes it, or
    # through a module it mixes in that way, which includes it.
    # @rbs names: Array[String]
    # @rbs how: Symbol
    # @rbs mixin: String
    # @rbs seen: Set[String]
    #: (Array[String], Symbol, String, ?Set[String]) -> bool
    def mixes?(names, how, mixin, seen = Set.new)
      names.any? do |name|
        next false unless seen.add?("#{how} #{name}")

        members = @entries.dig(name, :members) || Set.new #: Set[[Symbol, String]]
        members.any? do |kind, written|
          next false unless kind == how

          found = mixin_name(name, written) or next false
          found == mixin || mixes?([found], :include, mixin, seen)
        end
      end
    end

    private

    # @rbs owner: String
    # @rbs written: String
    #: (String, String) -> String?
    def mixin_name(owner, written)
      return written.delete_prefix("::") if written.start_with?("::")

      parts = owner.split("::")
      parts.size.downto(0).map { [*parts.first(_1), written].join("::") }.find { @entries.key?(_1) }
    end

    # @rbs decl: untyped
    #: (untyped) -> void
    def collect_methods(decl)
      case decl
      when RBS::AST::Members::MethodDefinition
        @app_methods << decl.name.to_s unless decl.kind == :singleton
      when RBS::AST::Members::AttrReader, RBS::AST::Members::AttrWriter, RBS::AST::Members::AttrAccessor
        name = decl.name.to_s
        @app_methods << name unless decl.kind == :singleton || decl.is_a?(RBS::AST::Members::AttrWriter)
        @app_methods << "#{name}=" unless decl.kind == :singleton || decl.is_a?(RBS::AST::Members::AttrReader)
      when RBS::AST::Members::Alias
        @app_methods << decl.new_name.to_s unless decl.kind == :singleton
      when RBS::AST::Declarations::Class, RBS::AST::Declarations::Module, RBS::AST::Declarations::Interface
        decl.members.each { collect_methods(_1) }
      end
    end

    # What one declaration of the app's claims, and each declaration in it.
    # context holds the names of the declarations around it, innermost
    # first, as RBS resolves a name written there.
    # @rbs decl: untyped
    # @rbs namespace: RBS::Namespace
    # @rbs context: Array[String]
    # @rbs directives: bool
    #: (untyped, RBS::Namespace, Array[String], bool) -> void
    def claim(decl, namespace, context, directives)
      case decl
      when RBS::AST::Declarations::Class, RBS::AST::Declarations::Module
        full = decl.name.with_prefix(namespace)
        name = full.to_s.delete_prefix("::")
        superclass = decl.is_a?(RBS::AST::Declarations::Class) ? decl.super_class : nil
        kind = decl.is_a?(RBS::AST::Declarations::Class) ? "class" : "module"
        @namespaces << FalseSignatures::Claims::Namespace.new(name: name, kind: kind, at: place(decl.location))
        # RBS reads a superclass in the declarations around the class, and
        # its members in the class itself.
        @written << [name, "superclass", superclass.name, context, place(superclass.location), directives] if superclass
        members(name, full.to_namespace, decl.members, [name, *context], directives)
      when RBS::AST::Declarations::Constant
        full = decl.name.with_prefix(namespace)
        owner = full.namespace.empty? ? "Object" : full.namespace.to_type_name.to_s.delete_prefix("::")
        @constants << FalseSignatures::Claims::Constant.new(owner: owner, name: full.name.to_s, at: place(decl.location))
      end
    end

    # The members of one declaration. A `private` or `public` line sets the
    # visibility of the instance methods and attributes after it, and RBS
    # makes initialize and its kin private unless a member says otherwise;
    # a singleton method is public unless it says otherwise.
    # @rbs owner: String
    # @rbs namespace: RBS::Namespace
    # @rbs members: Array[untyped]
    # @rbs context: Array[String]
    # @rbs directives: bool
    #: (String, RBS::Namespace, Array[untyped], Array[String], bool) -> void
    def members(owner, namespace, members, context, directives)
      section = "public"
      members.each do |member|
        case member
        when RBS::AST::Members::Public then section = "public"
        when RBS::AST::Members::Private then section = "private"
        when RBS::AST::Members::MethodDefinition
          name = member.name.to_s
          shapes = member.overloads.filter_map { shape(_1.method_type) }
          written = member.visibility&.to_s
          case member.kind
          when :instance
            claim_method(owner, name, false, written || (PRIVATE_BY_NAME.include?(name) ? "private" : section), shapes, member)
          when :singleton
            claim_method(owner, name, true, written || "public", shapes, member)
          else
            # `def self?.x` is a public singleton method and a private
            # instance method, as module_function makes them.
            claim_method(owner, name, true, written || "public", shapes, member)
            claim_method(owner, name, false, written || "private", shapes, member)
          end
        when RBS::AST::Members::AttrReader, RBS::AST::Members::AttrWriter, RBS::AST::Members::AttrAccessor
          singleton = member.kind == :singleton
          visibility = member.visibility&.to_s || (singleton ? "public" : section)
          name = member.name.to_s
          at = place(member.location)
          unless member.is_a?(RBS::AST::Members::AttrWriter)
            claim_method(owner, name, singleton, visibility, [attribute_shape(0, "()", at)], member)
          end
          unless member.is_a?(RBS::AST::Members::AttrReader)
            claim_method(owner, "#{name}=", singleton, visibility, [attribute_shape(1, "(#{member.type})", at)], member)
          end
        when RBS::AST::Members::Alias
          # An alias is as visible as what it names, which may be declared
          # anywhere, so it claims only that the method is there.
          claim_method(owner, member.new_name.to_s, member.kind == :singleton, nil, [], member)
        when RBS::AST::Members::Include, RBS::AST::Members::Extend, RBS::AST::Members::Prepend
          next if member.name.interface?

          how = { RBS::AST::Members::Include => "include", RBS::AST::Members::Extend => "extend" }.fetch(member.class, "prepend")
          @written << [owner, how, member.name, context, place(member.location), directives]
        when RBS::AST::Declarations::Base
          claim(member, namespace, context, directives)
        end
      end
    end

    # @rbs owner: String
    # @rbs name: String
    # @rbs singleton: bool
    # @rbs visibility: String?
    # @rbs shapes: Array[FalseSignatures::Shape]
    # @rbs member: untyped
    #: (String, String, bool, String?, Array[FalseSignatures::Shape], untyped) -> void
    def claim_method(owner, name, singleton, visibility, shapes, member)
      @methods << FalseSignatures::Claims::Method.new(owner: owner, name: name, singleton: singleton, visibility: visibility,
                                                       shapes: shapes, at: place(member.location))
    end

    # The calls one overload allows, nil for `(?)`, which allows any.
    # @rbs method_type: RBS::MethodType
    #: (RBS::MethodType) -> FalseSignatures::Shape?
    def shape(method_type)
      function = method_type.type
      return nil unless function.is_a?(RBS::Types::Function)

      FalseSignatures::Shape.new(
        required: function.required_positionals.size, optional: function.optional_positionals.size,
        rest: !function.rest_positionals.nil?, trailing: function.trailing_positionals.size,
        required_keywords: function.required_keywords.keys.map(&:to_s), optional_keywords: function.optional_keywords.keys.map(&:to_s),
        keyword_rest: !function.rest_keywords.nil?, text: "(#{function.param_to_s})", at: place(method_type.location)
      )
    end

    # An attribute's reader takes nothing, and its writer one argument.
    # @rbs required: Integer
    # @rbs text: String
    # @rbs at: FalseSignatures::Place
    #: (Integer, String, FalseSignatures::Place) -> FalseSignatures::Shape
    def attribute_shape(required, text, at)
      FalseSignatures::Shape.new(required: required, optional: 0, rest: false, trailing: 0, required_keywords: [],
                                 optional_keywords: [], keyword_rest: false, text: text, at: at)
    end

    # @rbs location: untyped
    #: (untyped) -> FalseSignatures::Place
    def place(location) = FalseSignatures::Place.new(path: location.buffer.name.to_s, line: location.start_line, column: location.start_column)

    # The absolute name of a written class or module name, as RBS resolves
    # it: an absolute name as it is, and otherwise the head of the name
    # tried in each declaration around it, innermost first, then at the
    # top. nil when it names nothing declared, or an alias.
    # @rbs written: RBS::TypeName
    # @rbs context: Array[String]
    # @rbs known: ^(String) -> bool
    #: (RBS::TypeName, Array[String], ^(String) -> bool) -> String?
    def resolve(written, context, known)
      found = ->(name) { declared?(name) || known.call(name) } #: ^(String) -> bool
      path = written.to_s
      name =
        if written.absolute? then path.delete_prefix("::")
        else
          head, *rest = path.split("::")
          base = [*context.map { "#{_1}::#{head}" }, head.to_s].find(&found) or return nil
          [base, *rest].join("::")
        end
      found.call(name) && !alias?(name) ? name : nil
    end

    # @rbs name: RBS::TypeName
    #: (RBS::TypeName) -> Hash[Symbol, untyped]
    def entry(name)
      params = [] #: Array[String]
      @entries[name.to_s.delete_prefix("::")] ||= { type_params: params, superclass: false, self_type: false, alias: false, module: false, members: Set.new }
    end

    # @rbs decl: untyped
    # @rbs namespace: RBS::Namespace
    #: (untyped, RBS::Namespace) -> void
    def walk(decl, namespace)
      case decl
      when RBS::AST::Declarations::Class, RBS::AST::Declarations::Module
        name = decl.name.with_prefix(namespace)
        entry = entry(name)
        entry[:type_params] = decl.type_params.map(&:to_s) unless decl.type_params.empty?
        entry[:superclass] ||= decl.is_a?(RBS::AST::Declarations::Class) && !decl.super_class.nil?
        entry[:self_type] ||= decl.is_a?(RBS::AST::Declarations::Module) && !decl.self_types.empty?
        entry[:module] ||= decl.is_a?(RBS::AST::Declarations::Module)
        decl.members.each { member(entry, _1, name.to_namespace) }
      when RBS::AST::Declarations::Interface
        name = decl.name.with_prefix(namespace)
        decl.members.each { member(entry(name), _1, name.to_namespace) }
      when RBS::AST::Declarations::ClassAlias, RBS::AST::Declarations::ModuleAlias
        entry(decl.new_name.with_prefix(namespace))[:alias] = true
      when RBS::AST::Declarations::Constant
        name = decl.name.with_prefix(namespace)
        entry(name.namespace.to_type_name)[:members] << [:constant, name.name.to_s] unless name.namespace.empty?
      when RBS::AST::Declarations::TypeAlias
        name = decl.name.with_prefix(namespace)
        entry(name.namespace.to_type_name)[:members] << [:type, name.name.to_s] unless name.namespace.empty?
      end
    end

    # @rbs entry: Hash[Symbol, untyped]
    # @rbs member: untyped
    # @rbs namespace: RBS::Namespace
    #: (Hash[Symbol, untyped], untyped, RBS::Namespace) -> void
    def member(entry, member, namespace)
      members = entry[:members] #: Set[[Symbol, String]]
      case member
      when RBS::AST::Members::MethodDefinition
        kinds = member.kind == :singleton_instance ? %i[instance singleton] : [member.kind]
        kinds.each { members << [_1, member.name.to_s] }
      when RBS::AST::Members::AttrReader, RBS::AST::Members::AttrWriter, RBS::AST::Members::AttrAccessor
        name = member.name.to_s
        members << [member.kind, name] unless member.is_a?(RBS::AST::Members::AttrWriter)
        members << [member.kind, "#{name}="] unless member.is_a?(RBS::AST::Members::AttrReader)
        # An attribute declares its instance variable too, unless it says
        # it has none.
        members << [:variable, (member.ivar_name || "@#{name}").to_s] if member.kind == :instance && member.ivar_name != false
      when RBS::AST::Members::InstanceVariable
        members << [:variable, member.name.to_s]
      when RBS::AST::Members::Alias
        members << [member.kind, member.new_name.to_s]
      when RBS::AST::Members::Include
        members << [:include, member.name.to_s]
      when RBS::AST::Members::Extend
        members << [:extend, member.name.to_s]
      when RBS::AST::Members::Prepend
        members << [:prepend, member.name.to_s]
      when RBS::AST::Declarations::Constant
        members << [:constant, member.name.name.to_s] if member.name.namespace.empty?
        walk(member, namespace) unless member.name.namespace.empty?
      when RBS::AST::Declarations::Base
        walk(member, namespace)
      end
    end
  end
end
