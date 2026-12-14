# frozen_string_literal: true

# Capybara's DSL is not part of Rails. A test class answers visit, page,
# and the rest only when the application's test helper includes
# Capybara::DSL in ActionDispatch::IntegrationTest itself. Returns that the
# locked methods fix are exact. visit stays untyped because it returns the
# driver's own result, and within stays untyped because it returns the
# block's result. Every other public method is declared untyped so the
# closed classes refuse none of them.

require "digest"
require "json"
require "prism"
require "rbs"
require_relative "../web/portable_application"
require_relative "../web/portable_parameters"

module PortableCapybara
  # The conformance drives rack_test over a page of its own.
  OBSERVED_BY = %w[capybara_conformance].freeze

  MARKERS = {
    "capybara" => {
      "lib/capybara/dsl.rb" => [
        "def using_session(name_or_session, &block)", "def using_wait_time(seconds, &block)",
        "def page", "Capybara.current_session", "Session::DSL_METHODS.each do |method|",
        'page.method("#{method}").call(...)'
      ],
      "lib/capybara.rb" => [
        "def current_session",
        'specified_session || session_pool["#{current_driver}:#{session_name}:#{app.object_id}"]'
      ],
      "lib/capybara/session.rb" => [
        "DSL_METHODS = NODE_METHODS + SESSION_METHODS + MODAL_METHODS",
        "def visit(visit_uri)", "driver.visit(visit_uri.to_s)",
        "def within(*args, **kw_args)", "yield new_scope if block_given?",
        "alias_method :within_element, :within", "NODE_METHODS.each do |method|",
        'current_scope.#{method}(...)', "def using_wait_time(seconds, &block)"
      ],
      "lib/capybara/node/actions.rb" => [
        "def click_link_or_button(locator = nil, **options)", "alias_method :click_on, :click_link_or_button",
        "find(:link_or_button, locator, **options).click",
        "def click_link(locator = nil, **options)", "find(:link, locator, **options).click",
        "def click_button(locator = nil, **options)", "find(:button, locator, **options).click",
        "def fill_in(locator = nil, with:, currently_with: nil, fill_options: {}, **find_options)",
        "find(:fillable_field, locator, **find_options).set(with, **fill_options)",
        "def select(value = nil, from: nil, **options)", "el.find(:option, value, **options).select_option",
        "def check(locator = nil, **options)", "_check_with_label(:checkbox, true, locator, **options)",
        "def uncheck(locator = nil, **options)", "_check_with_label(:checkbox, false, locator, **options)",
        "unless el.checked? == checked"
      ],
      "lib/capybara/node/element.rb" => [
        "def text(type = nil, normalize_ws: false)",
        "def set(value, **options)", "synchronize { base.set(value, **options) }",
        "def click(*keys, **options)", "def perform_click_action(keys, wait: nil, **options)"
      ],
      "lib/capybara/node/document.rb" => [
        "def text(type = nil, normalize_ws: false)", "find(:xpath, '/html').text(type, normalize_ws: normalize_ws)"
      ],
      "lib/capybara/node/finders.rb" => [
        "def all(*args, allow_reload: false, **options, &optional_filter_block)",
        "alias_method :find_all, :all", "Result.new([], nil)"
      ],
      "lib/capybara/node/matchers.rb" => [
        "def has_text?(*args, **options)", "make_predicate(options) { assert_text(*args, **options) }",
        "alias_method :has_content?, :has_text?", "rescue Capybara::ExpectationNotMet",
        "def has_select?(locator = nil, **options, &optional_filter_block)",
        "has_selector?(:select, locator, **options, &optional_filter_block)",
        "def _verify_text(type = nil, expected_text, **query_options) # rubocop:disable Style/OptionalArguments",
        "def _verify_selector_result(query_args, optional_filter_block, query_type = Capybara::Queries::SelectorQuery)"
      ]
    }
  }.freeze

  # Returns the locked bodies agree on. A forwarding method on the session
  # has the same return as the node method it calls.
  SESSION_EXACT = {
    "visit" => "(untyped) -> untyped",
    "click_button" => "(*untyped, **untyped) -> ::Capybara::Node::Element",
    "click_link" => "(*untyped, **untyped) -> ::Capybara::Node::Element",
    "click_on" => "(*untyped, **untyped) -> ::Capybara::Node::Element",
    "click_link_or_button" => "(*untyped, **untyped) -> ::Capybara::Node::Element",
    "fill_in" => "(*untyped, with: untyped, **untyped) -> ::Capybara::Node::Element",
    "select" => "(*untyped, **untyped) -> ::Capybara::Node::Element",
    "check" => "(*untyped, **untyped) -> ::Capybara::Node::Element?",
    "uncheck" => "(*untyped, **untyped) -> ::Capybara::Node::Element?",
    "has_content?" => "(*untyped, **untyped) -> bool",
    "has_text?" => "(*untyped, **untyped) -> bool",
    "has_select?" => "(*untyped, **untyped) -> bool",
    "all" => "(*untyped, **untyped) ?{ (untyped) -> untyped } -> ::Capybara::Result",
    "find_all" => "(*untyped, **untyped) ?{ (untyped) -> untyped } -> ::Capybara::Result",
    "within" => "(*untyped, **untyped) ?{ (untyped) -> untyped } -> untyped",
    "within_element" => "(*untyped, **untyped) ?{ (untyped) -> untyped } -> untyped",
    "text" => "(?untyped, ?normalize_ws: bool) -> ::String",
    "using_wait_time" => "(untyped) { (*untyped) -> untyped } -> untyped"
  }.freeze
  DSL_EXACT = SESSION_EXACT.merge(
    "page" => "() -> ::Capybara::Session",
    "using_session" => "(*untyped) { (*untyped) -> untyped } -> untyped"
  ).freeze
  ELEMENT_EXACT = { "text" => SESSION_EXACT.fetch("text") }.freeze
  # What one rack_test run returns. visit is recorded and not pinned: another
  # driver returns a different object from the same method.
  OBSERVED = {
    "page" => "Capybara::Session",
    "has_content?" => "TrueClass", "has_content_missing" => "FalseClass",
    "has_select?" => "TrueClass", "has_select_missing" => "FalseClass",
    "all" => "Capybara::Result", "text" => "String", "session_text" => "String",
    "within" => "String", "fill_in" => "Capybara::Node::Element", "select" => "Capybara::Node::Element",
    "check" => "Capybara::Node::Element", "uncheck" => "Capybara::Node::Element",
    "click_link" => "Capybara::Node::Element", "click_on" => "Capybara::Node::Element",
    "click_button" => "Capybara::Node::Element",
    "fill_in_without_with" => "ArgumentError", "visitt" => "NoMethodError"
  }.freeze
  KINDS = {
    "::Capybara::Session" => ".session", "::Capybara::Node::Element" => ".element",
    "::Capybara::Node::Element?" => ".optionalElement", "bool" => ".bool",
    "::Capybara::Result" => ".result", "::String" => ".string", "untyped" => ".untyped"
  }.freeze

  def self.plan(lock, cache)
    sources = PortableParameters.sources(lock, cache, files: MARKERS)
    return { unresolved: "missing matching Capybara sources" } unless sources
    version = lock[/^    capybara \(([^)-]+)/, 1]
    return { unresolved: "no locked Capybara" } unless version
    { lock: Digest::SHA256.hexdigest(lock), version:, sources: }
  end

  # True only for an include written in the class body, not inside a method
  # or a condition. A conditional include is not something the file alone settles.
  def self.included?(source)
    parsed = Prism.parse(source)
    return false unless parsed.success?
    scan(parsed.value.statements, [])
  end

  def self.scan(statements, nesting)
    return false unless statements.is_a?(Prism::StatementsNode)
    statements.body.any? do |node|
      case node
      when Prism::ModuleNode
        scan(node.body, nesting + [node.constant_path.slice])
      when Prism::ClassNode
        name = node.constant_path.slice.sub(/\A::/, "")
        full = (nesting + [name]).join("::").sub(/\A::/, "")
        (full == "ActionDispatch::IntegrationTest" && direct_include?(node.body)) || scan(node.body, nesting + [name])
      else
        false
      end
    end
  end

  def self.direct_include?(statements)
    return false unless statements.is_a?(Prism::StatementsNode)
    statements.body.any? do |node|
      node.is_a?(Prism::CallNode) && node.name == :include && node.receiver.nil? &&
        node.arguments&.arguments&.one? && node.arguments.arguments.first.slice.sub(/\A::/, "") == "Capybara::DSL"
    end
  end

  def self.members(names, exact)
    missing = exact.keys - names
    raise "Capybara conformance is missing #{missing}" unless missing.empty?
    declared = exact.keys
    index = names.include?("[]") ? "  def []: (*untyped) -> untyped\n" : ""
    declared += ["[]"] if names.include?("[]")
    exact.map { |name, type| "  def #{name}: #{type}\n" }.join + index + PortableApplication.untyped(names, declared)
  end

  def self.extension(methods)
    <<~RBS
      module ::Capybara
      end
      class ::Capybara::Session
      #{members(methods.fetch("session"), SESSION_EXACT)}end
      module ::Capybara::Node
      end
      class ::Capybara::Node::Element
      #{members(methods.fetch("element"), ELEMENT_EXACT)}end
      class ::Capybara::Result
      #{members(methods.fetch("result"), {})}end
      module ::Capybara::DSL
      #{members(methods.fetch("dsl"), DSL_EXACT)}end
      class ::ActionDispatch::IntegrationTest
        include ::Capybara::DSL
      end
    RBS
  end

  def self.certificate(extension, dsl_methods)
    raise "Capybara DSL conformance has no visit" unless dsl_methods.include?("visit")
    raise "Capybara DSL conformance has visitt" if dsl_methods.include?("visitt")
    decls = RBS::Parser.parse_signature(extension).last
    test = decls.find { _1.is_a?(RBS::AST::Declarations::Class) && _1.name.to_s == "::ActionDispatch::IntegrationTest" }
    included = test.members.grep(RBS::AST::Members::Include).map { _1.name.to_s }
    raise "IntegrationTest does not include only the DSL" unless included == ["::Capybara::DSL"]
    dsl = decls.find { _1.is_a?(RBS::AST::Declarations::Module) && _1.name.to_s == "::Capybara::DSL" }
    defined = dsl.members.grep(RBS::AST::Members::MethodDefinition).to_h { [_1.name.to_s, _1] }
    lines = ["import Capybara", "open Sigfactory.Capybara"]
    DSL_EXACT.each_key do |name|
      type = defined.fetch(name).overloads.first.method_type.type.return_type.to_s
      lines << "theorem emitted_#{name.tr('?!', 'qb')} : result \"#{name}\" = #{KINDS.fetch(type)} := by decide"
    end
    list = dsl_methods.map { "\"#{_1}\"" }.join(", ")
    lines << "example : answers true [#{list}] \"visit\" = true := by decide"
    lines << "example : answers false [#{list}] \"visit\" = false := by decide"
    lines << "example : answers true [#{list}] \"visitt\" = false := by decide"
    lines.join("\n") + "\n"
  end

  def self.render(signature, files, output, lock, cache)
    return [signature, { unresolved: "test helper does not include Capybara::DSL" }] unless included?(files["test/test_helper.rb"].to_s)
    path = File.join(output, "capybara_observations.json")
    return [signature, { unresolved: "no Capybara conformance" }] unless File.file?(path)
    observation = JSON.parse(File.read(path))
    return [signature, { unresolved: observation["unresolved"] }] if observation["unresolved"]
    expected = JSON.parse(JSON.generate(plan(lock, cache)))
    return [signature, { unresolved: expected["unresolved"] }] if expected["unresolved"]
    unless observation.slice("lock", "version", "sources") == expected.slice("lock", "version", "sources")
      raise "Different Capybara sources"
    end
    returns = observation.fetch("returns")
    raise "Different Capybara returns #{returns}" unless returns.slice(*OBSERVED.keys) == OBSERVED
    raise "Capybara visit was not observed" unless returns["visit"].is_a?(String)
    methods = observation.fetch("methods")
    extension = extension(methods)
    [signature + extension, { version: expected.fetch("version"), sources: expected.fetch("sources"),
      methods: methods.transform_values(&:size), visit: returns.fetch("visit"),
      assumptions: ["the test helper includes Capybara::DSL in ActionDispatch::IntegrationTest",
        "rack_test returns for the pinned Capybara",
        "visit returns the driver's result and stays untyped",
        "within returns its block and stays untyped"],
      certificate: certificate(extension, methods.fetch("dsl")) }]
  end

  def self.probe(signature, report)
    return { accepted: 0, rejected: 0 } unless report[:sources]
    require_relative "../application/portable"
    ruby = <<~RUBY
      class CapybaraDslProbe < ActionDispatch::IntegrationTest
        def opened = visit("/")
        def shown = page
        def pressed = click_button("Save")
        def filled = fill_in("Email", with: "a@b.c")
        def linked = click_link("Submit")
        def chosen = select("Twice a week", from: "Email Frequency")
        def toggled = check("Skip")
        def cleared = uncheck("Skip")
        def seen = page.has_content?("Added")
        def listed = page.all(".types-filter-button")
        def word = click_button("Save").text
        def scoped = within("form") { "inside" }
        def missing = visitt("/")
        def bare = fill_in("Email")
        def extra = visit("/", "/")
        def wrong_page = page
        def wrong_fill = fill_in("Email", with: "a@b.c")
      end
    RUBY
    rbs = <<~RBS
      class CapybaraDslProbe < ::ActionDispatch::IntegrationTest
        def opened: () -> untyped
        def shown: () -> ::Capybara::Session
        def pressed: () -> ::Capybara::Node::Element
        def filled: () -> ::Capybara::Node::Element
        def linked: () -> ::Capybara::Node::Element
        def chosen: () -> ::Capybara::Node::Element
        def toggled: () -> ::Capybara::Node::Element?
        def cleared: () -> ::Capybara::Node::Element?
        def seen: () -> bool
        def listed: () -> ::Capybara::Result
        def word: () -> ::String
        def scoped: () -> untyped
        def missing: () -> untyped
        def bare: () -> ::Capybara::Node::Element
        def extra: () -> untyped
        def wrong_page: () -> ::String
        def wrong_fill: () -> ::Integer
      end
    RBS
    diagnostics = Portable.measure({ "test/capybara_probe.rb" => ruby }, signature + rbs).fetch(:diagnostics)
    expected = [[14, "Ruby::NoMethod"], [15, "Ruby::InsufficientKeywordArguments"], [16, "Ruby::UnexpectedPositionalArgument"],
      [17, "Ruby::MethodBodyTypeMismatch"], [18, "Ruby::MethodBodyTypeMismatch"]]
    raise "Unexpected Capybara probe diagnostics #{diagnostics.map { _1.values_at(:line, :id) }}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: 12, rejected: expected.size }
  end
end
