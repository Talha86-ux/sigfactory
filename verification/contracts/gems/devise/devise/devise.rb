# frozen_string_literal: true

# The contract of Devise's mapping helpers and the test helpers that sign
# a record in. `current_user` and `user_signed_in?` exist on a controller
# only after `devise_for` defines them, and `sign_in` / `login_as` exist
# on a test only when that test includes the helper module. A namespaced
# or conditional `devise_for` is left untyped: the file does not settle
# the model. The conformance sees `current_user` return that class or
# nil, and the signature says so: `::User?`, the mapping's class or nil,
# also behind `authenticate_user!`, since that filter is not a type.
# `authenticate_user!` stays untyped because failure throws. The gem
# ships the types of `current_<scope>` and `<scope>_signed_in?` for each
# mapping the booted app holds, made by the reviewed `define_helpers`.
# README.md beside this file says what it stands on.
#
# Boundary: this file reads the routes file, the test files, and what the
# conformance saw, and writes signatures. It loads no gem;
# devise_conformance.rb loads Devise and Warden in the target's bundle.
#
# Inside `module Contracts` the constant `Devise` is this contract, so the
# gem's own constants are written with a leading `::`.

require "prism"
require_relative "../../../contract"

module Contracts
  class Devise < Contract
    about "Devise's helpers for each literal devise_for in the routes, and the test helpers sign_in and login_as where a test class includes their module."
    after "capybara"

    at_run_time "Devise @@mappings and @@default_scope", assumed: "The mappings made from devise_for keep their scope names and classes. The first scope supplies the default unless one was already set."
    at_run_time "Devise @@helpers and ActiveSupport.on_load", assumed: "The registered helpers define each mapping and the controller and view hooks include them at boot."
    at_run_time "I18n.locale and devise_controller?", free: "Locale and the controller can change the authentication path. The contract does not promise that authentication succeeds."
    at_run_time "Warden @users, session_serializer and the cached current user", assumed: "The user for a scope belongs to its mapped class or is absent. The test helpers clear that scope before replacing the session."
    at_run_time "Warden.on_next_request", assumed: "The test proxy applies the queued login or logout to the next request."

    stands_on "devise",
      "lib/devise.rb" => [
        "def self.add_mapping(resource, options)",
        "@@helpers.each { |h| h.define_helpers(mapping) }",
        "def self.include_helpers(scope)",
        "include scope::Helpers if defined?(scope::Helpers)"
      ],
      "lib/devise/rails.rb" => [
        'initializer "devise.url_helpers" do',
        "Devise.include_helpers(Devise::Controllers)"
      ],
      "lib/devise/controllers/helpers.rb" => [
        "def self.define_helpers(mapping) #:nodoc:",
        'def authenticate_#{mapping}!(opts = {})',
        'def #{mapping}_signed_in?',
        '!!current_#{mapping}',
        'def current_#{mapping}',
        '@current_#{mapping} ||= warden.authenticate(scope: :#{mapping})',
        'def #{mapping}_session',
        "def devise_controller?",
        "is_a?(::DeviseController)",
        "def warden",
        "request.env['warden'] or raise MissingWarden"
      ],
      "lib/devise/test/controller_helpers.rb" => [
        "def sign_in(resource, scope: nil)",
        "scope ||= Devise::Mapping.find_scope!(resource)",
        "def sign_out(resource_or_scope)"
      ]
    stands_on "warden",
      "lib/warden/test/helpers.rb" => [
        "def login_as(user, opts = {})",
        "proxy.set_user(user, opts)",
        "def logout(*scopes)"
      ],
      "lib/warden/proxy.rb" => [
        "def authenticate(*args)",
        "user, _opts = _perform_authentication(*args)",
        "user",
        "def authenticate!(*args)",
        "throw(:warden, opts) unless user",
        "def _perform_authentication(*args)",
        "return user, opts if user = user(opts.merge(:scope => scope))",
        "[@users[scope], opts]",
        "def user(argument = {})",
        "if @users.has_key?(scope)"
      ]
    # What stops a controller's before callbacks: performed?, and the
    # three calls that make it true, which an app's own authenticate may
    # end in. The terminator that reads performed? is a value no def
    # holds, so the guard names it in values: and the builder reads its
    # line (shipped.rb).
    stands_on "actionpack",
      "lib/abstract_controller/base.rb" => ["def performed?"],
      "lib/action_controller/metal.rb" => ["response_body || response.committed?", "def response_body=(body)", "body = [body] if body.is_a?(String)"],
      "lib/abstract_controller/rendering.rb" => ["def render(*args, &block)", "self.response_body = rendered_body"],
      "lib/action_controller/metal/rendering.rb" => ['super || _render_in_priorities(options) || " "'],
      "lib/action_controller/metal/redirecting.rb" => ["def redirect_to(options = {}, response_options = {})"],
      "lib/action_controller/metal/head.rb" => ["def head(status, options = nil)"]

    # It builds each mapping and calls the helpers, in the target's
    # bundle: the shop holds no Devise.
    observed_by "devise_conformance", on: :target
    asks("config/routes.rb") { |text| mappings(text) }
    assumes "devise_for is a literal symbol at the top of the draw block",
      "current_<scope> returns the mapping class or nil",
      "a test helper include is written in the class body"

    # The types of the two helpers that hold a value, for any mapping:
    # `%{model}` is the mapping's class. The pipeline writes these
    # constants, and the gem ships them.
    CURRENT = "() -> ::%{model}?"
    SIGNED_IN = "() -> bool"
    GENERATOR = "Devise::Controllers::Helpers.define_helpers"

    # The helpers are defined on Devise's module by one def for every
    # mapping, so the gem types the methods that def made in the app, for
    # the mappings the booted app holds. The gem does not ship
    # current_<scope> yet. Its type is right, but the checker does not
    # narrow it after `if current_user` or `user_signed_in?`, and does not
    # know that `authenticate_user!` stops an action first, so most calls
    # on it would be refused although they never see nil.
    gives "Devise::Controllers::Helpers#%{scope}_signed_in?", SIGNED_IN,
      by: [GENERATOR], generator: GENERATOR, expands: "devise_mappings", defined_by: 'def #{mapping}_signed_in?', shape: "()"

    # Behind authenticate_<scope>! current_<scope> holds the record: the
    # callback throws unless warden.authenticate! finds a user for the
    # scope, and warden then keeps that user, which current_<scope> reads.
    # The gem reads current_<scope> as the mapping's class with no nil in
    # each def that every way in reaches only after the callback, where
    # nothing of the app answers devise_controller? or warden, and no def
    # signs out before it. An app's own authenticate_<scope>! guards only
    # as one statement that redirects, heads, renders, or raises unless
    # <scope>_signed_in?, which the terminator of Rails' callbacks stops
    # the request on.
    guards "Devise::Controllers::Helpers#authenticate_%{scope}!", reader: "current_%{scope}", test: "%{scope}_signed_in?",
      type: "() -> ::%{model}", shape: "(?untyped opts)", keeps: "@current_%{scope}",
      clears: %w[sign_in sign_out sign_out_all_scopes bypass_sign_in sign_in_and_redirect warden],
      calls: %w[devise_controller? warden],
      by: [GENERATOR, "Devise::Controllers::Helpers#devise_controller?", "Devise::Controllers::Helpers#warden",
           "Warden::Proxy#authenticate!", "Warden::Proxy#authenticate", "Warden::Proxy#_perform_authentication", "Warden::Proxy#user",
           "AbstractController::Base#performed?", "ActionController::Metal#performed?", "ActionController::Metal#response_body=",
           "AbstractController::Rendering#render", "ActionController::Rendering#render_to_body",
           "ActionController::Redirecting#redirect_to", "ActionController::Head#head"],
      values: ["ActionController process_action terminator"],
      generator: GENERATOR, expands: "devise_mappings",
      defined_by: { callback: 'def authenticate_#{mapping}!(opts = {})', reader: 'def current_#{mapping}', test: 'def #{mapping}_signed_in?' }

    CONTROLLER_HELPERS = "Devise::Test::ControllerHelpers"
    WARDEN_HELPERS = "Warden::Test::Helpers"
    # The kind of each written return that the model names.
    KINDS = { "bool" => "bool", "untyped" => "untyped" }.freeze
    # A model's name as the mapping gives it.
    MODEL = /\A[A-Z]\w*(?:::[A-Z]\w*)*\z/

    # Literal `devise_for :users` at the top of a draw block. A namespace
    # changes the model, and a condition chooses one, so neither is read.
    def self.mappings(source)
      parsed = Prism.parse(source)
      return [] unless parsed.success?
      walk(parsed.value.statements.body, false).compact
    end

    def self.walk(nodes, namespace)
      nodes.flat_map { |node| visit(node, namespace) }
    end

    def self.visit(node, namespace)
      case node
      when Prism::ClassNode, Prism::ModuleNode
        walk(body_nodes(node.body), namespace)
      when Prism::CallNode
        found = []
        found.concat(read_call(node)) if node.name == :devise_for && node.receiver.nil? && !namespace
        if node.block
          found.concat(walk(body_nodes(node.block.body), namespace || node.name == :namespace))
        end
        found
      else
        []
      end
    end

    def self.body_nodes(body)
      case body
      when Prism::StatementsNode then body.body
      when nil then []
      else [body]
      end
    end

    def self.read_call(node)
      args = node.arguments
      return [] unless args
      resources = []
      class_name = nil
      singular = nil
      args.arguments.each do |arg|
        case arg
        when Prism::SymbolNode
          resources << arg.value.to_s
        when Prism::KeywordHashNode
          arg.elements.each do |element|
            return [] unless element.is_a?(Prism::AssocNode)
            key = keyword_name(element.key)
            return [] unless key
            case key
            when "class_name"
              return [] unless element.value.is_a?(Prism::StringNode)
              class_name = element.value.unescaped
            when "singular"
              return [] unless element.value.is_a?(Prism::SymbolNode)
              singular = element.value.value.to_s
            end
          end
        else
          return []
        end
      end
      return [] if resources.empty? || (resources.size > 1 && (class_name || singular))
      return [] unless class_name.nil? || class_name.match?(/\A[A-Z]\w*(?:::[A-Z]\w*)*\z/)
      resources.map { { "resource" => _1, "class_name" => class_name, "singular" => singular } }
    end

    def self.keyword_name(key)
      case key
      when Prism::SymbolNode then key.value.to_s
      when Prism::StringNode then key.unescaped
      else key.respond_to?(:slice) ? key.slice.delete_suffix(":").delete_suffix(":") : nil
      end
    end

    def self.classes_including(source, module_name)
      parsed = Prism.parse(source.to_s)
      return [] unless parsed.success?
      scan_includes(parsed.value.statements, [], module_name)
    end

    def self.scan_includes(statements, nesting, module_name)
      return [] unless statements.is_a?(Prism::StatementsNode)
      statements.body.flat_map do |node|
        case node
        when Prism::ModuleNode
          scan_includes(node.body, nesting + [node.constant_path.slice], module_name)
        when Prism::ClassNode
          name = node.constant_path.slice.sub(/\A::/, "")
          full = (nesting + [name]).join("::").sub(/\A::/, "")
          # A new class with no superclass is a closed empty class, so the
          # include keeps the parent the test wrote.
          parent = node.superclass&.slice&.sub(/\A::/, "")
          hits = direct_include?(node.body, module_name) ? [{ "name" => full, "superclass" => parent }] : []
          hits + scan_includes(node.body, nesting + [name], module_name)
        else
          []
        end
      end
    end

    def self.direct_include?(statements, module_name)
      return false unless statements.is_a?(Prism::StatementsNode)
      statements.body.any? do |node|
        node.is_a?(Prism::CallNode) && node.name == :include && node.receiver.nil? &&
          node.arguments&.arguments&.one? &&
          node.arguments.arguments.first.slice.sub(/\A::/, "") == module_name
      end
    end

    # A class the signature does not already declare would be closed by this
    # include and lose the methods its own file defines.
    def self.known(signature, rows)
      rows.select { |row| signature.match?(/class ::#{Regexp.escape(row.fetch("name"))}(?:\s|\n|<)/) }
    end

    def self.extension(mappings, warden_classes, controller_classes)
      helpers = mappings.map { |row|
        name = row.fetch("name")
        <<~RBS
          def current_#{name}: #{format(CURRENT, model: row.fetch("model"))}
          def #{name}_signed_in?: #{SIGNED_IN}
          def authenticate_#{name}!: (?untyped) -> untyped
          def #{name}_session: () -> untyped
        RBS
      }.join
      controller_includes = controller_classes.map { |row|
        reopen(row.fetch("name"), row["superclass"], "  include ::#{CONTROLLER_HELPERS}\n")
      }.join
      warden_includes = warden_classes.map { |row|
        reopen(row.fetch("name"), row["superclass"], "  include ::#{WARDEN_HELPERS}\n")
      }.join
      <<~RBS
        module ::Devise
        end
        module ::Devise::Test
        end
        module ::#{CONTROLLER_HELPERS}
          def sign_in: (untyped, ?scope: untyped) -> untyped
          def sign_out: (untyped) -> untyped
        end
        module ::Warden
        end
        module ::Warden::Test
        end
        module ::#{WARDEN_HELPERS}
          def login_as: (untyped, ?scope: untyped) -> untyped
          def logout: (*untyped) -> untyped
        end
        module ::ActionController
        end
        module ::ActionDispatch
        end
        class ::ActionController::Base
        #{helpers}end
        #{warden_includes}#{controller_includes}
      RBS
    end

    # A class written as `Users::ExampleTest` needs `Users` to be a module.
    # Reopening an empty module is the same module the controller file declares.
    def self.reopen(name, superclass, body)
      parts = name.split("::")
      modules = parts[0..-2].each_index.map { |index|
        "module ::#{parts[0..index].join("::")}\nend\n"
      }.join
      parent = superclass ? " < ::#{superclass}" : ""
      modules + "class ::#{name}#{parent}\n#{body}end\n"
    end

    def self.write(page)
      observed = page.observed.fetch("mappings")
      requests = page.asked.fetch("config/routes.rb") || []
      raise "Devise conformance mappings differ" unless observed.map { _1.slice("resource", "class_name", "singular") } == requests
      observed.each do |row|
        raise "Devise current_#{row["name"]} was not #{row["model"]}" unless row["current"] == row["model"] && row["missing"] == "NilClass"
        raise "Devise #{row["name"]}_signed_in? was not bool" unless row["signed_in"] == "TrueClass" && row["signed_out"] == "FalseClass"
        raise "Bad Devise scope #{row["name"]}" unless row["name"].match?(/\A[a-z_]\w*\z/)
        raise "Bad Devise model #{row["model"]}" unless row["model"].to_s.match?(MODEL)
      end
      raise "sign_in accepted no resource" unless page.observed["sign_in_without_resource"] == "ArgumentError"
      raise "login_as accepted no user" unless page.observed["login_as_without_user"] == "ArgumentError"
      tests = page.files.select { |name, _| name.start_with?("test/") }
      warden_classes = known(page.text, tests.flat_map { classes_including(_2, WARDEN_HELPERS) }.uniq)
      controller_classes = known(page.text, tests.flat_map { classes_including(_2, CONTROLLER_HELPERS) }.uniq)
      page.stop("no Devise mapping or test helper") if observed.empty? && warden_classes.empty? && controller_classes.empty?
      page.add(extension(observed, warden_classes, controller_classes))
      page.note(mappings: observed, warden_classes:, controller_classes:)
    end

    # The helpers are called on a controller, and the two test helpers on
    # a class of the probe's own that includes their module: one probe
    # class cannot be a controller and a test at once.
    def self.examples(probe, report)
      if (row = report.fetch("mappings").first)
        name = row.fetch("name")
        probe.inherits "::ActionController::Base"
        probe.accepts "current_#{name}", as: "::#{row.fetch("model")}?"
        probe.accepts "#{name}_signed_in?", as: "bool"
        probe.accepts "authenticate_#{name}!", as: "untyped"
        probe.refuses "current_#{name}(1)", as: "untyped", because: "Ruby::UnexpectedPositionalArgument"
      end
      if report.fetch("controller_classes").any?
        probe.with ruby: "class DeviseSignHost\nend\n", rbs: "class DeviseSignHost\n  include ::#{CONTROLLER_HELPERS}\nend\n"
        probe.accepts "DeviseSignHost.new.sign_in(Object.new)", as: "untyped"
        probe.accepts "DeviseSignHost.new.sign_in(Object.new, scope: :user)", as: "untyped"
        probe.refuses "DeviseSignHost.new.sign_in", as: "untyped", because: "Ruby::InsufficientPositionalArguments"
        probe.refuses "DeviseSignHost.new.sign_in(Object.new, Object.new)", as: "untyped", because: "Ruby::UnexpectedPositionalArgument"
      end
      if report.fetch("warden_classes").any?
        probe.with ruby: "class DeviseLoginHost\nend\n", rbs: "class DeviseLoginHost\n  include ::#{WARDEN_HELPERS}\nend\n"
        probe.accepts "DeviseLoginHost.new.login_as(Object.new)", as: "untyped"
        probe.accepts "DeviseLoginHost.new.login_as(Object.new, scope: :user)", as: "untyped"
        probe.refuses "DeviseLoginHost.new.login_as", as: "untyped", because: "Ruby::InsufficientPositionalArguments"
      end
    end

    # Each return the written RBS gives a helper of this run's mappings and
    # each test helper, decoded to the model's kind and decided by Lean.
    # Ruby builds each name from its helper, as `name` in the model does.
    def self.certify(lean, report, signatures)
      methods = report.fetch("mappings").flat_map do |row|
        name = row.fetch("name")
        [["current_#{name}", "current"], ["#{name}_signed_in?", "signedIn"], ["authenticate_#{name}!", "authenticate"], ["#{name}_session", "session"]]
          .map { ["ActionController::Base", *_1, row.fetch("model")] }
      end
      methods += [[CONTROLLER_HELPERS, "sign_in", "signIn", nil], [WARDEN_HELPERS, "login_as", "loginAs", nil]]
      methods.each do |owner, method, helper, model|
        written = signatures.methods(owner, method.to_sym)
        raise "The written RBS declares #{owner}##{method} #{written.size} times" unless written.one?
        type = written.first.overloads.first.method_type.type.return_type.to_s
        # The mapping's own class or nil is the one model kind; another
        # class or nil is no kind, so it is refused here.
        kind = model && type == "::#{model}?" ? "optionalModel" : KINDS.fetch(type) { raise "Devise return #{type} for #{method} is no kind of the model" }
        lean.decide "writes", lean.tag(helper), lean.tag(kind), about: "What #{owner}##{method} gives, as the RBS writes it."
      end
    end
  end
end
