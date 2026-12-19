# frozen_string_literal: true
# rbs_inline: enabled

require_relative "literal"
require "prism"
require "set"
require_relative "facts"
require_relative "assigned"
require_relative "results"
require_relative "templates"

module Sigfactory
  # Decides the type of each instance variable a template reads, from the
  # type decided for the same variable of the controllers whose view runs
  # the template. A controller hands its instance variables to the view
  # it renders with (view_assigns), and the view sets each on itself
  # (assign), so a template reads what its controller wrote before the
  # render. The type is the union of the controllers' types, and only
  # where every render of every template of the view that reads the
  # variable comes after a write of it in the controller: a render on a
  # path that has not written it reads nil, and the type would not say so.
  #
  # A render counts where the text settles which template it renders: a
  # template's own action, which renders it at its end, `render` with a
  # name written as a literal, and `mail` in a mailer's action. A render
  # whose template the text does not settle, one outside an action, and
  # one in another controller of the template's full name keep the
  # variable untyped, with the reason.
  #
  # It is pure: the app's Ruby texts, the facts, the templates as Action
  # View runs them, and the controllers' variables in, the variables of
  # the view classes out. It knows Prism and the facts, and nothing of
  # the checker or files.
  module ViewVariables
    # The variables Action Controller keeps out of the view: each of its
    # protected instance variables starts with an underscore.
    PROTECTED = /\A@_/ #: Regexp

    # The calls that end the request without a render of the action's
    # template, as a `return` after them does.
    HALTING = %i[redirect_to redirect_back redirect_back_or_to head render raise fail].to_set.freeze #: Set[Symbol]

    # The keys of `render` that render no template.
    NO_TEMPLATE = %i[json plain html body inline xml js nothing].to_set.freeze #: Set[Symbol]

    # The keys of `render` that render options alone, so the action's own
    # template.
    OPTIONS = %i[status layout locals formats content_type location variants].to_set.freeze #: Set[Symbol]

    # Where the view folder of a template's path starts.
    VIEWS = "app/views/" #: String

    # What a render renders: the action's own template (:default), one by
    # its bare name (:action) or its full name (:template), a partial or
    # nothing (:other), or a template the text does not settle (:unknown).
    Target = Data.define(
      :kind, #: Symbol
      :name #: String?
    )

    # A call that can render a template, where it is written.
    Site = Data.define(
      :call, #: Prism::CallNode
      :path, #: String
      :owner, #: String?
      :def_node, #: Prism::DefNode?
      :target #: Target
    )

    # @rbs texts: Hash[String, String]
    # @rbs facts: Facts
    # @rbs templates: Array[Facts::Template]
    # @rbs variables: Array[Results::Variable]
    # @rbs assignments: Array[Results::Assignment]
    #: (Hash[String, String], Facts, Array[Facts::Template], Array[Results::Variable], Array[Results::Assignment]) -> Array[Results::Variable]
    def self.decide(texts, facts, templates, variables, assignments)
      Decision.new(texts, facts, templates, variables, assignments).variables
    end

    # What a call of `render` renders, from its arguments.
    # @rbs call: Prism::CallNode
    #: (Prism::CallNode) -> Target
    def self.target(call)
      arguments = call.arguments&.arguments || []
      return Target.new(kind: :default, name: nil) if arguments.empty?

      first = arguments.fetch(0)

      if (name = literal(first))
        return Target.new(kind: name.include?("/") ? :template : :action, name: name.delete_prefix("/"))
      end
      return Target.new(kind: :unknown, name: nil) unless first.is_a?(Prism::KeywordHashNode) || first.is_a?(Prism::HashNode)

      keys = {} #: Hash[Symbol, Prism::Node]
      first.elements.each do |element|
        return Target.new(kind: :unknown, name: nil) unless element.is_a?(Prism::AssocNode) && element.key.is_a?(Prism::SymbolNode)

        keys[Literal.symbol(element.key.unescaped)] = element.value
      end
      return Target.new(kind: :other, name: nil) if keys.key?(:partial) || keys.keys.any? { NO_TEMPLATE.include?(_1) }

      %i[template action].each do |key|
        value = keys[key] or next
        named = literal(value) or return Target.new(kind: :unknown, name: nil)
        return Target.new(kind: key == :template || named.include?("/") ? :template : :action, name: named.delete_prefix("/"))
      end
      return Target.new(kind: :default, name: nil) if keys.keys.all? { OPTIONS.include?(_1) }

      Target.new(kind: :unknown, name: nil)
    end

    # A symbol or a string with no interpolation.
    # @rbs node: Prism::Node
    #: (Prism::Node) -> String?
    def self.literal(node)
      case node
      when Prism::SymbolNode, Prism::StringNode then node.unescaped
      end
    end

    # The instance variables a text reads and writes.
    # @rbs text: String
    #: (String) -> [Set[String], Set[String]]
    def self.variables_of(text)
      reads = Set.new #: Set[String]
      writes = Set.new #: Set[String]
      pending = [Prism.parse(text).value] #: Array[Prism::Node]
      while (node = pending.pop)
        case node
        when Prism::InstanceVariableReadNode then reads << node.name.to_s
        when Prism::InstanceVariableWriteNode, Prism::InstanceVariableTargetNode then writes << node.name.to_s
        when Prism::InstanceVariableOperatorWriteNode, Prism::InstanceVariableAndWriteNode, Prism::InstanceVariableOrWriteNode
          reads << node.name.to_s
          writes << node.name.to_s
        end
        pending.concat(node.compact_child_nodes)
      end
      [reads, writes]
    end

    # The decision for one run: what every template, controller, and
    # module the texts hold says, read once.
    class Decision
      # @rbs @facts: Facts
      # @rbs @templates: Array[Facts::Template]
      # @rbs @rows: Hash[[String, String], Results::Variable]
      # @rbs @code: Assigned::Code
      # @rbs @sites: Array[Site]
      # @rbs @actions: Hash[String, Set[[String, Integer]]]
      # @rbs @controllers: Hash[String, Facts::Controller]
      # @rbs @read: Hash[String, Set[String]]
      # @rbs @written: Set[String]
      # @rbs @by_path: Hash[String, Facts::Template]
      # @rbs @safe: Hash[[String, String], [Array[String]?, String?]]
      # @rbs @writes: Hash[String, Array[Results::Assignment]]

      # @rbs texts: Hash[String, String]
      # @rbs facts: Facts
      # @rbs templates: Array[Facts::Template]
      # @rbs variables: Array[Results::Variable]
      # @rbs assignments: Array[Results::Assignment]
      #: (Hash[String, String], Facts, Array[Facts::Template], Array[Results::Variable], Array[Results::Assignment]) -> void
      def initialize(texts, facts, templates, variables, assignments)
        @writes = assignments.group_by(&:name)
        @facts = facts
        @templates = templates.select(&:code)
        @rows = variables.to_h { [[_1.owner, _1.name], _1] }
        @code = Assigned::Code.new(texts)
        @controllers = facts.controllers.to_h { [_1.name, _1] }
        @actions = facts.controllers.to_h do |controller|
          places = controller.actions.filter_map do |action|
            found = @code.find(controller.name, action.to_sym) or next
            place = [found.last.path, found.last.node.location.start_offset] #: [String, Integer]
            place
          end
          [controller.name, places.to_set]
        end
        @sites = texts.sort.flat_map { |path, text| sites(path, Prism.parse(text).value, nil, nil) }
        @read = {}
        @written = Set.new
        @templates.each do |template|
          reads, writes = ViewVariables.variables_of(template.code.to_s)
          @read[template.path] = reads
          @written.merge(writes)
        end
        # A template that another template renders by its full name runs
        # in that view, which is not known here.
        @templates.each do |template|
          tree = Prism.parse(template.code.to_s).value
          sites(template.path, tree, nil, nil).each do |site|
            target = site.target
            next unless template_call?(site.call) && %i[unknown template].include?(target.kind)

            @sites << site.with(owner: nil, def_node: nil)
          end
        end
        @by_path = @templates.to_h { [_1.path, _1] }
        @safe = {}
      end

      #: () -> Array[Results::Variable]
      def variables
        classes = @templates.group_by { Templates.view_class(_1.owners, @facts.views) }
        classes.delete(Templates::ANY)
        classes.sort.flat_map do |view, members|
          names = members.flat_map { @read.fetch(_1.path).to_a }.uniq.sort.grep_v(PROTECTED)
          names.map do |name|
            type, reason = decide(view, members.select { @read.fetch(_1.path).include?(name) }, name)
            Results::Variable.new(owner: view, name: name, type: type, reason: reason)
          end
        end
      end

      private

      # The type of the variable in the view, or nil and the reason.
      # @rbs view: String
      # @rbs members: Array[Facts::Template]
      # @rbs name: String
      #: (String, Array[Facts::Template], String) -> [String?, String?]
      def decide(view, members, name)
        left = "so sigfactory leaves it untyped"
        return [nil, "a template writes it too, #{left}"] if @written.include?(name)

        helper = helper_writing(members, name)
        return [nil, "the helper #{helper} writes it on the view, #{left}"] if helper

        owners = [] #: Array[String]
        members.sort_by(&:path).each do |template|
          found, reason = safe(template, name)
          return [nil, "#{reason}, #{left}"] unless found

          owners |= found
        end
        types = owners.sort.map do |owner|
          row = row(owner, name)
          return [nil, "#{owner.delete_prefix("::")} never writes it, #{left}"] unless row
          type = row.type
          return [nil, "#{owner.delete_prefix("::")} leaves #{name} untyped, #{left}"] unless type

          written(row, type)
        end
        return [nil, "no controller renders a template of #{view.delete_prefix("::")} that reads it, #{left}"] if types.empty?

        type = Results.union(types)
        # The checker narrows no instance variable, and a template has no
        # place for the note that narrows one in a def, so a guarded read
        # of a value that can be nil would be flagged.
        return [nil, "it can be nil (`#{type}`), and the checker does not narrow it after a test in a template, #{left}"] if Results.arms(type).include?("nil")

        Results.typed(type, "its type", ", #{left}")
      end

      # The first helper of a view that the members run in which writes
      # the variable.
      # @rbs members: Array[Facts::Template]
      # @rbs name: String
      #: (Array[Facts::Template], String) -> String?
      def helper_writing(members, name)
        helpers = members.flat_map(&:owners).uniq.flat_map do |owner|
          @facts.views.find { _1.owner == owner }&.helpers || []
        end
        helpers.uniq.sort.find do |helper|
          body = @code.modules["::#{helper.delete_prefix("::")}"] or next false
          body.defs.each_value.any? { |found| Assigned::Code.writes(found.node).include?(name.to_sym) }
        end
      end

      # The controllers whose views run the template on a path that wrote
      # the variable first, or nil and why a render can come first.
      # @rbs template: Facts::Template
      # @rbs name: String
      # @rbs seen: Set[String]
      #: (Facts::Template, String, ?Set[String]) -> [Array[String]?, String?]
      def safe(template, name, seen = Set.new)
        key = [template.path, name] #: [String, String]
        return @safe.fetch(key) if @safe.key?(key)
        return [nil, "#{template.path} renders itself"] unless seen.add?(template.path)

        @safe[key] = partial?(template) ? safe_partial(template, name, seen) : safe_page(template, name)
      end

      # A partial runs in the view of each template that renders it.
      # @rbs template: Facts::Template
      # @rbs name: String
      # @rbs seen: Set[String]
      #: (Facts::Template, String, Set[String]) -> [Array[String]?, String?]
      def safe_partial(template, name, seen)
        renderers = template.rendered_by
        return [nil, "a render sigfactory cannot read may run #{template.path}"] if renderers.nil? || renderers.empty?

        owners = [] #: Array[String]
        renderers.sort.each do |renderer|
          return [nil, "#{renderer.delete_prefix("::")} renders #{template.path} from its code"] if renderer.start_with?("::")

          found = @by_path[renderer] or return [nil, "#{renderer} renders #{template.path} and the checker does not read it"]
          inner, reason = safe(found, name, seen)
          return [nil, reason] unless inner

          owners |= inner
        end
        [owners, nil]
      end

      # A template that is no partial: its owner's actions render it, at
      # the end of its own action or with `render` by its name.
      # @rbs template: Facts::Template
      # @rbs name: String
      #: (Facts::Template, String) -> [Array[String]?, String?]
      def safe_page(template, name)
        owner = template.owners.first
        return [nil, "#{template.path} runs in the views of several owners"] unless template.owners.size == 1 && owner

        controller = @controllers[owner] or return [nil, "#{owner.delete_prefix("::")} is no controller of the app's"]
        return [nil, "#{template.path} is outside #{VIEWS}"] unless template.path.start_with?(VIEWS)

        full = template.path.delete_prefix(VIEWS).sub(/\.[^\/]*\z/, "")
        action = File.basename(full)
        mailer = mailer?(owner)
        family = family(owner)
        @sites.each do |site|
          next unless renders?(site, full, action, family)
          next if in_action?(site, owner)

          place = "#{site.path}:#{site.call.location.start_line}"
          return [nil, "#{place} renders a template the text does not name"] if site.target.kind == :unknown

          return [nil, "#{place} renders #{template.path} outside an action of #{owner.delete_prefix("::")}"]
        end
        descendant = @controllers.values.find { _1.name != owner && family.include?(_1.name) && _1.actions.include?(action) }
        return [nil, "#{descendant.name.delete_prefix("::")} runs the action #{action} too"] if descendant

        reached = false
        controller.actions.sort.each do |each|
          found = @code.find(owner, each.to_sym)
          own = each == action
          if found.nil?
            return [nil, "the action #{each} of #{owner.delete_prefix("::")} is written outside the app's code"] if own

            next
          end
          probes = action_sites(found.last, full, action, own, mailer)
          next if probes.empty? && !(own && !mailer)

          reached = true
          reason = written_at(controller, each, found.last, probes, own && !mailer, name)
          return [nil, reason] if reason
        end
        unless controller.actions.include?(action) || mailer || @code.find(owner, action.to_sym)
          # Rails renders a template that has no action of its name too.
          reached = true
          return [nil, "the action #{action}, which only the template makes, can render it before a write"] unless entered?(controller, action, name)
        end
        return [nil, "no action of #{owner.delete_prefix("::")} renders #{template.path}"] unless reached

        [[owner], nil]
      end

      # The render sites within one action that can render the template:
      # `render` by its name, or with options alone in its own action,
      # `respond_to` in its own action, and `mail` in a mailer's.
      # @rbs found: Assigned::Def
      # @rbs full: String
      # @rbs action: String
      # @rbs own: bool
      # @rbs mailer: bool
      #: (Assigned::Def, String, String, bool, bool) -> Array[Prism::CallNode]
      def action_sites(found, full, action, own, mailer)
        start = found.node.location.start_offset
        @sites.filter_map do |site|
          next unless site.path == found.path && site.def_node&.location&.start_offset == start

          target = site.target
          call = site.call
          hit = case call.name
                when :mail then own && mailer
                when :respond_to then own && !mailer
                else
                  case target.kind
                  when :default then own
                  when :action then target.name == action
                  when :template then target.name == full
                  when :unknown then true
                  else false
                  end
                end
          call if hit
        end
      end

      # Why a render in the action can come before a write, or nil when
      # every one comes after.
      # @rbs controller: Facts::Controller
      # @rbs action: String
      # @rbs found: Assigned::Def
      # @rbs probes: Array[Prism::CallNode]
      # @rbs ends: bool
      # @rbs name: String
      #: (Facts::Controller, String, Assigned::Def, Array[Prism::CallNode], bool, String) -> String?
      def written_at(controller, action, found, probes, ends, name)
        where = "#{controller.name.delete_prefix("::")}##{action}"
        unknown = probes.find { |call| call.name == :render && ViewVariables.target(call).kind == :unknown }
        return "#{found.path}:#{unknown.location.start_line} renders a template the text does not name" if unknown

        verdict = Assigned::Verdict.new(@code, @facts.controllers, controller.name, name.to_sym)
        flow = Assigned::Flow.new(verdict, controller.name, name.to_sym, halts: true, probes: probes.to_set { _1.location.start_offset })
        last = flow.run(found.node.body, entered?(controller, action, name))
        probes.each do |call|
          next if flow.probed[call.location.start_offset].equal?(true)

          return "#{found.path}:#{call.location.start_line} renders before #{where} writes #{name}"
        end
        return nil unless ends
        return "#{where} can end before it writes #{name}" if last.equal?(false)

        early = flow.returns.find { |node, written| !written && !halting?(node) }
        "#{found.path}:#{early.first.location.start_line} returns before #{where} writes #{name}" if early
      end

      # Whether every way into the action has written the variable: the
      # controller's initialize, or a before_action that runs for it with
      # no condition and writes it on every path that goes on.
      # @rbs controller: Facts::Controller
      # @rbs action: String
      # @rbs name: String
      #: (Facts::Controller, String, String) -> bool
      def entered?(controller, action, name)
        verdict = Assigned::Verdict.new(@code, @facts.controllers, controller.name, name.to_sym)
        constructor = @code.find(controller.name, :initialize)
        if constructor
          flow = Assigned::Flow.new(verdict, controller.name, name.to_sym, halts: false)
          return true if flow.run(constructor.last.node.body, false).equal?(true) && !flow.early_return
        end
        controller.callbacks.any? do |callback|
          method = callback.method
          next false unless method && !callback.conditional
          next false if (only = callback.only) && !only.include?(action)
          next false if callback.except.include?(action)

          verdict.writes?(controller.name, method.to_sym, true)
        end
      end

      # A return whose value ends the request without the action's render.
      # @rbs node: Prism::ReturnNode
      #: (Prism::ReturnNode) -> bool
      def halting?(node)
        value = node.arguments&.arguments&.first
        # Only the library's own call performs or raises; a def of the name
        # in the app may return without either, and Rails then renders the
        # action's template.
        value.is_a?(Prism::CallNode) && value.receiver.nil? && HALTING.include?(value.name) && value.name != :render && !@code.defines?(value.name)
      end

      # Whether a site can render the template: by its full name anywhere,
      # by its bare name or its action's default in the classes that run
      # the template's actions, and any render whose template the text
      # does not name there.
      # @rbs site: Site
      # @rbs full: String
      # @rbs action: String
      # @rbs family: Set[String]
      #: (Site, String, String, Set[String]) -> bool
      def renders?(site, full, action, family)
        target = site.target
        return target.name == full if target.kind == :template
        return false if site.call.name == :mail

        near = site.owner.nil? || family.include?(site.owner) || @code.modules.key?(site.owner)
        return false unless near

        return true if site.call.name == :respond_to

        case target.kind
        when :action then target.name == action
        when :default, :unknown then true
        else false
        end
      end

      # Whether a site is in the body of an action the owner runs, which
      # the owner's actions are read for.
      # @rbs site: Site
      # @rbs owner: String
      #: (Site, String) -> bool
      def in_action?(site, owner)
        node = site.def_node or return false
        @actions.fetch(owner, Set.new).include?([site.path, node.location.start_offset])
      end

      # The class and the classes the texts derive from it or it derives
      # from, all of which run the class's actions or its callbacks.
      # @rbs owner: String
      #: (String) -> Set[String]
      def family(owner)
        [*@code.chain(owner), *@code.family(owner)].to_set
      end

      # Whether the owner is a mailer: Action Mailer renders at `mail`.
      # @rbs owner: String
      #: (String) -> bool
      def mailer?(owner)
        name = owner.delete_prefix("::")
        seen = Set.new #: Set[String]
        loop do
          return true if name == "ActionMailer::Base"
          return false unless seen.add?(name)

          above = @facts.namespace(name)&.superclass or return false
          name = above.delete_prefix("::")
        end
      end

      # The row decided for the variable on the owner or the nearest class
      # above it that has one: the topmost class that writes a variable
      # holds the family's one type.
      # @rbs owner: String
      # @rbs name: String
      #: (String, String) -> Results::Variable?
      def row(owner, name)
        @code.chain(owner).each do |klass|
          found = @rows[[klass, name]]
          return found if found
        end
        nil
      end

      # The type of the values the row's class and the classes below it
      # write. The row adds nil where a method may read the variable before
      # any write, but every render a template runs in comes after a write,
      # so nil stays only where a written value can be nil.
      # @rbs row: Results::Variable
      # @rbs type: String
      #: (Results::Variable, String) -> String
      def written(row, type)
        writes = @writes.fetch(row.name, []).select { _1.owner && @code.chain(_1.owner.to_s).include?(row.owner) }
        return type if writes.empty?

        nilable = writes.any? { |write| Results.arms(write.type).any? { _1 == "nil" || _1.end_with?("?") } }
        arms = Results.arms(type)
        arms -= ["nil"] unless nilable
        Results.union(arms)
      end
      
# Whether a template is a partial: its file name starts with an
      # underscore.
      # @rbs template: Facts::Template
      #: (Facts::Template) -> bool
      def partial?(template) = File.basename(template.path).start_with?("_")

      # Whether a `render` in a template names a template, not a partial.
      # @rbs call: Prism::CallNode
      #: (Prism::CallNode) -> bool
      def template_call?(call)
        first = call.arguments&.arguments&.first
        return false unless first.is_a?(Prism::KeywordHashNode) || first.is_a?(Prism::HashNode)

        first.elements.any? { _1.is_a?(Prism::AssocNode) && _1.key.is_a?(Prism::SymbolNode) && %i[template action].include?(Literal.symbol(_1.key.unescaped)) }
      end

      # Every call on self of render, respond_to, or mail in a tree, with
      # the class and the def it is written in.
      # @rbs path: String
      # @rbs node: Prism::Node
      # @rbs owner: String?
      # @rbs def_node: Prism::DefNode?
      # @rbs nesting: Array[String]
      #: (String, Prism::Node, String?, Prism::DefNode?, ?Array[String]) -> Array[Site]
      def sites(path, node, owner, def_node, nesting = [])
        case node
        when Prism::ClassNode, Prism::ModuleNode
          written = node.constant_path.slice
          name = written.start_with?("::") ? written : "#{nesting.last}::#{written}"
          inner = [*nesting, name]
          return node.compact_child_nodes.flat_map { sites(path, _1, name, nil, inner) }
        when Prism::DefNode
          return node.compact_child_nodes.flat_map { sites(path, _1, owner, node.receiver ? nil : node, nesting) }
        when Prism::CallNode
          found = [] #: Array[Site]
          if (node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode)) && %i[render respond_to mail].include?(node.name)
            target = node.name == :render ? ViewVariables.target(node) : Target.new(kind: :other, name: nil)
            found << Site.new(call: node, path:, owner:, def_node:, target:)
          end
          return found + node.compact_child_nodes.flat_map { sites(path, _1, owner, def_node, nesting) }
        end
        node.compact_child_nodes.flat_map { sites(path, _1, owner, def_node, nesting) }
      end
    end
  end
end
