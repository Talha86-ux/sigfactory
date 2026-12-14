# frozen_string_literal: true

# The contract of Capybara's DSL on integration tests. Capybara is not part
# of Rails: a test class answers visit, page, and the rest only when the
# application's test helper includes Capybara::DSL in
# ActionDispatch::IntegrationTest itself. Returns that the locked methods
# fix are exact. visit stays untyped because it returns the driver's own
# result, and within stays untyped because it returns the block's result.
# Every other public method is declared untyped so the closed classes
# refuse none of them. README.md beside this file says what it stands on.
#
# Boundary: this file reads the test helper, the locked source, and what
# the conformance saw, and writes signatures. It loads no gem;
# capybara_conformance.rb loads Capybara in the target's bundle.
#
# Inside `module Contracts` the constant `Capybara` is this contract, so
# the gem's own constants are written with a leading `::`.

require "prism"
require_relative "../../../contract"
require_relative "../../../../web/portable_application"

module Contracts
  class Capybara < Contract
    about "Capybara's DSL on integration tests: page, the clicks, fill_in, select, check, the matchers, all, and text, where the test helper includes Capybara::DSL."
    # The place before the old stage, after the surface of the models.
    after "model_surface"

    stands_on "capybara",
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

    # It drives rack_test over a page of its own, in the target's bundle:
    # the shop holds no Capybara.
    observed_by "capybara_conformance", on: :target
    assumes "the test helper includes Capybara::DSL in ActionDispatch::IntegrationTest",
      "rack_test returns for the pinned Capybara",
      "visit returns the driver's result and stays untyped",
      "within returns its block and stays untyped"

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
      "::Capybara::Session" => "session", "::Capybara::Node::Element" => "element",
      "::Capybara::Node::Element?" => "optionalElement", "bool" => "bool",
      "::Capybara::Result" => "result", "::String" => "string", "untyped" => "untyped"
    }.freeze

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

    def self.write(page)
      page.stop("the test helper does not include Capybara::DSL") unless included?(page.files["test/test_helper.rb"].to_s)
      seen = page.observed
      returns = seen.fetch("returns")
      raise "Different Capybara returns #{returns}" unless returns.slice(*OBSERVED.keys) == OBSERVED
      raise "Capybara visit was not observed" unless returns["visit"].is_a?(String)
      methods = seen.fetch("methods")
      page.add(extension(methods))
      page.note(methods: methods.transform_values(&:size), visit: returns.fetch("visit"), dsl: methods.fetch("dsl"))
    end

    def self.examples(probe, _report)
      probe.inherits "::ActionDispatch::IntegrationTest"
      element = "::Capybara::Node::Element"
      probe.accepts 'visit("/")', as: "untyped"
      probe.accepts "page", as: "::Capybara::Session"
      probe.accepts 'click_button("Save")', as: element
      probe.accepts 'fill_in("Email", with: "a@b.c")', as: element
      probe.accepts 'click_link("Submit")', as: element
      probe.accepts 'select("Twice a week", from: "Email Frequency")', as: element
      probe.accepts 'check("Skip")', as: "#{element}?"
      probe.accepts 'uncheck("Skip")', as: "#{element}?"
      probe.accepts 'page.has_content?("Added")', as: "bool"
      probe.accepts 'page.all(".types-filter-button")', as: "::Capybara::Result"
      probe.accepts 'click_button("Save").text', as: "::String"
      probe.accepts 'within("form") { "inside" }', as: "untyped"
      probe.refuses 'visitt("/")', as: "untyped", because: "Ruby::NoMethod"
      probe.refuses 'fill_in("Email")', as: element, because: "Ruby::InsufficientKeywordArguments"
      probe.refuses 'visit("/", "/")', as: "untyped", because: "Ruby::UnexpectedPositionalArgument"
      probe.refuses "page", as: "::String"
      probe.refuses 'fill_in("Email", with: "a@b.c")', as: "::Integer"
    end

    def self.certify(lean, report, signatures)
      dsl = report.fetch("dsl")
      # The shape around the returns, which no theorem speaks of: the test
      # class takes the DSL alone, and the conformance listed visit and no
      # misspelling of it.
      raise "Capybara DSL conformance has no visit" unless dsl.include?("visit")
      raise "Capybara DSL conformance has visitt" if dsl.include?("visitt")
      included = signatures.members("ActionDispatch::IntegrationTest").grep(RBS::AST::Members::Include).map { _1.name.to_s }
      raise "IntegrationTest does not include only the DSL" unless included == ["::Capybara::DSL"]
      DSL_EXACT.each_key do |name|
        written = signatures.methods("Capybara::DSL", name.to_sym)
        raise "The written RBS declares Capybara::DSL##{name} #{written.size} times" unless written.one?
        type = written.first.overloads.first.method_type.type.return_type.to_s
        lean.decide "returns", lean.word(name), lean.tag(KINDS.fetch(type)), about: "What Capybara::DSL##{name} gives, as the RBS writes it."
      end
      listed = lean.words(dsl)
      lean.decide "answers", "true", listed, lean.word("visit"), about: "A test class that includes the DSL answers visit."
      lean.state "answers true #{listed} #{lean.word('visitt')} = false", by: "by decide", about: "It does not answer a misspelling."
    end
  end
end
