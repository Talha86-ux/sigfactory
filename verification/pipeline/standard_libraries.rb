# frozen_string_literal: true

require "json"
require "rbs"
require_relative "../web/portable_application"

module Pipeline
  # The rbs gem's signature of a standard library is closed: a class it
  # declares refuses every method it does not list. A gem adds methods to
  # such classes, as Active Support does to ERB::Util, and a class of a
  # library answers what a gem added to its superclass, as BigDecimal does
  # for Numeric. This adds each method the loaded class answers and no
  # signature declares, untyped, so the stage that reads those signatures
  # refuses nothing Ruby answers. It types nothing.
  #
  # A method the library's signature declares and a gem defines again keeps
  # the signature's type, because RBS takes no second declaration of it. The
  # report names each one.
  #
  #   ruby verification/pipeline/standard_libraries.rb > standard_library_plan.json
  module StandardLibraries
    def self.root = File.join(Gem.loaded_specs.fetch("rbs").full_gem_path, "stdlib")

    # Every class and module the rbs gem declares for a standard library,
    # with the library, for the surface conformance: it has no rbs of its own.
    # A library's signature also reopens classes of Ruby's core, as json does
    # for Array. Those are left out: what a gem adds to a core class is the
    # work of the contracts on core extensions, and is not decided here.
    def self.plan
      core = Dir[File.join(File.dirname(root), "core", "**", "*.rbs")].flat_map do |path|
        declarations(RBS::Parser.parse_signature(File.read(path, encoding: "UTF-8")).last).map(&:first)
      end.to_set
      names = {}
      Dir[File.join(root, "*")].sort.each do |folder|
        Dir[File.join(folder, "**", "*.rbs")].sort.each do |path|
          declarations(RBS::Parser.parse_signature(File.read(path, encoding: "UTF-8")).last).each do |name, kind|
            names[name] ||= { kind: kind, library: File.basename(folder) } unless core.include?(name)
          end
        end
      end
      { names: names }
    end

    def self.declarations(decls, outer = nil)
      decls.flat_map do |decl|
        next [] unless decl.is_a?(RBS::AST::Declarations::Class) || decl.is_a?(RBS::AST::Declarations::Module)
        name = decl.name.to_s
        name = name.start_with?("::") || !outer ? name.delete_prefix("::") : "#{outer}::#{name}"
        [[name, decl.is_a?(RBS::AST::Declarations::Class) ? "class" : "module"]] + declarations(decl.members, name)
      end
    end

    def self.private_untyped(names, declared)
      (names.uniq - declared).grep(/\A[A-Za-z_]\w*[?!=]?\z/).sort.map { "  private def #{_1}: #{PortableApplication::UNTYPED}\n" }.join
    end

    # libraries are the ones the stage names for the checker. The methods a
    # class has are read from them, from RBS core, and from the signature, so
    # a method a contract declared is not declared again.
    def self.render(signature, output, libraries)
      path = File.join(output, "library_surface_observations.json")
      return [signature, { unresolved: "no Rails surface conformance" }] unless File.file?(path)
      observation = JSON.parse(File.read(path))
      return [signature, { unresolved: observation["unresolved"] }] if observation["unresolved"]
      observed = observation["standard_libraries"] or return [signature, { unresolved: "the surface conformance lists no class of a standard library" }]
      loader = RBS::EnvironmentLoader.new
      libraries.each { loader.add(library: _1) }
      added, report = surface(loader, signature, observed.select { |_, seen| libraries.include?(seen.fetch("library")) },
        Gem.loaded_specs.fetch("rbs").full_gem_path)
      text = signature + added
      RBS::Parser.parse_signature(text)
      [text, report]
    end

    # observed is what the conformance listed of each loaded class or module;
    # shipped is the folder whose signatures are the libraries' own.
    def self.surface(loader, signature, observed, shipped)
      environment = RBS::Environment.from_loader(loader)
      buffer = RBS::Buffer.new(name: "application.rbs", content: signature)
      _, directives, decls = RBS::Parser.parse_signature(buffer)
      environment.add_source(RBS::Source::RBS.new(buffer, directives, decls))
      environment = environment.resolve_type_names
      builder = RBS::DefinitionBuilder.new(env: environment)
      added = +""
      counts = {}
      displaced = {}
      skipped = {}
      observed.sort.each do |name, seen|
        type_name = RBS::TypeName.parse("::#{name}")
        entry = environment.class_decls[type_name]
        next unless entry.is_a?(seen.fetch("kind") == "class" ? RBS::Environment::ClassEntry : RBS::Environment::ModuleEntry)
        begin
          instance = builder.build_instance(type_name).methods
          singleton = builder.build_singleton(type_name).methods
        rescue RBS::BaseError => error
          next skipped[name] = error.class.name
        end
        have = instance.keys.map(&:to_s)
        body = PortableApplication.untyped(seen.fetch("instance"), have) +
          private_untyped(seen.fetch("private_instance"), have + seen.fetch("instance")) +
          PortableApplication.untyped(seen.fetch("singleton"), singleton.keys.map(&:to_s), "self.")
        again = declared_under(instance, seen.dig("outside", "instance"), shipped).map { "##{_1}" } +
          declared_under(singleton, seen.dig("outside", "singleton"), shipped).map { ".#{_1}" }
        displaced[name] = again unless again.empty?
        next if body.empty?
        counts[name] = body.lines.size
        parameters = entry.type_params.map(&:to_s)
        added << "#{seen.fetch("kind")} ::#{name}#{"[#{parameters.join(", ")}]" unless parameters.empty?}\n#{body}end\n"
      end
      [added, { added: counts, displaced: displaced, skipped: skipped,
                assumptions: ["a method a gem defines again over one that a library's signature declares keeps the signature's type"] }]
    end

    # The names among these that a signature file of the folder declares.
    def self.declared_under(methods, names, folder)
      names.to_a.select do |name|
        method = methods[name.to_sym] or next false
        method.defs.any? { _1.member.location&.buffer&.name.to_s.start_with?(folder) }
      end.sort
    end
  end
end

puts JSON.pretty_generate(Pipeline::StandardLibraries.plan) if $PROGRAM_NAME == __FILE__
