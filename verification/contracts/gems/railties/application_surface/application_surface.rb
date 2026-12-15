# frozen_string_literal: true

# The contract of the application object: `Rails.application`, the
# configuration options the application assigns once to a String and its
# code reads, the route set and its URL helpers, the classes that include
# those helpers, and the class methods that only forward to one of them.
# It writes only for an application that boots the conventional way, from
# config/environment.rb, with one Rails::Application class that overrides
# none of the methods the contract reads. Every other public method of
# Rails, the application, the route set, and the helper module is declared
# untyped, so the closed types refuse none of them. README.md beside this
# file says what it stands on.
#
# Boundary: this file reads the application's configuration files, its
# checked files, the routes that the routes stage observed, and what the
# conformance saw, and writes signatures. It boots nothing;
# application_surface_conformance.rb boots the application.
#
# PortableApplication.untyped stays outside this folder: other stages call
# it too.

require "digest"
require "prism"
require_relative "../../../contract"
require_relative "../../../../../lib/sigfactory/outline"
require "readers/schema"
require_relative "../../actionpack/routes/route_shapes"
require_relative "included_routes"
require_relative "../../../../web/portable_application"

module Contracts
  class ApplicationSurface < Contract
    about "Rails.application, its string configuration options, its route set and URL helpers, the classes that include those helpers, and the class methods that forward to one of them."
    # The model queries are the last stage before it; no stage reads a
    # measure there.
    after "model_queries"

    at_run_time "Rails.app_class and Rails @application", assumed: "The application installed at boot stays the instance of the class found in the application file."
    at_run_time "self.class.called_from and @config", assumed: "The application root and the cached configuration belong to that same application."
    at_run_time "ActiveSupport before_configuration hooks and @@options", assumed: "Boot and later code leave the literal configuration values used by the contract in place."
    at_run_time "config.route_set_class and @routes", assumed: "The application keeps its configured route set with the helpers seen at boot."
    at_run_time "@url_helpers_with_paths and @url_helpers_without_paths", assumed: "Each cached module still provides the helpers for the corresponding route set."

    stands_on "railties",
      "lib/rails.rb" => ["def application", "@application ||= (app_class.instance if app_class)", "def configuration"],
      "lib/rails/application.rb" => ["Rails.app_class = base", "def config # :nodoc:"],
      "lib/rails/engine.rb" => ["def routes(&block)", "@routes ||= config.route_set_class.new_with_config(config)"],
      "lib/rails/railtie/configuration.rb" => ["@@options[key] = args.first", "@@options[name]"]
    stands_on "actionpack",
      "lib/action_dispatch/routing/route_set.rb" => [
        "def url_helpers(supports_path = true)", "@url_helpers_with_paths ||= generate_url_helpers(true)"
      ]

    # It boots the shop and reads the application, its configuration, and
    # its route set.
    observed_by "application_surface_conformance"
    assumes "Configuration and application boot run before app code",
      "Rails keeps the configured application and routes",
      "Literal configuration assignments are not replaced later"

    # Rails.application returns the instance of the app's own subclass of
    # Rails::Application, which the booted app names. It keeps it in
    # @application, which `Rails.application =` can replace with any
    # value, so a call of that writer in the app takes the type away.
    gives "Rails::<<self#application", "() -> ::%{application}", by: ["Rails::<<self#application"],
                                                                keeps: "@application", writers: ["application="], expands: "rails_application"
    # An application's config is the one Configuration it keeps in
    # @config, which `config=` can replace with any value.
    gives "Rails::Application#config", "() -> ::Rails::Application::Configuration", by: ["Rails::Application#config"],
                                                                                    keeps: "@config", writers: ["config="]
    # Rails.configuration reads the application's config, so its type
    # stands while both of those keep theirs.
    gives "Rails::<<self#configuration", "() -> ::Rails::Application::Configuration",
          by: ["Rails::<<self#configuration", "Rails::<<self#application", "Rails::Application#config"]

    UNTYPED = PortableApplication::UNTYPED

    def self.application_class(statements)
      statements.flat_map do |node|
        case node
        when Prism::ModuleNode then application_class(node.body.is_a?(Prism::StatementsNode) ? node.body.body : [])
        when Prism::ClassNode then node.superclass&.slice&.delete_prefix("::") == "Rails::Application" ? [node] : []
        else []
        end
      end
    end

    def self.boot(files)
      application = files["config/application.rb"]
      environment = files["config/environment.rb"]
      return unless application && environment
      require_call, initialize_call, extra = Schema.parse(environment)
      return if extra || !require_call.is_a?(Prism::CallNode) || require_call.name != :require_relative ||
        require_call.receiver || require_call.block
      argument = require_call.arguments&.arguments
      return unless argument&.one? && argument.first.is_a?(Prism::StringNode) && argument.first.unescaped == "application"
      return unless initialize_call.is_a?(Prism::CallNode) && initialize_call.slice == "Rails.application.initialize!"
      apps = application_class(Schema.parse(application))
      return unless apps.one? && (apps.first.body.nil? || apps.first.body.is_a?(Prism::StatementsNode))
      app = apps.first
      overrides = app.breadth_first_search do |node|
        node.is_a?(Prism::DefNode) && %i[instance initialize initialize! routes config].include?(node.name)
      end
      app unless overrides
    end

    def self.config_reads(files)
      files.values.flat_map do |text|
        names = []
        Schema.parse(text).each do |node|
          node.breadth_first_search do |candidate|
            if candidate.is_a?(Prism::CallNode) && !candidate.arguments && !candidate.block &&
              candidate.receiver&.slice&.delete_prefix("::") == "Rails.application.config" && Schema::IDENT.match?(candidate.name.to_s)
              names << candidate.name.to_s
            end
            false
          end
        end
        names
      end.uniq
    end

    def self.config_contract(app, files, config, reserved)
      names = config_reads(files) - reserved
      writes = Hash.new(0)
      (files.values + config.values).each do |text|
        Schema.parse(text).each do |node|
          node.breadth_first_search do |candidate|
            if candidate.is_a?(Prism::CallNode) && candidate.name.to_s.end_with?("=")
              writes[candidate.name.to_s.delete_suffix("=")] += 1
            end
            false
          end
        end
      end
      (app.body&.body || []).grep(Prism::CallNode).filter_map do |call|
        next unless call.receiver&.slice == "config" && !call.block
        name = call.name.to_s.delete_suffix("=")
        next unless call.name == :"#{name}=" && names.include?(name) && writes[name] == 1
        arguments = call.arguments&.arguments
        next unless arguments&.one? && arguments.first.is_a?(Prism::StringNode)
        { name:, line: call.location.start_line, type: "::String" }
      end
    end

    # The public methods `class << Rails.application` bodies define.
    def self.singleton_methods(files)
      files.values.flat_map do |text|
        Schema.parse(text).grep(Prism::SingletonClassNode).select { _1.expression.slice == "Rails.application" }.flat_map do |node|
          Sigfactory::Outline.of("module M\n#{node.body&.slice}\nend\n").flat_map(&:defined_methods)
            .reject(&:singleton).select { _1.visibility == "public" }.map(&:name)
        end
      end.uniq.grep(/\A[a-z_]\w*[?!=]?\z/).sort
    end

    # The application's configuration files, or nil when one of them is
    # outside its root.
    def self.read_config(root)
      Dir.glob("config/**/*.rb", base: root).sort.to_h do |name|
        path = File.realpath(File.join(root, name))
        return unless path.start_with?(root + "/")
        [name, File.binread(path)]
      end
    end

    def self.wrapper(definition, options, paths)
      return unless definition.receiver.is_a?(Prism::SelfNode) && Schema::IDENT.match?(definition.name.to_s)
      return unless definition.body.is_a?(Prism::StatementsNode) && definition.body.body.one?
      call = definition.body.body.first
      return unless call.is_a?(Prism::CallNode) && !call.block && !call.safe_navigation?
      receiver = call.receiver&.slice&.delete_prefix("::")
      target = call.name.to_s
      case receiver
      when "Rails.application.config"
        option = options.find { _1.fetch(:name) == target }
        return unless option && !definition.parameters && !call.arguments
        { target:, kind: "config", type: "() -> #{option.fetch(:type)}" }
      when "Rails.application.routes.url_helpers"
        helper = paths.find { _1.fetch("name") == target && _1.fetch("required").one? }
        params = definition.parameters
        return unless helper && params&.compact_child_nodes&.one? && params.requireds.one?
        parameter = params.requireds.first
        return unless parameter.is_a?(Prism::RequiredParameterNode)
        input = call.arguments&.arguments
        return unless input&.one? && input.first.is_a?(Prism::LocalVariableReadNode) && input.first.depth.zero? && input.first.name == parameter.name
        { target:, kind: "route", type: "(#{RouteShapes::PATH_ARGUMENT}) -> ::String" }
      end
    end

    def self.wrappers(files, options, paths, signature)
      declarations = DependencyComposition.declarations(signature)
      methods = DependencyComposition.methods(declarations)
      owners = declarations.grep(RBS::AST::Declarations::Class).to_h { [_1.name.to_s, true] }
      Schema.model_nodes(files).flat_map do |owner, entries|
        next [] unless entries.one? && owners["::#{owner}"]
        path, klass = entries.first
        next [] unless path.start_with?("app/", "lib/") && klass.body.is_a?(Prism::StatementsNode)
        next [] unless !klass.superclass || %w[Object ::Object].include?(klass.superclass.slice)
        body = klass.body.body
        next [] unless body.all? { _1.is_a?(Prism::DefNode) || (_1.is_a?(Prism::CallNode) && IncludedRoutes.inclusion?(_1)) }
        body.grep(Prism::DefNode).select(&:receiver).group_by(&:name).filter_map do |name, definitions|
          next unless definitions.one? && !methods.key?(["::#{owner}", :singleton, name.to_s])
          definition = definitions.first
          fact = wrapper(definition, options, paths)
          fact&.merge(owner:, path:, name: name.to_s, line: definition.location.start_line,
            source_sha256: Digest::SHA256.hexdigest(files.fetch(path)))
        end
      end
    end

    def self.untyped(...) = PortableApplication.untyped(...)

    def self.write(page)
      config = read_config(page.run.root) || page.stop("configuration source outside application root")
      app = boot(config) || page.stop("no conventional Rails application boot")
      files = page.files
      if (files.values + config.values).any? { _1.match?(/\bRails\s*\.\s*(?:application|app_class)\s*=(?!=)/) }
        page.stop("Rails application can be replaced in the analyzed source")
      end
      seen = page.observed
      options = config_contract(app, files, config, seen.fetch("reserved_config"))
      paths = page.report.dig(:contracts, :routes, :observation, "paths") || []
      page.stop("no backed Rails application readers") if options.empty? && paths.empty?
      library = seen.fetch("library_methods")
      # The included routes and the forwarders read the signatures with this
      # contract's own declarations in them.
      signature = page.text.dup
      added = +""
      # Methods the app defines on the application object itself, in
      # `class << Rails.application`, belong to that one object: Rails.application
      # answers them, and other instances of the class do not.
      own = singleton_methods(files.merge(config))
      unless own.empty?
        added << "module ::Rails\n  interface _ApplicationObject\n" \
                 "#{own.map { "    def #{_1}: #{UNTYPED}\n" }.join}  end\nend\n"
      end
      application_type = own.empty? ? "::Rails::Application" : "(::Rails::Application & ::Rails::_ApplicationObject)"
      added << "module ::Rails\n  def self.application: () -> #{application_type}\n"
      added << untyped(library.fetch("rails"), %w[application], "self.")
      added << "end\n"
      added << "class ::Rails::Application\n"
      added << "  def routes: () -> ::Rails::_ApplicationRoutes\n" if paths.any?
      added << "  def config: () -> ::Rails::_ApplicationConfig\n" if options.any?
      added << untyped(library.fetch("application"), [*("routes" if paths.any?), *("config" if options.any?)])
      added << "end\n"
      if paths.any?
        unless page.report.dig(:contracts, :routes, :helpers)
          added << <<~RBS
            module ::ActionDispatch
            end
            module ::ActionDispatch::Routing
              interface _PathParameter
                def to_param: () -> ::String?
              end
            end
          RBS
        end
        added << "interface ::Rails::_ApplicationRoutes\n"
        added << "  def url_helpers: () -> (::Module & ::Rails::_ApplicationUrlHelpers)\n"
        added << untyped(library.fetch("routes"), %w[url_helpers])
        added << "end\n"
        added << "interface ::Rails::_ApplicationUrlHelpers\n"
        paths.each { |helper| added << "  def #{helper.fetch('name')}: #{RouteShapes.overloads(helper).join("\n    | ")}\n" }
        # The app's own helpers the contract does not type: each URL form, and
        # the routes the conformance could not observe.
        names = paths.map { _1.fetch("name") }
        own = names.map { _1.sub(/_path\z/, "_url") } +
          (page.report.dig(:contracts, :routes, :observation, "unresolved_helpers") || {}).keys.flat_map { [_1, _1.sub(/_path\z/, "_url")] }
        added << untyped(library.fetch("url_helpers") + own, names)
        added << "end\n"
      end
      if options.any?
        added << "interface ::Rails::_ApplicationConfig\n"
        options.each { |option| added << "  def #{option.fetch(:name)}: () -> #{option.fetch(:type)}\n" }
        added << "end\n"
      end
      included_routes = IncludedRoutes.scan(files, paths, signature + added)
      added << IncludedRoutes.members(included_routes, paths)
      forwarders = wrappers(files, options, paths, signature + added)
      forwarders.group_by { _1.fetch(:owner) }.each do |owner, members|
        added << "class ::#{owner}\n"
        members.each { |member| added << "  def self.#{member.fetch(:name)}: #{member.fetch(:type)}\n" }
        added << "end\n"
      end
      page.add(added)
      page.note(options:, paths:, included_routes:, forwarders:,
        config_hashes: config.slice("config/application.rb", "config/environment.rb").transform_values { Digest::SHA256.hexdigest(_1) })
    end

    # One class holds the three groups of uses: a route helper through
    # Rails.application, each forwarder, and a helper on a class that
    # includes the URL helpers, which the class inherits from for that.
    def self.examples(probe, report)
      paths = report.fetch("paths")
      if (row = report.fetch("included_routes").first)
        owner = "::#{row.fetch('owner')}"
        name = row.fetch("methods").first
        helper = paths.find { _1.fetch("name") == name }
        probe.inherits owner
        probe.accepts "#{name}(#{Array.new(helper.fetch('required').size, '"marker"').join(', ')})", as: "::String"
        probe.refuses "#{name}(#{Array.new(helper.fetch('required').size, '"marker"').join(', ')})", as: "::Integer"
        if row["constructor"]
          probe.accepts "#{owner}.new(nil)", as: owner
          probe.refuses "#{owner}.new", as: "void", because: "Ruby::InsufficientPositionalArguments"
        end
      end
      if (helper = paths.find { _1.fetch("required").any? })
        route = "Rails.application.routes.url_helpers.#{helper.fetch('name')}"
        probe.accepts "#{route}(#{Array.new(helper.fetch('required').size, '"marker"').join(', ')})", as: "::String"
        probe.refuses route, as: "::String", because: "Ruby::UnresolvedOverloading"
      end
      report.fetch("forwarders").each do |fact|
        call = "::#{fact.fetch('owner')}.#{fact.fetch('name')}#{'("marker")' if fact.fetch('kind') == 'route'}"
        probe.accepts call, as: "::String"
        probe.refuses call, as: "::Integer"
      end
    end

    # The two sides of one check: what the report says the signatures must
    # be, and what the written RBS declares. Lean compares them.
    def self.certify(lean, report, signatures)
      sources = report.fetch("config_hashes")
      # The boot files around the types, which no Lean theorem speaks of.
      raise "Missing Rails boot sources" unless sources.keys.sort == %w[config/application.rb config/environment.rb]
      paths = report.fetch("paths")
      options = report.fetch("options")
      helpers = paths.to_h { [_1.fetch("name"), _1] }
      option_types = options.to_h { [_1.fetch("name"), _1.fetch("type")] }
      # A method declared once, with each overload as RBS prints it, or none.
      declared = lambda do |owner, name, kind = :instance|
        methods = signatures.methods(owner, name.to_sym, kind:)
        methods.one? ? methods.first.overloads.map { _1.method_type.to_s } : []
      end
      single = ->(owner, name, kind = :instance) { (types = declared.(owner, name, kind)).one? ? types.first : nil }
      method = lambda do |owner, singleton, name, overloads|
        lean.record(owner: lean.word(owner), singleton: singleton.to_s, name: lean.word(name), overloads: lean.list(overloads.map { lean.string(_1) }))
      end
      expected = []
      written = []
      record = lambda do |owner, singleton, name, overloads|
        expected << method.(owner, singleton, name, overloads)
        actual = declared.(owner, name, singleton ? :singleton : :instance)
        written << method.(owner, singleton, name, actual) unless actual.empty?
      end
      route = ->(helper) { RouteShapes.overloads(helper).map { RBS::Parser.parse_method_type(_1).to_s } }

      paths.each { record.("::Rails::_ApplicationUrlHelpers", false, _1.fetch("name"), route.(_1)) }
      options.each { record.("::Rails::_ApplicationConfig", false, _1.fetch("name"), ["() -> #{_1.fetch('type')}"]) }
      report.fetch("included_routes").each do |row|
        owner = "::#{row.fetch('owner')}"
        row.fetch("methods").each do |name|
          helper = helpers.fetch(name)
          raise "Unchecked route inclusion" unless helper.fetch("included")
          record.(owner, false, name, route.(helper))
        end
        record.(owner, false, "initialize", ["(top) -> void"]) if row["constructor"]
      end
      report.fetch("forwarders").each do |row|
        target = row.fetch("target")
        type = case row.fetch("kind")
        when "config" then "() -> #{option_types.fetch(target)}"
        when "route"
          raise "Different Rails wrapper arity" unless helpers.fetch(target).fetch("required").one?
          "(#{RouteShapes::PATH_ARGUMENT}) -> ::String"
        else raise "Unsupported Rails wrapper"
        end
        record.("::#{row.fetch('owner')}", true, row.fetch("name"), [RBS::Parser.parse_method_type(type).to_s])
      end

      option = ->(value) { value.nil? ? "none" : "(some #{lean.word(value)})" }
      # The conformance's four holds passed, or it stopped the run before
      # this contract wrote.
      observed = lean.record(beforeBoot: "true", afterBoot: "true", routeModule: "true", dynamicOption: "true",
        hasPaths: paths.any?.to_s, hasOptions: options.any?.to_s, methods: lean.list(expected))
      written_side = lean.record(
        application: option.(single.("::Rails", :application, :singleton)),
        routes: option.(single.("::Rails::Application", :routes)),
        urlHelpers: option.(single.("::Rails::_ApplicationRoutes", :url_helpers)),
        config: option.(single.("::Rails::Application", :config)),
        methods: lean.list(written)
      )
      lean.state "accepts #{observed} #{written_side} = true", by: Lean::DECIDED,
        about: "The written surface is the one the report gives."
    end
  end
end
