# frozen_string_literal: true

# Counts, for the parameters of an app's own methods, how sure "every call
# is seen" is, and how many of the seen calls pass a typed value. A type
# for a parameter is a claim about every caller, so this says which
# methods could get one from their callers, and what a type there would
# unlock. It writes no type.
#
#   ruby verification/metrics/parameter_callers.rb <app> <output folder> \
#     [--renamable <renamable output>] [--top 10] [--examples 5]
#
# The app is a folder where `sigfactory init` and `sigfactory rbs` ran:
# its .sigfactory/facts.json names the methods, their visibility and
# parameters, the controllers, and the mailers. The script runs
# `scarp check --format=json --calls` there once and keeps the calls in the
# output folder, which a second run reads. scarp must be on PATH, with
# SCARP_RBS_DIR set. --renamable names the output of renamable.rb on the
# same app, for the refused renames that a parameter's type would unlock.
#
# Each method with a parameter goes in the first group that fits:
#   3 called by Rails with values the app passes elsewhere (a job's
#     perform, a mailer action, initialize from `new`, a helper only a
#     template calls), one row per kind;
#   4 called by Rails or a gem with values the app does not pass (an
#     action, a callback, a method that overrides a library's);
#   5 never called by name anywhere;
#   1 private, 2 public or protected; each split into "every call seen"
#     and "a caller may be unseen", with each cause.
# Groups 3 and 4 come first because a private callback is a callback.
# Scope lambdas are not defs; they get a row of their own.
#
# Boundary: this file reads the checker's calls, the facts, the RBS the
# checker read, and the app's text. It types nothing and changes no file.
require "fileutils"
require "json"
require "open3"
require "optparse"
require "prism"
require "rbs"
require "set"
require "tmpdir"
require_relative "untyped_roots"
require_relative "../targets/renamable"

module ParameterCallers
  UNTYPED = "untyped"
  SEND_FAMILY = %w[send public_send __send__ method public_method instance_method public_instance_method try try! respond_to?].freeze
  FORWARDS = %w[delegate alias_method define_method instance_variable_get].freeze
  # A name handed to one of these is a method a library calls back.
  CALLBACK = /\A((prepend_|append_|skip_)?(before|after|around)_\w+|validate|set_callback|rescue_from|after_commit|helper_method_missing)\z/
  # A call option whose value names a method that a library calls.
  CALLBACK_OPTIONS = %w[if unless with on_error].freeze
  # A symbol handed to one of these is a key of a hash, not a name that
  # something calls; a string is a name only when a send or a forward
  # takes it.
  STUBS = %w[stubs expects stub receive allow expect any_instance mock].freeze
  KEY_READS =%w[[] []= fetch dig key? delete slice except permit require].freeze
  RUBY_FILES = %w[app lib config test spec db].freeze
  # Files outside the checked folders that can still call the app: a rake
  # task, a schedule, an initializer, a script.
  UNCHECKED = %w[lib/tasks/**/*.rake Rakefile config/initializers/**/*.rb config/*schedule*.yml config/recurring.yml config/sidekiq*.yml
                 db/seeds.rb db/seeds/**/*.rb bin/* script/**/* Procfile*].freeze
  POSITIONAL = %w[req opt rest].freeze
  # A cause that is not about the method: a call that could reach any
  # method, or any job, because its receiver is untyped.
  BROAD = /\A(a non-literal \S+ on an untyped receiver|perform_later or perform_now on an untyped receiver|perform_later or perform_now on a ConfiguredJob)\z/
  KEYWORDS = %w[keyreq key keyrest].freeze

  # One method of the app that takes a parameter.
  Method = Data.define(:owner, :name, :singleton, :visibility, :parameters) do
    def target = "::#{owner}#{singleton ? "." : "#"}#{name}"
  end

  # The place a name stands as a literal, and the call it is handed to.
  Literal = Data.define(:path, :line, :call)

  # Every Ruby text of the app the counts read, each parsed once.
  class Texts
    attr_reader :root

    def initialize(root)
      @root = root
      @sources = {}
    end

    def paths = @paths ||= RUBY_FILES.flat_map { Dir.glob("#{_1}/**/*.rb", base: root) }.sort

    def source(path) = @sources[path] ||= UntypedRoots::Source.new(File.read(File.join(root, path), encoding: "UTF-8"))

    # The text of each template, read as words only: a template is not
    # Ruby, and a name in one is a call the checker does not see.
    def templates = @templates ||= Dir.glob("app/views/**/*", base: root).select { File.file?(File.join(root, _1)) }
                                      .to_h { [_1, File.read(File.join(root, _1), encoding: "UTF-8").scrub] }

    # The class a line of a file is in, as the text nests it.
    def class_at(path, line)
      @classes ||= {}
      ranges = @classes[path] ||= begin
        found = []
        walk = lambda do |node, nesting|
          if node.is_a?(Prism::ClassNode) || node.is_a?(Prism::ModuleNode)
            name = node.constant_path.slice
            inner = name.start_with?("::") ? [name.delete_prefix("::")] : nesting + [name]
            found << [node.location.start_line, node.location.end_line, inner.join("::")]
            node.compact_child_nodes.each { walk.(_1, inner) }
          else
            node.compact_child_nodes.each { walk.(_1, nesting) }
          end
        end
        walk.(source(path).root, [])
        found
      end
      ranges.select { |from, to, _| from <= line && line <= to }.min_by { |from, to, _| to - from }&.last
    end
  end

  def self.calls_of(app, output)
    FileUtils.mkdir_p(output)
    saved = File.join(output, "calls.json")
    unless File.exist?(saved)
      # The scarp gem knows its binary and the rbs it was built with; without
      # it, scarp must be on PATH with SCARP_RBS_DIR set.
      command = begin
        require "scarp"
        [Scarp.command_env, Scarp.executable]
      rescue LoadError
        [{}, "scarp"]
      end
      out, = Open3.capture2e(*command, "check", "--format=json", "--calls", "--output=#{saved}", chdir: app)
      abort "scarp check failed in #{app}:\n#{out.lines.last(10).join}" unless File.exist?(saved)
    end
    JSON.parse(File.read(saved, encoding: "UTF-8"))
  end

  # Each name handed to a call as a literal symbol or string, as the
  # value of a callback option, or as `&:name`; and the names `alias`
  # forwards to. A hash key is not a name a library calls.
  def self.literals(texts)
    found = Hash.new { |h, k| h[k] = [] }
    texts.paths.each do |path|
      visit = lambda do |node|
        case node
        when Prism::CallNode
          (node.arguments&.arguments || []).each do |argument|
            case argument
            when Prism::SymbolNode
              found[argument.unescaped] << Literal.new(path, argument.location.start_line, node.name.to_s) unless KEY_READS.include?(node.name.to_s)
            when Prism::StringNode
              found[argument.unescaped] << Literal.new(path, argument.location.start_line, node.name.to_s) if (SEND_FAMILY + FORWARDS).include?(node.name.to_s)
            when Prism::KeywordHashNode
              argument.elements.each do |pair|
                next unless pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode) && CALLBACK_OPTIONS.include?(pair.key.unescaped)

                values = pair.value.is_a?(Prism::ArrayNode) ? pair.value.elements : [pair.value]
                values.grep(Prism::SymbolNode).each { found[_1.unescaped] << Literal.new(path, _1.location.start_line, "#{node.name}(#{pair.key.unescaped}:)") }
              end
            end
          end
          if node.block.is_a?(Prism::BlockArgumentNode) && node.block.expression.is_a?(Prism::SymbolNode)
            found[node.block.expression.unescaped] << Literal.new(path, node.location.start_line, "&:")
          end
        when Prism::AliasMethodNode
          old = node.old_name
          found[old.unescaped] << Literal.new(path, node.location.start_line, "alias") if old.respond_to?(:unescaped)
        end
        node.compact_child_nodes.each { visit.(_1) }
      end
      visit.(texts.source(path).root)
    end
    found
  end

  # What kind of place a literal name is: a callback, a send, a forward,
  # helper_method (a view calls it), or another call that may look the
  # name up.
  def self.literal_kind(literal)
    call = literal.call
    return "callback" if CALLBACK.match?(call.sub(/\(.*\z/, "")) || call.end_with?(":)")
    return "send with a literal name" if SEND_FAMILY.include?(call)
    return "helper_method" if call == "helper_method"
    return "forwarded (#{call})" if FORWARDS.include?(call) || call == "alias"
    return "&:name" if call == "&:"
    return "stubbed in a test" if STUBS.include?(call)

    # Mostly an association, a column, or an option that only shares the
    # name; it is counted, since a library may still look the name up.
    "handed to another call"
  end

  # The app's classes and modules by name, and for each its app
  # ancestors (superclasses and mixins the app defines), its descendants,
  # and the library class its superclass chain ends at.
  class Hierarchy
    attr_reader :namespaces

    def initialize(namespaces)
      @namespaces = namespaces.to_h { [_1["name"], _1] }
    end

    def app?(name) = @namespaces.key?(name.to_s.delete_prefix("::"))

    def superclasses(name)
      chain = []
      seen = Set.new
      while (namespace = @namespaces[name]) && (parent = namespace["superclass"]) && seen.add?(parent)
        chain << parent
        name = parent
      end
      chain
    end

    # A module that extends itself (`extend self`) names itself, so the
    # walk keeps the names it has seen.
    def ancestors(name, seen = Set[name])
      namespace = @namespaces[name] or return []
      mixins = (namespace["includes"] + namespace["prepends"] + namespace["extends"]).select { app?(_1) }
      parents = [namespace["superclass"]].compact.select { app?(_1) }
      (mixins + parents).reject { seen.include?(_1) }.uniq.flat_map do |parent|
        seen << parent
        [parent] + ancestors(parent, seen)
      end.uniq
    end

    def descendants(name)
      @descendants ||= @namespaces.keys.each_with_object(Hash.new { |h, k| h[k] = [] }) do |child, found|
        ancestors(child).each { found[_1] << child }
      end
      @descendants[name]
    end

    def family(name) = ([name] + ancestors(name) + descendants(name)).uniq

    def descends?(name, library) = superclasses(name).include?(library)
  end

  # Whether a library's signature declares a method of the same name on an
  # ancestor of the app's class: then the app's method overrides it and
  # keeps the library's parameter types.
  class Libraries
    def initialize(calls, root, hierarchy)
      @hierarchy = hierarchy
      loader = RBS::EnvironmentLoader.new(core_root: nil)
      (calls["targets"] || []).each do |target|
        (target["libraries"] || []).each { |library| loader.add(path: Pathname(library["path"])) if library["path"] && File.exist?(library["path"]) }
        (target["signature_files"] || []).each { |file| loader.add(path: Pathname(File.expand_path(file, root))) }
      end
      @env = RBS::Environment.from_loader(loader).resolve_type_names
      @builder = RBS::DefinitionBuilder.new(env: @env)
      @cache = {}
    rescue StandardError => error
      @failed = error.message
    end

    attr_reader :failed

    # The library declaration a method overrides, or nil.
    def overrides(method)
      return nil if @failed

      ancestors = (@cache[[method.owner, method.singleton]] ||= library_ancestors(method.owner, method.singleton))
      ancestors.find { declares?(_1, method.name, method.singleton) }&.then { "#{_1}#{method.singleton ? "." : "#"}#{method.name}" }
    end

    private

    def library_ancestors(owner, singleton)
      name = RBS::TypeName.parse("::#{owner}")
      builder = @builder.ancestor_builder
      list = singleton ? builder.singleton_ancestors(name) : builder.instance_ancestors(name)
      list.ancestors.filter_map do |ancestor|
        next unless ancestor.is_a?(RBS::Definition::Ancestor::Instance) || ancestor.is_a?(RBS::Definition::Ancestor::Singleton)
        next if @hierarchy.app?(ancestor.name.to_s)

        ancestor.name
      end.uniq
    rescue StandardError
      []
    end

    def declares?(name, method, singleton)
      entry = @env.class_decls[name] or return false
      entry.each_decl.any? do |decl|
        decl.members.any? do |member|
          case member
          when RBS::AST::Members::MethodDefinition then member.name.to_s == method && (singleton ? member.singleton? : member.instance?)
          when RBS::AST::Members::Alias then member.new_name.to_s == method && member.kind == (singleton ? :singleton : :instance)
          when RBS::AST::Members::AttrReader, RBS::AST::Members::AttrAccessor, RBS::AST::Members::AttrWriter
            !singleton && [member.name.to_s, "#{member.name}="].include?(method)
          else false
          end
        end
      end
    end
  end

  # A type as the checker prints it, split into its members with a literal
  # widened to its class, as the result rule widens one.
  def self.members(type)
    return [UNTYPED] if type.nil? || type == UNTYPED

    text = type.strip
    text = text[1..-2].strip while text.start_with?("(") && text.end_with?(")") && balanced?(text[1..-2])
    nilable = text.end_with?("?") && balanced?(text.delete_suffix("?"))
    text = text.delete_suffix("?").strip if nilable
    parts = split_union(text).map { widen(_1) }
    (parts + (nilable ? ["nil"] : [])).uniq
  end

  def self.balanced?(text)
    depth = 0
    text.each_char do |char|
      depth += 1 if "([{".include?(char)
      depth -= 1 if ")]}".include?(char)
      return false if depth.negative?
    end
    depth.zero?
  end

  def self.split_union(text)
    parts = []
    depth = 0
    current = +""
    text.each_char do |char|
      depth += 1 if "([{".include?(char)
      depth -= 1 if ")]}".include?(char)
      if char == "|" && depth.zero?
        parts << current.strip
        current = +""
      else
        current << char
      end
    end
    parts << current.strip
    parts.reject(&:empty?)
  end

  def self.widen(member)
    case member
    when /\A-?\d+\z/ then "::Integer"
    when /\A-?\d+\.\d+\z/ then "::Float"
    when /\A".*"\z/m, /\A'.*'\z/m then "::String"
    when /\A:(?!:)/ then "::Symbol"
    when "true", "false" then "bool"
    else member
    end
  end

  # Which parameter each argument of one call fills, by Ruby's rule:
  # required ones before and after the optional ones first, then the
  # optional ones in order, then the rest. A splat, `...`, or a keyword
  # splat leaves the parameters it may fill without a known value.
  def self.fill(parameters, call)
    filled = Hash.new { |h, k| h[k] = [] }
    positional = call.fetch("arguments", [])
    names = parameters.map { _1[1] || "(#{_1[0]})" }
    kinds = parameters.map(&:first)
    if positional.any? { %w[splat forwarded_arguments forwarded_args].include?(_1["node"]) }
      kinds.each_with_index { |kind, index| filled[names[index]] << [:splat, nil] if POSITIONAL.include?(kind) }
    else
      indexes = kinds.each_index.select { POSITIONAL.include?(kinds[_1]) }
      first_optional = indexes.find { kinds[_1] != "req" }
      pre = first_optional ? indexes.take_while { _1 < first_optional } : indexes
      post = first_optional ? indexes.select { _1 > first_optional && kinds[_1] == "req" } : []
      optional = indexes.select { kinds[_1] == "opt" }
      rest = indexes.find { kinds[_1] == "rest" }
      values = positional.dup
      pre.each { |index| (value = values.shift) and filled[names[index]] << [:value, value] }
      post.reverse_each { |index| (value = values.pop) and filled[names[index]] << [:value, value] }
      optional.each { |index| (value = values.shift) and filled[names[index]] << [:value, value] }
      values.each { filled[names[rest]] << [:value, _1] } if rest
    end
    keywords = call.fetch("keywords", {})
    splats = call.fetch("keyword_splats", [])
    kinds.each_with_index do |kind, index|
      next unless KEYWORDS.include?(kind)

      if splats.any? then filled[names[index]] << [:splat, nil]
      elsif kind == "keyrest" then keywords.each { |key, type| filled[names[index]] << [:value, { "node" => "keyword", "type" => type, "key" => key }] unless names.include?(key) }
      elsif keywords.key?(names[index]) then filled[names[index]] << [:value, { "node" => "keyword", "type" => keywords[names[index]], "key" => names[index] }]
      end
    end
    filled
  end

  # The argument node of a call, found in the text by the call's range, so
  # an untyped value can be followed to where it lost its type.
  def self.argument_node(source, call, value)
    at = UntypedRoots.range(call)
    node = (source.instance_variable_get(:@nodes) || []).find { _1.is_a?(Prism::CallNode) && UntypedRoots.send_range(_1) == at }
    return nil unless node&.arguments

    arguments = node.arguments.arguments
    if value["node"] == "keyword"
      hash = arguments.grep(Prism::KeywordHashNode).first
      pair = hash&.elements&.find { _1.is_a?(Prism::AssocNode) && _1.key.is_a?(Prism::SymbolNode) && _1.key.unescaped == value["key"] }
      return pair&.value
    end
    positional = arguments.reject { _1.is_a?(Prism::KeywordHashNode) || _1.is_a?(Prism::BlockArgumentNode) }
    positional[value["index"]]
  end

  # Where an untyped value passed as an argument lost its type.
  def self.root_of(source, entries, node)
    case node
    when nil then "(argument not found)"
    when Prism::LocalVariableReadNode, Prism::ItLocalVariableReadNode
      kind, detail = UntypedRoots.local_origin(source, node)
      case kind
      when :parameter then "parameter #{node.name} of #{UntypedRoots.owner(source, node)}##{detail}"
      when :call then (entry = entries[detail]) ? UntypedRoots.returned(entry, entries).sub(/\Auntyped from /, "") : "(call not found)"
      when :block then "block parameter of #{(entry = entries[detail]) ? UntypedRoots.call_name(entry) : "?"}"
      else "local variable (#{kind})"
      end
    when Prism::CallNode
      entry = entries[UntypedRoots.send_range(node)]
      entry ? UntypedRoots.returned(entry, entries).sub(/\Auntyped from /, "") : "(call not found)"
    when Prism::InstanceVariableReadNode then "instance variable #{node.name} of #{UntypedRoots.owner(source, node)}"
    else node.class.name.split("::").last.delete_suffix("Node")
    end
  end

  # The facts' methods with a parameter, the app's scopes with a lambda
  # that takes one, and the calls that can reach each.
  class Count
    attr_reader :rows, :scopes

    def initialize(app, calls, facts, renamable: nil)
      @app = app
      @calls = calls
      @facts = facts
      @texts = Texts.new(app)
      @hierarchy = Hierarchy.new(facts.fetch("namespaces"))
      @libraries = Libraries.new(calls, app, @hierarchy)
      @literals = ParameterCallers.literals(@texts)
      @renamable = renamable
      index_calls
      @rows = methods.map { classify(_1) }
      @scopes = scope_lambdas
    end

    def libraries_failed = @libraries.failed

    def facts_method_names = @facts.fetch("namespaces").flat_map { |namespace| namespace.fetch("defined_methods").map { _1["name"] } }.to_set

    def methods
      @facts.fetch("namespaces").flat_map do |namespace|
        namespace.fetch("defined_methods").filter_map do |method|
          parameters = method.fetch("parameters").reject { _1[0] == "nokey" }
          next if parameters.empty?

          Method.new(owner: namespace["name"], name: method["name"], singleton: method["singleton"], visibility: method["visibility"], parameters:)
        end
      end
    end

    def place_of(method) = places[method.target]

    def places = @places ||= Renamable.defs(@app).to_h { [_1.target, "#{_1.path}:#{_1.line}"] }

    private

    def index_calls
      @by_decl = Hash.new { |h, k| h[k] = [] }
      @by_name = Hash.new { |h, k| h[k] = [] }
      @dynamic = []
      @unread = []
      @entries = {}
      @calls.fetch("files").each do |file|
        path = file.fetch("path")
        if file["kind"] == "ruby" && file["status"] != "typed"
          @unread << path
          next
        end
        entries = (file["calls"] || []).to_h { [UntypedRoots.range(_1), _1] }
        @entries[path] = entries
        (file["calls"] || []).each do |call|
          row = { path:, call: }
          (call["method_decls"] || []).each { @by_decl[_1] << row }
          @by_name[call["method_name"].to_s] << row
          next unless SEND_FAMILY.include?(call["method_name"])

          first = call.fetch("arguments", []).first
          @dynamic << row if first && !%w[sym str dsym].include?(first["node"])
        end
      end
      checked = @calls.fetch("files").map { _1.fetch("path") }.to_set
      # Files the checker never lists can still call a method: a rake task,
      # a schedule, a script.
      outside = UNCHECKED.flat_map { Dir.glob(_1, base: @app) }.reject { checked.include?(_1) || _1.start_with?("vendor/", "tmp/", "node_modules/") }
      @unread_texts = (@unread + outside).uniq.to_h { [_1, File.file?(File.join(@app, _1)) ? File.read(File.join(@app, _1), encoding: "UTF-8").scrub : ""] }
    end

    def family_targets(method)
      @hierarchy.family(method.owner).map { "::#{_1}#{method.singleton ? "." : "#"}#{method.name}" }
    end

    # The calls the checker says reach the method or a method of its
    # family, with the decl each reached.
    def calls_of(method)
      targets = family_targets(method)
      targets.flat_map { @by_decl[_1] }.uniq { [_1[:path], UntypedRoots.range(_1[:call]), _1[:call]["method_name"]] }
    end

    def named_in_templates?(name)
      @template_names ||= Hash.new do |h, key|
        pattern = /(?<![\w@$:])#{Regexp.escape(key)}(?![\w?!=])/
        h[key] = @texts.templates.count { |_, text| text.match?(pattern) }
      end
      @template_names[name].positive?
    end

    # A method's name counts where it stands as a call (after a dot or
    # before an argument list); a class's name counts as a word.
    def named_in_unread?(name)
      escaped = Regexp.escape(name)
      pattern = name.match?(/\A[A-Z]/) ? /(?<![\w@$])#{escaped}(?![\w?!=])/ : /(?:\.#{escaped}(?![\w?!=])|(?<![\w@$.:])#{escaped}\()/
      @unread_texts.any? { |_, text| text.match?(pattern) }
    end

    def job?(owner) = @hierarchy.descends?(owner, "ActiveJob::Base") || @hierarchy.descends?(owner, "ApplicationJob") && !@hierarchy.app?("ApplicationJob")

    def mailer?(owner) = @hierarchy.descends?(owner, "ActionMailer::Base")

    def controller?(owner) = (@facts["controllers"] || []).any? { _1["name"] == owner } && !mailer?(owner)

    def mailer_action?(method)
      return false if method.singleton || method.visibility != "public"

      namespace = @hierarchy.namespaces[method.owner]
      (namespace["mailer_actions"] || []).any? { _1["name"] == method.name } ||
        mailer?(method.owner) && (@facts["controllers"] || []).any? { _1["name"] == method.owner && _1["actions"].include?(method.name) }
    end

    def action?(method)
      return false if method.singleton || !controller?(method.owner)

      (@facts["controllers"] || []).any? { _1["name"] == method.owner && _1["actions"].include?(method.name) }
    end

    def helper_module?(method)
      namespace = @hierarchy.namespaces[method.owner]
      namespace["kind"] == "module" && method.owner.end_with?("Helper")
    end

    # The calls of `new` on the class or a class that inherits its
    # initialize, and the `super` calls of a subclass's initialize.
    def builders(method)
      owners = ([method.owner] + @hierarchy.descendants(method.owner)).to_set
      @by_name["new"].select { |row| owners.include?(row[:call]["receiver_type"].to_s[/\Asingleton\(::(.+)\)\z/, 1]) }
    end

    def senders(method)
      owners = ([method.owner] + @hierarchy.descendants(method.owner)).to_set
      %w[perform_later perform_now].flat_map { @by_name[_1] }
                                   .select { |row| owners.include?(row[:call]["receiver_type"].to_s[/\Asingleton\(::(.+)\)\z/, 1]) }
    end

    def mailer_calls(method)
      owners = ([method.owner] + @hierarchy.descendants(method.owner)).to_set
      @by_name[method.name].select { |row| owners.include?(row[:call]["receiver_type"].to_s[/\Asingleton\(::(.+)\)\z/, 1]) }
    end

    # The group and the kind of one method, and the calls that give its
    # parameters their values, or why a caller may be unseen.
    def classify(method)
      literals = @literals[method.name].map { ParameterCallers.literal_kind(_1) }
      in_template = method.name != "initialize" && named_in_templates?(method.name)
      base = { method:, place: place_of(method), in_template: }
      return base.merge(group: 4, kind: "action") if action?(method)
      return base.merge(group: 4, kind: "callback (#{literals.find { _1 == "callback" }})") if literals.include?("callback") && method.name != "initialize"
      if method.name == "perform" && !method.singleton && job?(method.owner)
        unseen = entry_unseen(%w[perform_later perform_now], "ConfiguredJob")
        unseen["a file the checker does not read names the job"] = 1 if named_in_unread?(method.owner.split("::").last)
        return base.merge(group: 3, kind: "job perform", calls: (senders(method) + calls_of(method)).uniq, unseen:)
      end
      if mailer_action?(method)
        unseen = entry_unseen([method.name], "Parameterized")
        unseen["a file the checker does not read names it"] = 1 if named_in_unread?(method.name)
        return base.merge(group: 3, kind: "mailer action", calls: (mailer_calls(method) + calls_of(method)).uniq, unseen:)
      end

      if method.name == "initialize" && !method.singleton
        built = builders(method)
        return base.merge(group: 3, kind: "initialize from new", calls: built) unless built.empty?

        library = @hierarchy.superclasses(method.owner).reject { @hierarchy.app?(_1) }.first
        return base.merge(group: 4, kind: "initialize of a class a library builds (#{library})") if library && !%w[Object BasicObject].include?(library)

        unseen = initialize_unseen(method)
        return base.merge(group: 3, kind: "initialize from new", calls: [], unseen:) unless unseen.empty?

        return base.merge(group: 5, kind: "initialize, never built by name")
      end

      overridden = @libraries.overrides(method)
      return base.merge(group: 4, kind: "overrides a library method", detail: overridden) if overridden

      seen = calls_of(method)
      unseen = unseen_causes(method, literals, in_template)
      if seen.empty? && unseen.keys.all? { BROAD.match?(_1) }
        return base.merge(group: 3, kind: "helper called from a template only", calls: []) if helper_module?(method) && in_template

        return base.merge(group: 5, kind: "never called by name")
      end
      if helper_module?(method) && seen.empty? && unseen.keys == ["a template names it"]
        return base.merge(group: 3, kind: "helper called from a template only", calls: [])
      end

      group = method.visibility == "private" ? 1 : 2
      base.merge(group:, kind: method.visibility, calls: seen, unseen:)
    end

    # A call that may hand an entry point its values where the checker
    # cannot say which class it reached: on an untyped receiver, or through
    # a wrapper such as a job that `set` configured or a mailer `with` made.
    def entry_unseen(names, wrapper)
      causes = {}
      untyped = names.sum { |name| @by_name[name].count { _1[:call]["receiver_type"] == UNTYPED || _1[:call]["kind"] != "typed" } }
      wrapped = names.sum { |name| @by_name[name].count { _1[:call]["receiver_type"].to_s.include?(wrapper) } }
      causes["#{names.join(" or ")} on an untyped receiver"] = untyped if untyped.positive?
      causes["#{names.join(" or ")} on a #{wrapper}"] = wrapped if wrapped.positive?
      causes
    end

    def initialize_unseen(method)
      causes = {}
      causes["`new` on an untyped receiver"] = 1 if @by_name["new"].any? { _1[:call]["kind"] != "typed" }
      causes
    end

    # Why a caller of the method may be one the checker does not show.
    def unseen_causes(method, literals, in_template)
      causes = Hash.new(0)
      @by_name[method.name].each do |row|
        call = row[:call]
        if call["kind"] == UNTYPED && call["receiver_type"] == UNTYPED then causes["a call of the name on an untyped receiver"] += 1
        elsif call["kind"] != "typed" then causes["a call of the name the checker did not resolve (#{call["kind"]})"] += 1
        end
      end
      literals.each { causes["the name as a literal: #{_1}"] += 1 }
      causes["a template names it"] += 1 if in_template && method.visibility != "private"
      causes["a file the checker did not read names it"] += 1 if named_in_unread?(method.name)
      family = @hierarchy.family(method.owner).to_set
      @dynamic.each do |row|
        call = row[:call]
        receiver = call["receiver_type"].to_s
        mine = receiver.empty? || receiver == "self" ? family.include?(@texts.class_at(row[:path], call.dig("start", "line")).to_s) : family.include?(receiver.delete_prefix("::").delete_suffix("?"))
        if mine then causes["a non-literal #{call["method_name"]} in the class or its family"] += 1
        elsif receiver == UNTYPED && method.visibility != "private" then causes["a non-literal #{call["method_name"]} on an untyped receiver"] += 1
        end
      end
      causes
    end

    # Each `scope :name, ->(...) {}` with a parameter, and the calls of
    # the name the checker reached on the model's class or relation.
    def scope_lambdas
      found = []
      @texts.paths.select { _1.start_with?("app/models/") }.each do |path|
        visit = lambda do |node|
          if node.is_a?(Prism::CallNode) && node.name == :scope && node.receiver.nil?
            name, body = node.arguments&.arguments
            if name.is_a?(Prism::SymbolNode) && body.is_a?(Prism::LambdaNode) && body.parameters&.parameters
              owner = @texts.class_at(path, node.location.start_line)
              list = body.parameters.parameters
              count = [list.requireds, list.optionals, [list.rest].compact, list.keywords].sum(&:size)
              calls = @by_name[name.unescaped]
              typed = calls.select { |row| (row[:call]["method_decls"] || []).any? { _1.include?(owner.to_s) } }
              found << { owner:, name: name.unescaped, place: "#{path}:#{node.location.start_line}", parameters: count,
                         calls: typed.size, untyped_calls: calls.count { _1[:call]["kind"] != "typed" } }
            end
          end
          node.compact_child_nodes.each { visit.(_1) }
        end
        visit.(@texts.source(path).root)
      end
      found
    end
  end

  # One parameter's verdict over the calls that reach its method: every
  # value typed (with the union), some value untyped (with the roots), or
  # no call.
  def self.parameter_verdicts(row, texts)
    method = row[:method]
    by_parameter = Hash.new { |h, k| h[k] = [] }
    row[:calls].each do |entry|
      call = entry[:call]
      indexed = call.fetch("arguments", []).each_with_index.map { |value, index| value.merge("index" => index) }
      fill(method.parameters, call.merge("arguments" => indexed)).each { |name, values| values.each { |pair| by_parameter[name] << [entry, pair] } }
    end
    method.parameters.map do |kind, name|
      label = name || "(#{kind})"
      next { name: label, kind:, verdict: :block } if kind == "block"

      values = by_parameter[label]
      next { name: label, kind:, verdict: :no_call } if values.empty?

      untyped = values.select { |_, (how, value)| how == :splat || value.nil? || members(value["type"]).include?(UNTYPED) }
      if untyped.empty?
        union = values.flat_map { |_, (_, value)| members(value["type"]) }.uniq
        { name: label, kind:, verdict: :typed, union:, inner_untyped: values.any? { |_, (_, value)| value["type"].to_s.include?(UNTYPED) } }
      else
        roots = untyped.map do |entry, (how, value)|
          next "a splat, `...`, or a keyword splat" if how == :splat

          source = texts.source(entry[:path])
          node = argument_node(source, entry[:call], value)
          root_of(source, texts_entries(texts, entry[:path]), node)
        end
        { name: label, kind:, verdict: :untyped, roots: }
      end
    end
  end

  def self.texts_entries(texts, path) = (@entries ||= {})[path] ||= (@document_files[path]&.fetch("calls", nil) || []).to_h { [UntypedRoots.range(_1), _1] }

  # How many untyped calls of the app start at each parameter: the root
  # of the receiver chain is a local whose value is the parameter.
  def self.rooted_at_parameters(calls, app)
    counts = Hash.new { |h, k| h[k] = { calls: 0, names: Set.new } }
    UntypedRoots.roots(calls, app).each do |row|
      next unless row[:node] == "lvar" && File.exist?(File.join(app, row[:path]))

      source = row[:source].call
      read = source.read_at(UntypedRoots.range(row[:root]), [Prism::LocalVariableReadNode, Prism::ItLocalVariableReadNode])
      next unless read

      kind, definition = UntypedRoots.local_origin(source, read)
      next unless kind == :parameter

      found = counts[[UntypedRoots.owner(source, read), definition, read.name.to_s]]
      found[:calls] += 1
      found[:names] << row[:call]["method_name"].to_s
    end
    counts
  end

  # The refused renames whose blockers name a parameter as the place an
  # untyped receiver lost its type: by parameter, the refused methods it
  # blocks and the ones it alone blocks.
  def self.renames_blocked(app, output)
    return nil unless output

    run = Dir.mktmpdir
    File.symlink(File.expand_path(app), File.join(run, "checked"))
    answers = Renamable.read_answers(run, output)
    blocked = Hash.new { |h, k| h[k] = { blocks: Set.new, alone: 0 } }
    answers.each do |answer|
      next if answer.renamable.nil? || answer.renamable

      sources = answer.causes.values.uniq
      sources.each do |source|
        match = source.match(/\Aparameter (\S+) of (?:::)?([\w:]+)#(\S+)\z/) or next
        key = [match[2], match[3], match[1]]
        blocked[key][:blocks] << answer.target
        blocked[key][:alone] += 1 if sources.size == 1
      end
    end
    blocked
  end

  def self.share(part, whole) = whole.zero? ? "-" : format("%d%%", (100.0 * part / whole).round)

  # The tables, as a Hash.
  def self.report(count, calls, app, renamable_output, top:, examples:)
    texts = Texts.new(app)
    @document_files = calls.fetch("files").to_h { [_1.fetch("path"), _1] }
    rooted = rooted_at_parameters(calls, app)
    blocked = renames_blocked(app, renamable_output)
    rows = count.rows
    groups = rows.group_by { [_1[:group], _1[:kind]] }.sort_by { |(group, kind), list| [group, -list.size, kind] }
    table = groups.map do |(group, kind), list|
      parameters = list.sum { |row| row[:method].parameters.count { _1[0] != "block" } }
      blocks = list.sum { |row| row[:method].parameters.count { _1[0] == "block" } }
      { group:, kind:, methods: list.size, parameters:, block_parameters: blocks }
    end
    seen = {}
    unseen = {}
    roots = {}
    unlock = { typed_parameters: [], rooted: 0, names: Set.new, renames_blocked: Set.new, renames_alone: 0 }
    broad_unlock = { typed_parameters: [], rooted: 0, names: Set.new, renames_blocked: Set.new, renames_alone: 0 }
    app_names = count.facts_method_names
    measure = lambda do |label, closed, open, effect|
      verdicts = closed.flat_map { |row| parameter_verdicts(row, texts).map { _1.merge(row:) } }
      counted = verdicts.reject { _1[:verdict] == :block }
      typed = counted.select { _1[:verdict] == :typed }
      untyped = counted.select { _1[:verdict] == :untyped }
      sizes = typed.map do |verdict|
        members = verdict[:union] - ["nil"]
        size = members.size >= 3 ? "3+" : members.size.to_s
        verdict[:union].include?("nil") ? "#{size} with nil" : size
      end.tally
      seen[label] = {
        methods: closed.size, parameters: counted.size, typed: typed.size, typed_by_size: sizes.sort.to_h,
        typed_with_untyped_inside: typed.count { _1[:inner_untyped] }, untyped: untyped.size,
        untyped_from_parameters: untyped.count { |verdict| verdict[:roots].all? { _1.start_with?("parameter ") } },
        no_call: counted.count { _1[:verdict] == :no_call }, templates: closed.count { _1[:in_template] }
      }
      if open
        unseen[label] = {
          methods: open.size, parameters: open.sum { |row| row[:method].parameters.count { _1[0] != "block" } },
          templates: open.count { _1[:in_template] },
          causes: open.flat_map { _1[:unseen].keys }.tally.sort_by { |cause, n| [-n, cause] }.to_h,
          only_cause: open.select { _1[:unseen].size == 1 }.map { _1[:unseen].keys.first }.tally.sort_by { |cause, n| [-n, cause] }.to_h
        }
      end
      tally = UntypedRoots::Tally.new
      untyped.each { |verdict| verdict[:roots].each { tally.add(_1, verdict[:row][:place]) } }
      roots[label] = tally.top(top)
      typed.each do |verdict|
        method = verdict[:row][:method]
        effect[:typed_parameters] << verdict
        if rooted.key?(key = [method.owner, method.name, verdict[:name]])
          effect[:rooted] += rooted[key][:calls]
          effect[:names].merge(rooted[key][:names] & app_names)
        end
        found = blocked && blocked[[method.owner, method.name, verdict[:name]]]
        next unless found

        effect[:renames_blocked].merge(found[:blocks])
        effect[:renames_alone] += found[:alone]
      end
    end
    effects = [unlock, broad_unlock]
    [1, 2, 3].each do |group|
      list = rows.select { _1[:group] == group }
      list.map { _1[:kind] }.uniq.each do |kind|
        picked = list.select { _1[:kind] == kind }
        closed = picked.select { (_1[:unseen] || {}).empty? }
        open = picked - closed
        measure.("#{group} #{kind}", closed, open, effects[0])
        # A send-family call or an entry call on an untyped receiver anywhere
        # opens every method it could reach. Typing that one receiver closes
        # all of them again, so the methods open only by it get a row of
        # their own as if it were typed.
        aside = open.select { |row| row[:unseen].keys.all? { BROAD.match?(_1) } }
        measure.("#{group} #{kind}, open only by a call on an untyped receiver that could reach any method", aside, nil, effects[1]) unless aside.empty?
      end
    end
    typed_parameters = unlock[:typed_parameters]
    picked = rows.group_by { _1[:group] }.sort.to_h do |group, list|
      [group, list.select { _1[:place] }.first(examples * 4).sample(examples, random: Random.new(1)).map do |row|
        detail = row[:unseen]&.keys&.first || row[:detail]
        "#{row[:method].target}(#{row[:method].parameters.map { |k, n| "#{k} #{n}" }.join(", ")}) at #{row[:place]}: #{row[:kind]}#{detail ? "; #{detail}" : ""}"
      end]
    end
    typed_examples = typed_parameters.select { _1[:row][:place] }.first(examples).map do |verdict|
      "#{verdict[:row][:method].target} #{verdict[:name]}: #{verdict[:union].join(" | ")} at #{verdict[:row][:place]}"
    end
    {
      methods_with_parameters: rows.size, libraries: count.libraries_failed ? "failed: #{count.libraries_failed}" : "read",
      groups: table, seen:, unseen:, untyped_roots: roots,
      effect: { typed_parameters: typed_parameters.size, untyped_calls_rooted_there: unlock[:rooted],
                refused_renames_naming_them: blocked ? unlock[:renames_blocked].size : nil,
                refused_renames_they_alone_block: blocked ? unlock[:renames_alone] : nil,
                app_method_names_called_there: unlock[:names].size,
                untyped_calls_rooted_at_any_parameter: rooted.values.sum { _1[:calls] },
                with_the_untyped_receivers_typed: { typed_parameters: broad_unlock[:typed_parameters].size, untyped_calls_rooted_there: broad_unlock[:rooted],
                                                    app_method_names_called_there: broad_unlock[:names].size,
                                                    refused_renames_naming_them: blocked ? broad_unlock[:renames_blocked].size : nil,
                                                    refused_renames_they_alone_block: blocked ? broad_unlock[:renames_alone] : nil } },
      scopes: { lambdas: count.scopes.size, parameters: count.scopes.sum { _1[:parameters] },
                with_typed_calls: count.scopes.count { _1[:calls].positive? }, with_untyped_calls: count.scopes.count { _1[:untyped_calls].positive? } },
      examples: picked, typed_examples:
    }
  end

  def self.markdown(result)
    lines = ["#{result[:methods_with_parameters]} methods with a parameter. Library signatures: #{result[:libraries]}.", "",
             "| group | kind | methods | parameters | block parameters |", "| --- | --- | ---: | ---: | ---: |"]
    result[:groups].each { lines << "| #{_1[:group]} | #{_1[:kind]} | #{_1[:methods]} | #{_1[:parameters]} | #{_1[:block_parameters]} |" }
    lines += ["", "Every call seen (groups 1 to 3). (a) typed, by the union's size; (b) untyped; (c) no call.", "",
              "| group | methods | parameters | (a) typed | sizes | (a) with untyped inside | (b) untyped | (b) only from parameters | (c) no call | named in a template |",
              "| --- | ---: | ---: | ---: | --- | ---: | ---: | ---: | ---: | ---: |"]
    result[:seen].each do |name, row|
      lines << "| #{name} | #{row[:methods]} | #{row[:parameters]} | #{row[:typed]} | #{row[:typed_by_size].map { "#{_1}: #{_2}" }.join(", ")} | " \
               "#{row[:typed_with_untyped_inside]} | #{row[:untyped]} | #{row[:untyped_from_parameters]} | #{row[:no_call]} | #{row[:templates]} |"
    end
    lines += ["", "A caller may be unseen (not in (a)).", "", "| group | methods | parameters | named in a template | causes (methods) | only cause (methods) |",
              "| --- | ---: | ---: | ---: | --- | --- |"]
    result[:unseen].each do |name, row|
      next if row[:methods].zero?

      lines << "| #{name} | #{row[:methods]} | #{row[:parameters]} | #{row[:templates]} | #{row[:causes].map { "#{_1} #{_2}" }.join("; ")} | " \
               "#{row[:only_cause].map { "#{_1} #{_2}" }.join("; ")} |"
    end
    lines += ["", "Roots of the untyped values passed in (b):"]
    result[:untyped_roots].each do |name, roots|
      next if roots.empty?

      lines << "- #{name}: #{roots.map { |root, row| "#{root} #{row["count"]}" }.join("; ")}"
    end
    effect = result[:effect]
    lines += ["", "Effect of a type on the (a) parameters: #{effect[:typed_parameters]} parameters; untyped calls rooted at one of them " \
                  "#{effect[:untyped_calls_rooted_there]} (at any parameter: #{effect[:untyped_calls_rooted_at_any_parameter]}), calling #{effect[:app_method_names_called_there]} names the app defines; " \
                  "refused renames that name one #{effect[:refused_renames_naming_them] || "-"}, of them blocked by that one alone " \
                  "#{effect[:refused_renames_they_alone_block] || "-"}.",
              "", "More once the calls on an untyped receiver that could reach any method are typed: " \
                  "#{effect.dig(:with_the_untyped_receivers_typed, :typed_parameters)} parameters in (a); untyped calls rooted at one of them " \
                  "#{effect.dig(:with_the_untyped_receivers_typed, :untyped_calls_rooted_there)}, calling #{effect.dig(:with_the_untyped_receivers_typed, :app_method_names_called_there)} names the app defines; refused renames that name one " \
                  "#{effect.dig(:with_the_untyped_receivers_typed, :refused_renames_naming_them) || "-"}, blocked by that one alone " \
                  "#{effect.dig(:with_the_untyped_receivers_typed, :refused_renames_they_alone_block) || "-"}.",
              "", "Scope lambdas with a parameter: #{result[:scopes].map { "#{_1} #{_2}" }.join(", ")}."]
    lines.join("\n")
  end

  def self.main(argv)
    options = { top: 10, examples: 5 }
    OptionParser.new do |parser|
      parser.on("--renamable DIR") { options[:renamable] = _1 }
      parser.on("--top N", Integer) { options[:top] = _1 }
      parser.on("--examples N", Integer) { options[:examples] = _1 }
    end.parse!(argv)
    app, output = argv
    abort "usage: parameter_callers.rb <app> <output folder> [--renamable DIR] [--top N] [--examples N]" unless app && output
    FileUtils.mkdir_p(output)
    calls = calls_of(app, output)
    facts = JSON.parse(File.read(File.join(app, ".sigfactory/facts.json"), encoding: "UTF-8"))
    count = Count.new(app, calls, facts)
    result = report(count, calls, app, options[:renamable], top: options[:top], examples: options[:examples])
    File.write(File.join(output, "summary.json"), JSON.pretty_generate(result))
    File.write(File.join(output, "summary.md"), markdown(result) + "\n")
    puts markdown(result)
  end
end

ParameterCallers.main(ARGV) if $PROGRAM_NAME == __FILE__
