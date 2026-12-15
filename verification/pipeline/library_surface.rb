# frozen_string_literal: true

require "json"
require "rbs"
require_relative "../web/portable_application"
require_relative "../readers/schema"
require_relative "../models/portable_model_writers"
require_relative "skeletons"

module Pipeline
  # The contracts declare Rails classes, and model relations as interfaces,
  # with only the methods they type. Those declarations are closed, so every
  # other method the class answers would be refused. This adds each method the
  # conformance saw on the locked Rails, untyped, to each of those declarations that
  # does not declare it. It adds no class the signature does not declare.
  module LibrarySurface
    INTERFACES = { "_Query" => "query", "_Rows" => "rows" }.freeze

    # new passes its arguments to initialize; where the class has its own,
    # the conformance says so and the signature takes any arguments.
    INITIALIZE = "  def initialize: (*untyped, **untyped) ?{ (*untyped) -> untyped } -> void\n"

  # A contract may write a class inside a module (module ::ActionDispatch,
  # class Request). This lists every class, module, and interface with its
  # absolute name, so a nested one is found like a top-level one.
  def self.flatten(decls, outer = nil)
    decls.flat_map do |decl|
      next [] unless decl.respond_to?(:members) && decl.respond_to?(:name)
      name = decl.name.to_s
      name = "#{outer}::#{name}" if outer && !name.start_with?("::")
      name = "::#{name}" unless name.start_with?("::")
      copy = decl.dup
      copy.instance_variable_set(:@name, RBS::TypeName.parse(name))
      [copy] + flatten(decl.members, name)
    end
  end

  # A relative name in a nested declaration, looked up from the innermost
  # namespace out, as Ruby does.
  def self.resolve(by_name, owner, name)
    return name if name.start_with?("::")
    parts = owner.delete_prefix("::").split("::")
    parts.size.downto(0).map { "::" + (parts.first(_1) + [name]).join("::") }.find { by_name.key?(_1) } || "::#{name}"
  end

    def self.declared(decls)
      decls.flat_map(&:members).grep(RBS::AST::Members::MethodDefinition)
        .group_by(&:kind).transform_values { |defs| defs.map { _1.name.to_s } }
    end

    # The names a class answers from the signature: its own declarations, its
    # superclasses', and the modules any of them include or extend. An untyped
    # method on the class would hide a typed one from any of those.
    def self.answered(decls, name)
      by_name = decls.select { _1.respond_to?(:members) }.group_by { _1.name.to_s }
      seen = []
      queue = [name]
      names = Hash.new { |hash, key| hash[key] = [] }
      until queue.empty?
        current = queue.shift
        next if seen.include?(current)
        seen << current
        owned = by_name.fetch(current, [])
        declared(owned).each { |kind, list| names[kind].concat(list) }
        owned.each do |decl|
          queue << resolve(by_name, current, decl.super_class.name.to_s) if decl.respond_to?(:super_class) && decl.super_class
          decl.members.each do |member|
            case member
            when RBS::AST::Members::Include then queue << resolve(by_name, current, member.name.to_s)
            when RBS::AST::Members::Extend
              declared(by_name.fetch(resolve(by_name, current, member.name.to_s), [])).fetch(:instance, []).each { names[:singleton] << _1 }
            end
          end
        end
      end
      names
    end

    # Index operators a class answers, such as ActionController::Parameters'
    # []=, which the name pattern of the other lists leaves out.
    OPERATORS = %w[[] []=].freeze

    def self.operators(names, declared)
      ((names & OPERATORS) - declared).sort.map { "  def #{_1}: #{PortableApplication::UNTYPED}\n" }.join
    end

    def self.private_untyped(names, declared)
      (names.uniq - declared).grep(/\A[A-Za-z_]\w*[?!=]?\z/).sort.map { "  private def #{_1}: #{PortableApplication::UNTYPED}\n" }.join
    end

  # An association whose interfaces the model queries refined (a has_many
  # with an extension, or a through association) has its own collection and
  # query interfaces, copies of the target model's _Rows and _Query with
  # some return types changed. The conformance saw that such a collection is
  # a collection proxy and its query a relation, each answering what the
  # model's own rows and query answer. So each such interface takes the same
  # untyped methods as the one it copies, and never one that the copy
  # declares typed, or leaves out on purpose (a through collection refuses
  # create!). This gives, by interface, the one it copies.
  def self.associations(rows, observed)
    rows.flat_map do |kind, list|
      next [] unless observed && observed[kind.to_s]
      list.select { _1[:refined] }.flat_map do |row|
        target = "::#{row.fetch(:target)}"
        [[row.fetch(:interface), "#{target}::_Rows"], ["#{row.fetch(:interface)}Query", "#{target}::_Query"]]
      end
    end.to_h
  end

  def self.render(signature, output, associations = {})
      path = File.join(output, "library_surface_observations.json")
      return [signature, { unresolved: "no Rails surface conformance" }] unless File.file?(path)
      observation = JSON.parse(File.read(path))
      return [signature, { unresolved: observation["unresolved"] }] if observation["unresolved"]
      top = RBS::Parser.parse_signature(signature).last
      decls = flatten(top)
      text = signature.dup
      added = +""
      counts = {}
      observation.fetch("classes").each do |name, methods|
        owned = decls.select { _1.is_a?(RBS::AST::Declarations::Class) && _1.name.to_s == "::#{name}" }
        next if owned.empty?
        have = answered(decls, "::#{name}")
        instance = have.fetch(:instance, [])
        body = PortableApplication.untyped(methods.fetch("instance"), instance) + operators(methods.fetch("instance"), instance) +
          private_untyped(methods.fetch("private_instance"), instance + methods.fetch("instance")) +
          PortableApplication.untyped(methods.fetch("singleton"), have.fetch(:singleton, []), "self.")
        body << INITIALIZE if methods["initializes"] && !instance.include?("initialize")
        counts[name] = body.lines.size
        added << "class ::#{name}\n#{body}end\n" unless body.empty?
      end
      top.grep(RBS::AST::Declarations::Interface).group_by { _1.name.to_s }.each do |name, owned|
        # A named scope's own query interface answers what the query does.
        last = name.split("::").last
        copied = associations[name]
        key = INTERFACES[last] || ("query" if last.match?(/\A_[A-Z]\w*Scope\z/)) || (INTERFACES[copied.split("::").last] if copied)
        next unless key
        have = declared(owned).fetch(:instance, [])
        have += declared(decls.select { _1.name.to_s == copied }).fetch(:instance, []) if copied
        body = PortableApplication.untyped(observation.fetch("interfaces").fetch(key), have)
        counts[key] = (counts[key] || 0) + body.lines.size
        # An interface cannot be reopened, so its methods go into its one declaration.
        header = "interface #{name}\n"
        raise "Interface #{name} is not declared once" unless owned.one? && text.scan(header).one?
        text.sub!(header) { header + body }
      end
      [text + added, { versions: observation.fetch("versions"), added: counts,
        assumptions: ["a method a gem or the app adds at boot is not listed and stays refused"] }]
    end

    # On the first association above: a method of the library surface on its
    # collection and on its query, which the model queries alone (before)
    # refused, is accepted, and a name neither answers is still refused.
    def self.probe(signature, before, associations, rows)
      row = rows.find { associations.key?(_1[:interface]) }
      return { accepted: 0, rejected: 0 } unless row
      reader = row.key?(:association) ? row.fetch(:association) : row.fetch(:name)
      collection, query = [row.fetch(:interface), "#{row.fetch(:interface)}Query"].map do |interface|
        body = ->(text) { text[/^interface #{Regexp.escape(interface)}\n(.*?)^end\n/m, 1] or raise "Missing #{interface}" }
        added = body.(signature).scan(/^  def (\w+[?!]?): #{Regexp.escape(PortableApplication::UNTYPED)}$/).flatten -
          body.(before).scan(/^  def (\w+[?!]?):/).flatten
        added.reject { _1.start_with?("_") }.min or raise "No library surface on #{interface}"
      end
      ruby = <<~RUBY
        class SigfactoryAssociationSurfaceProbe
          def collection(owner) = owner.#{reader}.#{collection}
          def query(owner) = owner.#{reader}.where(id: 1).#{query}
          def unknown(owner) = owner.#{reader}.sigfactory_unknown
          def unknown_query(owner) = owner.#{reader}.where(id: 1).sigfactory_unknown
        end
      RUBY
      rbs = "class SigfactoryAssociationSurfaceProbe\n" +
        %w[collection query unknown unknown_query].map { "  def #{_1}: (::#{row.fetch(:owner)}) -> untyped\n" }.join + "end\n"
      lines = ->(text) { Chain.measure({ "app/association_surface_probe.rb" => ruby }, text + rbs)[:diagnostics].map { _1.values_at(:line, :id) }.sort }
      expected = [[4, "Ruby::NoMethod"], [5, "Ruby::NoMethod"]]
      raise "Unexpected association surface diagnostics" unless lines.(signature) == expected
      raise "The association surface probe was accepted before" unless lines.(before) == [[2, "Ruby::NoMethod"], [3, "Ruby::NoMethod"]] + expected
      { accepted: 2, rejected: expected.size, refused_before: 2, methods: [collection, query] }
    end

    def self.core_generics
      @core_generics ||= Dir[File.join(Gem.loaded_specs.fetch("rbs").full_gem_path, "core", "**", "*.rbs")]
        .flat_map { File.read(_1, encoding: "UTF-8").scan(/^class (\w+)\[/).flatten }.uniq
    end

    # The other framework classes and modules the app's sources name. One a
    # contract declares takes the methods it leaves out, as above. One no
    # contract declares is declared here with every method it answers,
    # untyped, under a superclass only where that superclass is already
    # declared or is Ruby's own, so the lists of its ancestors stand in for
    # the rest of its chain.
  # Runs before the skeletons, so an app class that mixes one of these in
  # can be declared.
  def self.declare(signature, output)
    path = File.join(output, "library_surface_observations.json")
    return [signature, { unresolved: "no Rails surface conformance" }] unless File.file?(path)
    observation = JSON.parse(File.read(path))
    return [signature, { unresolved: observation["unresolved"] }] if observation["unresolved"]
    counts = {}
    added = referenced(flatten(RBS::Parser.parse_signature(signature).last), observation.fetch("referenced", {}), counts)
    [signature + added, { added: counts }]
  end

  def self.referenced(decls, observed, counts)
      # A superclass with type parameters, such as KeyError, would need its
      # arguments, which the conformance does not know.
      generic = decls.select { _1.respond_to?(:type_params) && _1.type_params.any? }.map { _1.name.to_s.delete_prefix("::") } + core_generics
      kinds = decls.select { _1.respond_to?(:members) }.to_h { [_1.name.to_s.delete_prefix("::"), _1.class.name.split("::").last.downcase] }
      added = +""
      observed.sort_by { |name, _| [name.count(":"), name] }.each do |name, methods|
        kind = methods.fetch("kind")
        next if kinds.key?(name) && kinds[name] != kind
        namespace = name.split("::")[0..-2]
        # An outer name is written as a module only where it is a framework
        # root; any other one must be declared, here or before, since it may
        # be a class. A shallower name is declared first.
        next unless namespace.each_index.all? { |index| index.zero? || kinds.key?(namespace[0..index].join("::")) }
        have = kinds.key?(name) ? answered(decls, "::#{name}") : {}
        instance = have.fetch(:instance, [])
        body = PortableApplication.untyped(methods.fetch("instance"), instance) + operators(methods.fetch("instance"), instance) +
          private_untyped(methods.fetch("private_instance"), instance + methods.fetch("instance")) +
          PortableApplication.untyped(methods.fetch("singleton"), have.fetch(:singleton, []), "self.")
        body << INITIALIZE if methods["initializes"] && !instance.include?("initialize")
        next if kinds.key?(name) && body.empty?
        counts[name] = body.lines.size
        unless kinds.key?(name)
          namespace.each_index do |index|
            outer = namespace[0..index].join("::")
            next if kinds.key?(outer)
            kinds[outer] = "module"
            added << "module ::#{outer}\nend\n"
          end
          # Its own superclass where that is declared, else the nearest one
          # Ruby defines, so an error class keeps Exception's methods.
          superclass = [methods["superclass"], methods["core_superclass"]].compact
            .find { (kinds[_1] == "class" || Skeletons.core?(_1)) && !generic.include?(_1) }
          known = superclass
          kinds[name] = kind
          next added << "#{kind} ::#{name}#{" < ::#{superclass}" if kind == "class" && known}\n#{body}end\n"
        end
        added << "#{kind} ::#{name}\n#{body}end\n"
      end
      added
    end

    # A model's declaration is closed too: a reader its contract leaves out,
    # such as an association with options the contract does not read, would be
    # refused. This declares, untyped, each method a macro in the model's own
    # body defines that the model and its ancestors do not declare, and the
    # reader and writer of each column whose storage the schema step does not
    # type, such as a Postgres array or a time of day.
    # booted gives, by model, what a booted copy of the app answers, where
    # its model file is the checked one; each method there no contract types
    # is declared untyped too.
    def self.models(signature, files, rows, booted = {}, associations = {})
      names = rows.map { _1[:owner] }
      untyped_columns = rows.to_h do |row|
        # A column the model also declares itself, such as one an enum or a
        # normalizes with a codec of its own reads, still answers its reader.
        columns = row[:columns].select { ["unsupported storage", "explicit model definition"].include?(_1[:reason]) && _1[:name].to_s.match?(Schema::IDENT) }
        [row[:owner], columns.flat_map { [_1[:name], "#{_1[:name]}="] }]
      end
      decls = RBS::Parser.parse_signature(signature).last
      groups = Schema.model_nodes(files.select { |path, _| path.start_with?("app/models/") }, true)
      added = +""
      counts = {}
      names.each do |name|
        next unless decls.any? { _1.is_a?(RBS::AST::Declarations::Class) && _1.name.to_s == "::#{name}" }
        generated = groups.fetch(name, []).flat_map { |_, klass| PortableModelWriters.generated(klass) } + untyped_columns.fetch(name, [])
        have = answered(decls, "::#{name}")
        seen = booted.fetch(name, {})
        body = PortableApplication.untyped(generated + seen.fetch("instance", []), have.fetch(:instance, []))
        body << PortableApplication.untyped(seen.fetch("private_instance", []) - seen.fetch("instance", []),
          have.fetch(:instance, []) + generated).gsub("  def ", "  private def ")
        body << PortableApplication.untyped(seen.fetch("singleton", []), have.fetch(:singleton, []), "self.")
        next if body.empty?
        counts[name] = body.lines.size
        added << "class ::#{name}\n#{body}end\n"
      end
      # A relation of a model hands the model's class methods to the class
      # (Active Record's relation delegation), so the model's query and rows
      # interfaces answer each class method the booted copy lists, untyped.
      booted.each do |name, seen|
        singleton = seen.fetch("singleton", [])
        next if singleton.empty?
        kinds = %w[_Query _Rows] + signature.scan(/^interface ::#{Regexp.escape(name)}::(_[A-Z]\w*Scope)$/).flatten
        own = kinds.map { "::#{name}::#{_1}" }
        (own + associations.filter_map { |interface, copied| interface if own.include?(copied) }).each do |interface|
          head = "interface #{interface}\n"
          next unless signature.include?(head)
          have = answered(decls, interface).fetch(:instance, [])
          have += answered(decls, associations[interface]).fetch(:instance, []) if associations.key?(interface)
          body = PortableApplication.untyped(singleton, have)
          next if body.empty?
          signature = signature.sub(head) { head + body }
          counts[interface.delete_prefix("::")] = body.lines.size
        end
      end
      [signature + added, { added: counts }]
    end
  end
end
