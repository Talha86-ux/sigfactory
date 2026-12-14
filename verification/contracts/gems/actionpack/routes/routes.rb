# frozen_string_literal: true

# The contract of named route helpers: each `_path` helper that the
# application's routes give, on its controllers, and on a controller test,
# a system test, and a view where those reach the routes, with the
# to_param that a path argument answers. README.md beside this file says
# what it stands on.
#
# Boundary: this file reads the application's files, what the
# conformance saw its routes give, and the reports of the stages before
# it, and writes signatures. It boots no application;
# routes_conformance.rb does.

require_relative "../../../contract"
require_relative "route_plan"
require_relative "route_queries"
require_relative "../../../../web/portable_routes"
require_relative "../../../../web/portable_application"

module Contracts
  class Routes < Contract
    about "Named route helpers: each _path helper of the application's routes, with its path keys, its format, and its query keys."
    # It reads the controllers that strong_parameters stands on.
    after "strong_parameters"

    stands_on "actionpack",
      "lib/action_dispatch/routing/mapper.rb" => ["def resources(*resources, concerns: nil, **options, &block)", "def member(&block)"],
      "lib/action_dispatch/routing/route_set.rb" => ['path_name = :"#{name}_path"', "@arg_size       = @required_parts.size", "value = args[i].to_param"]
    at_run_time "the routes the application draws", guarded: "the conformance draws the rows of the plan, or the application's own draw block, in a fresh route set of the booted application"
    at_run_time "the to_param of a path argument", guarded: "the signature takes a String, an Integer, or a _PathParameter whose to_param gives String or nil"
    # Only the application's own draw block says which routes it gives.
    observed_by "routes_conformance", on: :application
    assumes "standard Rails inflector and draw context", "controller receives the app's routes",
      "standard path helper options on normal return", "no custom helper replacement",
      "no gem replaces Active Record's to_param, where the default to_param is typed",
      "a controller test names the controller it tests, where a controller test reaches the routes",
      "a system test's routes are the app's, where a system test reaches the routes"

    # The routes that the rules derive, or the body of the draw block where
    # the file goes outside them.
    asks("config/routes.rb") do |text|
      rows = RoutePlan.scan(text)
      body = RoutePlan.body(text) unless rows
      if rows then { rows: }
      elsif body then { body: }
      else { unresolved: "unsupported route declaration" }
      end
    end
    # The literal keywords that the controllers and the tests pass to a helper.
    asks("{app/controllers,test}/**/*.rb") { |texts| RouteQueries.call_sites(texts) }

    def self.write(page)
      routes = page.asked.fetch("config/routes.rb") || page.stop("missing routes")
      page.stop(routes.fetch("unresolved")) if routes["unresolved"]
      observation = page.observed
      page.stop(observation.fetch("unresolved")) if observation["unresolved"]
      # The contracts after this one read what the routes gave, also where
      # this one writes nothing.
      page.note(observation:)
      files = page.files
      parameters = page.report[:contracts].fetch(:strong_parameters)
      controllers = parameters.fetch(:controllers)
      page.stop("no verified controller ancestry") unless parameters[:sources]
      helpers = helper_signatures(files, controllers, observation.fetch("paths"))
      page.stop("no inferred helpers") if helpers.empty?
      lock = page.run.lock
      cache = page.run.cache
      models = model_parameter(files, page.report.fetch(:models))
      defaults = default_parameters(files, page.report.fetch(:models), lock, cache)
      rbs = +<<~RBS
        module ::ActionDispatch::Routing
          interface _PathParameter
            def to_param: () -> ::String?
          end
        end
      RBS
      (models + defaults).each do |model|
        rbs << "class ::#{model[:owner]}\n  def to_param: () -> ::String?\nend\n"
      end
      # Rails gives an API controller the routes too (on_load(:action_controller)
      # runs for both bases).
      controller_roots = controllers.select { PortableParameters::BASES.include?(_1[:parent]) }
      untyped = untyped_helpers(observation, helpers) - controller_defs(files, controllers)
      test_case = test_case_routes?(files, lock, cache)
      system_test = system_test_routes?(files, lock, cache)
      owners = controller_roots.map { _1[:owner] } + (test_case ? ["ActionController::TestCase"] : []) +
        (system_test ? ["ActionDispatch::SystemTestCase"] : [])
      view = view_routes?(files, lock, cache)
      if view
        owners << "ActionView::Base"
        rbs << "module ::ActionView\nend\n"
      end
      owners.each do |owner|
        rbs << "class ::#{owner}\n"
        helpers.each do |helper|
          method = helper.fetch("name")
          raise "Unexpected helper name" unless method.match?(/\A[a-z_]\w*_path\z/)
          rbs << "  def #{method}: #{PortableRoutes.overloads(helper).join("\n           | ")}\n"
        end
        rbs << PortableApplication.untyped(untyped, [])
        rbs << "end\n"
      end
      page.add(rbs)
      page.note(roots: controller_roots.map { _1[:owner] }, helpers:, untyped_helpers: untyped, test_case: !!test_case,
        system_test: !!system_test, view: !!view, models:, default_parameters: defaults)
    end

    def self.model_parameter(files, models)
      groups = PortableSchema.model_nodes(files.select { |path, _| path.start_with?("app/models/") }, true)
      models.filter_map do |model|
        entries = groups[model[:owner]]
        next unless entries.one?
        path, klass = entries.first
        methods = (klass.body&.body || []).grep(Prism::DefNode).select { _1.name == :to_param && !_1.receiver }
        next unless methods.one?
        method = methods.first
        next unless !method.parameters && method.body.is_a?(Prism::StatementsNode) && method.body.body.one?
        read = method.body.body.first
        next unless PortableReturns.direct(read)
        field = model[:columns].find { _1[:name] == read.name.to_s && _1[:type] == "::String?" }
        next unless field
        { owner: model[:owner], field: field[:name], path:, line: method.location.start_line }
      end
    end

    def self.controller_defs(files, controllers)
      classes = PortableSchema.model_nodes(files.select { |path, _| path.start_with?("app/controllers/") }, true)
      controllers.flat_map do |row|
        klass = classes.fetch(row[:owner]).first.last
        (klass.body&.body || []).grep(Prism::DefNode).map { _1.name.to_s }
      end
    end

    def self.helper_signatures(files, controllers, paths)
      declared = controller_defs(files, controllers)
      paths.reject { declared.include?(_1.fetch("name")) }
    end

    # Active Record's own to_param: nil without an id, else a String. Rails 8.2
    # stringifies a single key directly; both versions join a composite key.
    DEFAULT_PARAMETER = { "activerecord" => { "lib/active_record/integration.rb" => [
      "def to_param", "return unless id",
      ["Array(id).join(self.class.param_delimiter)", "when Integer then id.to_s"],
      ["Array(id).join(self.class.param_delimiter)", "when String then id.dup"],
      ["Array(id).join(self.class.param_delimiter)", "else Array(id).join(self.class.param_delimiter)"]
    ] } }.freeze

    REPLACES_PARAMETER = [/\bdef\s+(?:self\.)?(?:to_param|id)\b/, /define_method\(?\s*:(?:to_param|id)\b/,
      /^\s*to_param\b/, /alias_attribute\s*\(?\s*:id\b/].freeze

    # Models that keep Active Record's to_param: no file of the app defines
    # to_param or id, so no model or concern of the app replaces either.
    def self.default_parameters(files, models, lock, cache)
      return [] unless cache && PortableParameters.sources(lock, cache, files: DEFAULT_PARAMETER)
      replacing = files.select { |_, text| REPLACES_PARAMETER.any? { _1.match?(text) } }
      owners = replacing.map { |path, text| sole_model(path, text, models) }
      return [] if owners.include?(nil)
      # A model that inherits from one that replaces to_param replaces it too.
      parents = PortableSchema.model_nodes(files.select { |path, _| path.start_with?("app/models/") }, true)
        .transform_values { |entries| entries.map { |_, node| node.superclass&.slice&.delete_prefix("::") } }
      replaced = owners.uniq
      loop do
        more = parents.select { |owner, supers| !replaced.include?(owner) && supers.intersect?(replaced) }.keys
        break if more.empty?
        replaced += more
      end
      models.reject { replaced.include?(_1[:owner]) }.map { { owner: _1[:owner] } }
    end

    # The model a file replaces to_param or id on, when the file is that one
    # model's own: one class under app/models and nothing else. A concern, a
    # module, or a file outside app/models may reach any model, so it leaves
    # no model with Active Record's to_param.
    def self.sole_model(path, text, models)
      return unless path.start_with?("app/models/") && !path.start_with?("app/models/concerns/")
      *loads, klass = PortableSchema.parse(text)
      # A required file is read on its own, as any other file of the app is.
      return unless klass.is_a?(Prism::ClassNode) && loads.all? { RoutePlan.required(_1) }
      owner = klass.constant_path.slice
      owner if models.any? { _1[:owner] == owner }
    end

    # A controller test reaches a named route through the controller it tests:
    # RoutingAssertions#method_missing forwards a name the test's routes define,
    # and rails/test_help sets those routes to the app's own.
    TEST_CASE_ROUTES = {
      "actionpack" => { "lib/action_dispatch/testing/assertions/routing.rb" => [
        "def method_missing(selector, ...)", "if @controller && @routes&.named_routes&.route_defined?(selector)",
        "@controller.public_send(selector, ...)"
      ] },
      "railties" => { "lib/rails/test_help.rb" => [
        "ActiveSupport.on_load(:action_controller_test_case) do", "@routes = Rails.application.routes"
      ] }
    }.freeze

    # A system test answers a named route through its url_helpers, a module
    # holding the routes of ActionDispatch.test_app, which the Action Dispatch
    # railtie sets to the app.
    SYSTEM_TEST_ROUTES = {
      "actionpack" => {
        "lib/action_dispatch/system_test_case.rb" => [
          "include ActionDispatch.test_app.routes.url_helpers", "def method_missing(name, ...)",
          "if url_helpers.respond_to?(name)", "url_helpers.public_send(name, ...)"
        ],
        "lib/action_dispatch/railtie.rb" => ["ActionDispatch.test_app = app"]
      }
    }.freeze

    # A helper runs in a view whose class Rails builds with the routes'
    # url_helpers included.
    VIEW_ROUTES = {
      "actionview" => { "lib/action_view/rendering.rb" => [
        "def build_view_context_class(klass, supports_path, routes, helpers)", "include routes.url_helpers(supports_path)",
        "include helpers"
      ] }
    }.freeze

    def self.view_routes?(files, lock, cache)
      cache && files.any? { |path, _| path.start_with?("app/helpers/") } &&
        PortableParameters.sources(lock, cache, files: VIEW_ROUTES)
    end

    def self.system_test_routes?(files, lock, cache)
      cache && files.any? { |path, text| path.start_with?("test/") && text.match?(/<\s*(?:::)?ActionDispatch::SystemTestCase\b/) } &&
        PortableParameters.sources(lock, cache, files: SYSTEM_TEST_ROUTES)
    end

    def self.test_case_routes?(files, lock, cache)
      helper = files["test/test_helper.rb"]
      cache && helper&.match?(/^require ["']rails\/test_help["']$/) &&
        PortableParameters.sources(lock, cache, files: TEST_CASE_ROUTES)
    end

    # The app's own helpers the contract does not type: each URL form, and the
    # routes the conformance observed and could not type, untyped.
    def self.untyped_helpers(observation, typed)
      names = typed.map { _1.fetch("name") }
      own = observation.fetch("paths").map { _1.fetch("name") } + (observation["unresolved_helpers"] || {}).keys
      own.flat_map { [_1, _1.sub(/_path\z/, "_url")] }.uniq - names
    end

    # Each helper on the first controller root: each URL form that the
    # signatures take, a format where the path has none, a missing path
    # key, and a query value that is no String.
    def self.examples(probe, report)
      probe.inherits report.fetch("roots").first
      report.fetch("helpers").each do |helper|
        method = helper.fetch("name")
        keys = helper.fetch("required")
        positional = Array.new(keys.size, '"marker"')
        keyword = keys.map { |key| "#{key}: \"marker\"" }
        cases = {
          positional: positional, named_format: positional + ["format: :json", 'anchor: "note"'],
          no_format: positional + ["format: nil"], keyword: keyword + ["format: :json"],
          misplaced: helper.fetch("format_segment") ? nil : positional + [":json"],
          suffix: helper.fetch("format_segment") ? positional + [":json"] : nil,
          missing: keys.any? ? ["format: :json"] : nil
        }
        helper.fetch("query_keys").each_with_index do |key, index|
          cases[:"query_#{index}"] = positional + ["#{key}: \"marker\"", "format: :json"]
          cases[:"wrong_query_#{index}"] = positional + ["#{key}: Object.new"]
        end
        cases.each do |kind, arguments|
          next unless arguments
          call = "#{method}(#{arguments.join(', ')})"
          if %i[misplaced missing].include?(kind)
            probe.refuses call, as: "::String", because: "Ruby::UnresolvedOverloading"
          elsif kind.to_s.start_with?("wrong_query_")
            probe.refuses call, as: "::String", because: "Ruby::ArgumentTypeMismatch"
          else
            probe.accepts call, as: "::String"
          end
        end
      end
    end

    PATH_PARAMETER = "::String | ::Integer | ::ActionDispatch::Routing::_PathParameter"
    FORMAT = "(::String | ::Symbol)?"

    # Lean decides that the routes the conformance saw are the ones the
    # model derives from the rows, where the plan read rows, and that each
    # helper written on a controller root has the shapes the model gives
    # that route.
    def self.certify(lean, report, signatures)
      observation = report.fetch("observation")
      # Helpers drawn from the app's own block have no rules to derive them
      # from; only their signatures are checked against the model.
      if observation["rows"]
        source = rules(observation.fetch("rows"))
        observed = observation.fetch("paths").map { helper(_1) }
        # Since Lean 4.36 the elaborator does not reduce the String appends that
        # build helper names from rules; the kernel does, with no new axiom.
        lean.state "sameCases (#{source.join(' ++ ')}) [#{observed.join(', ')}] = true", by: "by decide +kernel",
          about: "The routes the conformance saw are the ones the rules derive."
      end
      report.fetch("roots").each do |root|
        report.fetch("helpers").each do |row|
          declarations = signatures.methods(root, row.fetch("name"), kind: :instance)
          raise "Duplicate route declarations" unless declarations.one?
          query = row.fetch("query_keys")
          actual = declarations.first.overloads.map { shape(_1.method_type, query, row.fetch("required")) }
          lean.decide "sameCases", "(shapes #{helper(row)} #{names(query)})", "[#{actual.join(', ')}]",
            about: "#{row.fetch('name')} on #{root} has the shapes of its route."
        end
      end
    end

    def self.names(values)
      "[" + values.map { quoted(_1) }.join(", ") + "]"
    end

    def self.helper(row)
      "(#{quoted(row.fetch('name'))}, #{names(row.fetch('required'))}, #{row.fetch('format_segment')})"
    end

    def self.quoted(value)
      raise "Invalid route name" unless value.match?(/\A[a-z_]\w*\z/)
      value.dump
    end

    def self.actions(row)
      names(row.fetch("options").fetch("only"))
    end

    def self.rules(rows)
      rows.flat_map do |row|
        case row.fetch("operation")
        when "root" then ['[("root_path", [], false)]']
        when "get" then ["[(#{quoted(row.fetch('name') + '_path')}, [], true)]"]
        when "resources"
          plural = quoted(row.fetch("name"))
          ["plural #{plural} #{actions(row)}", *row.fetch("nested").flat_map do |child|
            case child.fetch("operation")
            when "member"
              child.fetch("nested").map { "[member #{plural} #{quoted(_1.fetch('name'))}]" }
            when "resource" then ["nested #{plural} #{quoted(child.fetch('name'))} #{actions(child)}"]
            else raise "Unsupported nested operation"
            end
          end]
        else raise "Unknown route operation"
        end
      end
    end

    def self.shape(annotation, query_keys, order = [])
      fn = annotation.type
      raise "Changed route return" unless fn.return_type.to_s == "::String"
      raise "Unsupported route parameter shape" if annotation.block || annotation.type_params.any? ||
        fn.forwarding || fn.rest_positionals || fn.rest_keywords || fn.trailing_positionals.any?
      valid = fn.required_positionals.all? { _1.type.to_s == PATH_PARAMETER } &&
        fn.optional_positionals.size <= 1 && fn.optional_positionals.all? { _1.type.to_s == FORMAT } &&
        fn.required_keywords.all? { |key, param| param.type.to_s == (key == :format ? FORMAT : PATH_PARAMETER) } &&
        fn.optional_keywords.all? { |key, param| { anchor: "::String?", format: FORMAT }.fetch(key) { "::String" if query_keys.include?(key.to_s) } == param.type.to_s }
      raise "Changed route parameter types" unless valid
      # A keyword set has no order; list it in the route's key order, which the
      # model keeps, so a nested route compares key for key.
      needed = names(fn.required_keywords.keys.map(&:to_s).sort_by { [order.index(_1) || order.size, _1] })
      keys = fn.optional_keywords.keys.map(&:to_s)
      optional = names((%w[anchor format] & keys) + (keys - %w[anchor format]).sort)
      "(#{fn.required_positionals.length}, #{fn.optional_positionals.any?}, #{needed}, #{optional})"
    end
  end
end
