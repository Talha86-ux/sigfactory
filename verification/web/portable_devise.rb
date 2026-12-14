# frozen_string_literal: true

# Devise's mapping helpers and the test helpers that sign a record in.
# `current_user` and `user_signed_in?` exist on a controller only after
# `devise_for` defines them, and `sign_in` / `login_as` exist on a test
# only when that test includes the helper module. A namespaced or
# conditional `devise_for` is left untyped: the file does not settle the
# model. The conformance sees `current_user` return that class or nil. The
# signature leaves it untyped: `::User?` refuses `present?`, `try`, and
# every call that sits behind `authenticate_user!`, and that filter is
# not a type. `authenticate_user!` stays untyped because failure throws.

require "digest"
require "json"
require "prism"
require "rbs"
require_relative "portable_parameters"

module PortableDevise
  # devise_conformance runs the helpers and the test sign-in; the route
  # conformance boots the app, whose devise_for adds the mapping.
  OBSERVED_BY = %w[devise_conformance route_plan_conformance].freeze

  MARKERS = {
    "devise" => {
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
        'def #{mapping}_session'
      ],
      "lib/devise/test/controller_helpers.rb" => [
        "def sign_in(resource, scope: nil)",
        "scope ||= Devise::Mapping.find_scope!(resource)",
        "def sign_out(resource_or_scope)"
      ]
    },
    "warden" => {
      "lib/warden/test/helpers.rb" => [
        "def login_as(user, opts = {})",
        "proxy.set_user(user, opts)",
        "def logout(*scopes)"
      ],
      "lib/warden/proxy.rb" => [
        "def authenticate(*args)",
        "user, _opts = _perform_authentication(*args)",
        "user"
      ]
    }
  }.freeze
  CONTROLLER_HELPERS = "Devise::Test::ControllerHelpers"
  WARDEN_HELPERS = "Warden::Test::Helpers"

  def self.plan(lock, cache)
    devise = lock[/^    devise \(([^)-]+)/, 1]
    warden = lock[/^    warden \(([^)-]+)/, 1]
    return { unresolved: "no locked Devise" } unless devise
    return { unresolved: "no locked Warden" } unless warden
    sources = PortableParameters.sources(lock, cache, files: MARKERS)
    return { unresolved: "missing matching Devise sources" } unless sources
    { lock: Digest::SHA256.hexdigest(lock), devise:, warden:, sources: }
  end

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
        def current_#{name}: () -> untyped
        def #{name}_signed_in?: () -> bool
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

  def self.kind(type, method)
    return ".bool" if type == "bool" && method.end_with?("_signed_in?")
    return ".untyped" if type == "untyped"
    raise "Devise return #{type} for #{method} is not the locked kind"
  end

  def self.certificate(extension, mapping_names)
    decls = RBS::Parser.parse_signature(extension).last
    base = decls.find { _1.is_a?(RBS::AST::Declarations::Class) && _1.name.to_s == "::ActionController::Base" }
    defined = base.members.grep(RBS::AST::Members::MethodDefinition).to_h { [_1.name.to_s, _1] }
    lines = ["import Devise", "open Sigfactory.Devise"]
    mapping_names.each do |name|
      %W[current_#{name} #{name}_signed_in? authenticate_#{name}! #{name}_session].each do |method|
        type = defined.fetch(method).overloads.first.method_type.type.return_type.to_s
        lines << "theorem emitted_#{method.tr("?!", "qb")} : emitted \"#{method}\" = #{kind(type, method)} := by native_decide"
      end
    end
    lines << "theorem emitted_sign_in : emitted \"sign_in\" = .untyped := by native_decide"
    lines << "theorem emitted_login_as : emitted \"login_as\" = .untyped := by native_decide"
    lines.join("\n") + "\n"
  end

  def self.render(signature, files, root, output, lock, cache)
    planned = plan(lock, cache)
    return [signature, { unresolved: planned[:unresolved] }] if planned[:unresolved]
    path = File.join(output, "devise_observations.json")
    return [signature, { unresolved: "no Devise conformance" }] unless File.file?(path)
    observation = JSON.parse(File.read(path))
    return [signature, { unresolved: observation["unresolved"] }] if observation["unresolved"]
    expected = JSON.parse(JSON.generate(planned))
    unless observation.slice("lock", "devise", "warden", "sources") == expected.slice("lock", "devise", "warden", "sources")
      raise "Different Devise sources"
    end
    routes = File.binread(File.join(root, "config/routes.rb"))
    requests = mappings(routes)
    raise "Different Devise routes #{observation["requests"]}" unless observation["requests"] == requests
    observed = observation.fetch("mappings")
    raise "Devise conformance mappings differ" unless observed.map { _1.slice("resource", "class_name", "singular") } == requests
    observed.each do |row|
      raise "Devise current_#{row["name"]} was not #{row["model"]}" unless row["current"] == row["model"] && row["missing"] == "NilClass"
      raise "Devise #{row["name"]}_signed_in? was not bool" unless row["signed_in"] == "TrueClass" && row["signed_out"] == "FalseClass"
      raise "Bad Devise scope #{row["name"]}" unless row["name"].match?(/\A[a-z_]\w*\z/)
    end
    raise "sign_in accepted no resource" unless observation["sign_in_without_resource"] == "ArgumentError"
    raise "login_as accepted no user" unless observation["login_as_without_user"] == "ArgumentError"
    warden_classes = known(signature, files.select { |name, _| name.start_with?("test/") }.flat_map { classes_including(_2, WARDEN_HELPERS) }.uniq)
    controller_classes = known(signature, files.select { |name, _| name.start_with?("test/") }.flat_map { classes_including(_2, CONTROLLER_HELPERS) }.uniq)
    return [signature, { unresolved: "no Devise mapping or test helper" }] if observed.empty? && warden_classes.empty? && controller_classes.empty?
    text = extension(observed, warden_classes, controller_classes)
    [signature + text, {
      sources: expected.fetch("sources"), devise: expected.fetch("devise"), warden: expected.fetch("warden"),
      mappings: observed, warden_classes:, controller_classes:,
      assumptions: [
        "devise_for is a literal symbol at the top of the draw block",
        "current_<scope> returns the mapping class or nil",
        "a test helper include is written in the class body"
      ],
      certificate: certificate(text, observed.map { _1.fetch("name") })
    }]
  end

  def self.probe(signature, report)
    return { accepted: 0, rejected: 0 } unless report[:sources]
    lines = []
    rbs = []
    expected = []
    accepted = 0
    add = lambda do |code|
      lines << code
      lines.size
    end
    mappings = report[:mappings] || []
    if (row = mappings.first)
      name = row.fetch("name")
      add.call("class DeviseCurrentProbe < ActionController::Base")
      add.call("  def who = current_#{name}")
      add.call("  def asking = #{name}_signed_in?")
      add.call("  def gate = authenticate_#{name}!")
      accepted += 3
      expected << [add.call("  def extra = current_#{name}(1)"), "Ruby::UnexpectedPositionalArgument"]
      add.call("end")
      rbs << <<~RBS
        class DeviseCurrentProbe < ::ActionController::Base
          def who: () -> untyped
          def asking: () -> bool
          def gate: () -> untyped
          def extra: () -> untyped
        end
      RBS
    end
    if report[:controller_classes]&.any?
      add.call("class DeviseSignProbe")
      add.call("  def entered = sign_in(Object.new)")
      add.call("  def scoped = sign_in(Object.new, scope: :user)")
      accepted += 2
      expected << [add.call("  def bare = sign_in"), "Ruby::InsufficientPositionalArguments"]
      expected << [add.call("  def doubled = sign_in(Object.new, Object.new)"), "Ruby::UnexpectedPositionalArgument"]
      add.call("end")
      rbs << <<~RBS
        class DeviseSignProbe
          include ::#{CONTROLLER_HELPERS}
          def entered: () -> untyped
          def scoped: () -> untyped
          def bare: () -> untyped
          def doubled: () -> untyped
        end
      RBS
    end
    if report[:warden_classes]&.any?
      add.call("class DeviseLoginProbe < ActionDispatch::IntegrationTest")
      add.call("  def entered = login_as(Object.new)")
      add.call("  def scoped = login_as(Object.new, scope: :user)")
      accepted += 2
      expected << [add.call("  def bare = login_as"), "Ruby::InsufficientPositionalArguments"]
      add.call("end")
      rbs << <<~RBS
        class DeviseLoginProbe < ::ActionDispatch::IntegrationTest
          def entered: () -> untyped
          def scoped: () -> untyped
          def bare: () -> untyped
        end
      RBS
    end
    return { accepted: 0, rejected: 0 } if lines.empty?
    require_relative "../application/portable"
    ruby = { "test/devise_probe.rb" => lines.join("\n") + "\n" }
    diagnostics = Portable.measure(ruby, signature + rbs.join).fetch(:diagnostics)
    found = diagnostics.map { _1.values_at(:line, :id) }.sort
    raise "Unexpected Devise probe diagnostics #{found}" unless found == expected.sort
    { accepted:, rejected: expected.size }
  end
end
