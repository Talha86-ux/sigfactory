# frozen_string_literal: true

require_relative "portable_parameters"
require_relative "portable_routes"
require_relative "portable_included_routes"

module PortableApplication
  OBSERVED_BY = %w[application_conformance].freeze
  MARKERS = {
    "railties" => {
      "lib/rails.rb" => ["def application", "@application ||= (app_class.instance if app_class)"],
      "lib/rails/application.rb" => ["Rails.app_class = base", "def config # :nodoc:"],
      "lib/rails/engine.rb" => ["def routes(&block)", "@routes ||= config.route_set_class.new_with_config(config)"],
      "lib/rails/railtie/configuration.rb" => ["@@options[key] = args.first", "@@options[name]"]
    },
    "actionpack" => { "lib/action_dispatch/routing/route_set.rb" => [
      "def url_helpers(supports_path = true)", "@url_helpers_with_paths ||= generate_url_helpers(true)"
    ] }
  }.freeze

  def self.plan(lock, cache)
    sources = PortableParameters.sources(lock, cache, files: MARKERS)
    return { unresolved: "missing matching Rails application sources" } unless sources
    { lock: Digest::SHA256.hexdigest(lock), sources: }
  end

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
    require_call, initialize_call, extra = PortableSchema.parse(environment)
    return if extra || !require_call.is_a?(Prism::CallNode) || require_call.name != :require_relative ||
      require_call.receiver || require_call.block
    argument = require_call.arguments&.arguments
    return unless argument&.one? && argument.first.is_a?(Prism::StringNode) && argument.first.unescaped == "application"
    return unless initialize_call.is_a?(Prism::CallNode) && initialize_call.slice == "Rails.application.initialize!"
    apps = application_class(PortableSchema.parse(application))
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
      PortableSchema.parse(text).each do |node|
        node.breadth_first_search do |candidate|
          if candidate.is_a?(Prism::CallNode) && !candidate.arguments && !candidate.block &&
            candidate.receiver&.slice&.delete_prefix("::") == "Rails.application.config" && PortableSchema::IDENT.match?(candidate.name.to_s)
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
      PortableSchema.parse(text).each do |node|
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
      PortableSchema.parse(text).grep(Prism::SingletonClassNode).select { _1.expression.slice == "Rails.application" }.flat_map do |node|
        Sigfactory::Outline.of("module M\n#{node.body&.slice}\nend\n").flat_map(&:defined_methods)
          .reject(&:singleton).select { _1.visibility == "public" }.map(&:name)
      end
    end.uniq.grep(/\A[a-z_]\w*[?!=]?\z/).sort
  end

  def self.read_config(root)
    Dir.glob("config/**/*.rb", base: root).sort.to_h do |name|
      path = File.realpath(File.join(root, name))
      return unless path.start_with?(root + "/")
      [name, File.binread(path)]
    end
  end

  def self.wrapper(definition, options, paths)
    return unless definition.receiver.is_a?(Prism::SelfNode) && PortableSchema::IDENT.match?(definition.name.to_s)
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
      { target:, kind: "route", type: "(#{PortableRoutes::PATH_ARGUMENT}) -> ::String" }
    end
  end

  def self.wrappers(files, options, paths, signature)
    declarations = DependencyComposition.declarations(signature)
    methods = DependencyComposition.methods(declarations)
    owners = declarations.grep(RBS::AST::Declarations::Class).to_h { [_1.name.to_s, true] }
    PortableSchema.model_nodes(files).flat_map do |owner, entries|
      next [] unless entries.one? && owners["::#{owner}"]
      path, klass = entries.first
      next [] unless path.start_with?("app/", "lib/") && klass.body.is_a?(Prism::StatementsNode)
      next [] unless !klass.superclass || %w[Object ::Object].include?(klass.superclass.slice)
      body = klass.body.body
      next [] unless body.all? { _1.is_a?(Prism::DefNode) || (_1.is_a?(Prism::CallNode) && PortableIncludedRoutes.inclusion?(_1)) }
      body.grep(Prism::DefNode).select(&:receiver).group_by(&:name).filter_map do |name, definitions|
        next unless definitions.one? && !methods.key?(["::#{owner}", :singleton, name.to_s])
        definition = definitions.first
        fact = wrapper(definition, options, paths)
        fact&.merge(owner:, path:, name: name.to_s, line: definition.location.start_line,
          source_sha256: Digest::SHA256.hexdigest(files.fetch(path)))
      end
    end
  end

  # No **untyped: with it, Steep reads a braceless hash such as
  # routing(/x/ => :inbox) as keywords and refuses the non-Symbol key, while
  # a rest of positionals alone takes keywords as a hash.
  UNTYPED = "(*untyped) ?{ (*untyped, **untyped) -> untyped } -> untyped"

  # Declares each listed method untyped, so a closed declaration refuses
  # nothing the booted object answers. Operators and other names RBS cannot
  # spell without quoting are left out; a call to one stays refused.
  def self.untyped(names, declared, prefix = "")
    (names.uniq - declared).grep(/\A[A-Za-z_]\w*[?!=]?\z/).sort.map { "  def #{prefix}#{_1}: #{UNTYPED}\n" }.join
  end

  def self.render(root, files, report, output, text, cache)
    path = File.join(output, "application_observations.json")
    return [text, { unresolved: "no Rails application conformance" }] unless File.file?(path)
    observation = JSON.parse(File.binread(path))
    return [text, { unresolved: observation["unresolved"] }] if observation["unresolved"]
    expected = plan(File.binread(File.join(root, "Gemfile.lock")), cache)
    raise "Different Rails application evidence" unless observation.slice("lock", "sources") == JSON.parse(JSON.generate(expected))
    config = read_config(root)
    return [text, { unresolved: "configuration source outside application root" }] unless config
    app = boot(config)
    return [text, { unresolved: "no conventional Rails application boot" }] unless app
    if (files.values + config.values).any? { _1.match?(/\bRails\s*\.\s*(?:application|app_class)\s*=(?!=)/) }
      return [text, { unresolved: "Rails application can be replaced in the analyzed source" }]
    end

    options = config_contract(app, files, config, observation.fetch("reserved_config"))
    paths = report.dig(:routes, :observation, "paths") || []
    return [text, { unresolved: "no backed Rails application readers" }] if options.empty? && paths.empty?
    signature = text.dup
    library = observation.fetch("library_methods")
    # Methods the app defines on the application object itself, in
    # `class << Rails.application`, belong to that one object: Rails.application
    # answers them, and other instances of the class do not.
    own = singleton_methods(files.merge(config))
    unless own.empty?
      signature << "module ::Rails\n  interface _ApplicationObject\n" \
                   "#{own.map { "    def #{_1}: #{UNTYPED}\n" }.join}  end\nend\n"
    end
    application_type = own.empty? ? "::Rails::Application" : "(::Rails::Application & ::Rails::_ApplicationObject)"
    signature << "module ::Rails\n  def self.application: () -> #{application_type}\n"
    signature << untyped(library.fetch("rails"), %w[application], "self.")
    signature << "end\n"
    signature << "class ::Rails::Application\n"
    signature << "  def routes: () -> ::Rails::_ApplicationRoutes\n" if paths.any?
    signature << "  def config: () -> ::Rails::_ApplicationConfig\n" if options.any?
    signature << untyped(library.fetch("application"), [*("routes" if paths.any?), *("config" if options.any?)])
    signature << "end\n"
    if paths.any?
      unless report.dig(:routes, :helpers)
        signature << <<~RBS
          module ::ActionDispatch
          end
          module ::ActionDispatch::Routing
            interface _PathParameter
              def to_param: () -> ::String?
            end
          end
        RBS
      end
      signature << "interface ::Rails::_ApplicationRoutes\n"
      signature << "  def url_helpers: () -> (::Module & ::Rails::_ApplicationUrlHelpers)\n"
      signature << untyped(library.fetch("routes"), %w[url_helpers])
      signature << "end\n"
      signature << "interface ::Rails::_ApplicationUrlHelpers\n"
      paths.each { |helper| signature << "  def #{helper.fetch('name')}: #{PortableRoutes.overloads(helper).join("\n    | ")}\n" }
      # The app's own helpers the contract does not type: each URL form, and
      # the routes the conformance could not observe.
      names = paths.map { _1.fetch("name") }
      own = names.map { _1.sub(/_path\z/, "_url") } +
        (report.dig(:routes, :observation, "unresolved_helpers") || {}).keys.flat_map { [_1, _1.sub(/_path\z/, "_url")] }
      signature << untyped(library.fetch("url_helpers") + own, names)
      signature << "end\n"
    end
    if options.any?
      signature << "interface ::Rails::_ApplicationConfig\n"
      options.each { |option| signature << "  def #{option.fetch(:name)}: () -> #{option.fetch(:type)}\n" }
      signature << "end\n"
    end
    included_routes = PortableIncludedRoutes.scan(files, paths, signature)
    signature << PortableIncludedRoutes.members(included_routes, paths)
    forwarders = wrappers(files, options, paths, signature)
    forwarders.group_by { _1.fetch(:owner) }.each do |owner, members|
      signature << "class ::#{owner}\n"
      members.each { |member| signature << "  def self.#{member.fetch(:name)}: #{member.fetch(:type)}\n" }
      signature << "end\n"
    end
    [signature, { observation:, options:, paths:, included_routes:, forwarders:, config_hashes: config.slice("config/application.rb", "config/environment.rb")
      .transform_values { Digest::SHA256.hexdigest(_1) }, assumptions: ["Configuration and application boot run before app code",
        "Rails keeps the configured application and routes", "Literal configuration assignments are not replaced later"] }]
  end

  def self.probe(signature, report)
    helper = report.fetch(:paths, []).find { _1.fetch("required").any? }
    return { accepted: 0, rejected: 0 } unless helper
    route = "Rails.application.routes.url_helpers.#{helper.fetch('name')}"
    arguments = Array.new(helper.fetch("required").size, '"marker"').join(", ")
    ruby = <<~RUBY
      class SigfactoryApplicationProbe
        def valid = #{route}(#{arguments})
        def invalid = #{route}
      end
    RUBY
    rbs = <<~RBS
      class SigfactoryApplicationProbe
        def valid: () -> ::String
        def invalid: () -> ::String
      end
    RBS
    actual = Portable.measure({ "app/application_probe.rb" => ruby }, signature + rbs)[:diagnostics]
    expected = [[3, "Ruby::UnresolvedOverloading"]]
    raise "Unexpected application diagnostics #{actual}" unless actual.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: 1, rejected: expected.size }
  end

  def self.probe_wrappers(signature, report)
    forwarders = report.fetch(:forwarders, [])
    return { accepted: 0, rejected: 0 } if forwarders.empty?
    ruby = ["class SigfactoryApplicationWrapperProbe"]
    rbs = ruby.dup
    expected = []
    forwarders.each_with_index do |fact, index|
      argument = fact.fetch(:kind) == "route" ? '("marker")' : ""
      call = "::#{fact.fetch(:owner)}.#{fact.fetch(:name)}#{argument}"
      ruby << "  def valid_#{index} = #{call}" << "  def invalid_#{index} = #{call}"
      rbs << "  def valid_#{index}: () -> ::String" << "  def invalid_#{index}: () -> ::Integer"
      expected << [ruby.size, "Ruby::MethodBodyTypeMismatch"]
    end
    actual = Portable.measure({ "app/application_wrapper_probe.rb" => (ruby << "end\n").join("\n") },
      signature + (rbs << "end\n").join("\n"))[:diagnostics]
    raise "Unexpected Rails wrapper diagnostics #{actual}" unless actual.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: forwarders.size, rejected: expected.size }
  end
end

if $PROGRAM_NAME == __FILE__
  lock, cache = ARGV
  puts JSON.pretty_generate(PortableApplication.plan(File.binread(lock), cache))
end
