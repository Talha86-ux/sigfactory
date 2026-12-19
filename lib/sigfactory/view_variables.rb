# frozen_string_literal: true
# rbs_inline: enabled

require_relative "literal"
require "prism"
require "set"
require_relative "facts"
require_relative "assigned"
require_relative "results"
require_relative "templates"
require_relative "closed_world"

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
  # SIGFACTORY_RENDER_CALLERS=1 turns on two further shapes, both off by
  # default so a run without the switch writes what it writes today. A
  # `respond_to` whose block the text settles, and whose every arm
  # performs a response that renders no template, is no render of any
  # page: an arm with no block, or a block that returns without
  # performing, still lets Rails render a template. A named-template
  # `render` in a method that is no action is typed only when every
  # call of that name anywhere in the texts sits in a def of a class in
  # the chain, that def is an action or an unconditional symbol
  # callback, and Assigned's flow shows the variable written before
  # that call on every path. A call in a class-body block, a module
  # def, a lambda, or another class keeps the variable untyped. Any
  # other render outside an action stays untyped with the same reason.
  #
  # SIGFACTORY_HELPER_RENDERS=1 turns on one further shape, off by
  # default so a run without the switch writes what it writes today. A
  # helper whose `render` the text does not name is typed only when the
  # helper forwards its parameters to that `render`, every call of the
  # helper in the texts and the templates is one this decision can see,
  # and every such call passes a literal template name. A splat, a
  # variable, a computed name, or a call the texts and the templates
  # do not show keeps the variable untyped with the same reason. A
  # `send`, `public_send`, `__send__`, or `method` on
  # self or with no receiver, in a controller, a helper, or a
  # template, can reach the helper, including a send whose name is
  # not a literal, so those keep the variable untyped too. A send on
  # a receiver that cannot be the view is no call of the helper. If
  # the texts and the templates show no call of the helper, and no
  # such send or method can reach it, the render does not run. A
  # literal that is not this template is no render of it. A literal
  # that is this template is a render of it, and the write still has
  # to come first.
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

    # Macros whose symbol argument names a callback Rails runs. A
    # `skip_*` does not call the method; it still names it, so a symbol
    # there is not a hidden caller.
    CALLBACK_MACROS = %i[
      before_action after_action around_action
      append_before_action prepend_before_action
      append_after_action prepend_after_action
      append_around_action prepend_around_action
      skip_before_action skip_after_action skip_around_action
    ].to_set.freeze #: Set[Symbol]

    # Visibility macros whose symbol argument only changes who can call
    # the method, and does not itself call it.
    VISIBILITY = %i[private protected public].to_set.freeze #: Set[Symbol]

    # Calls that end an arm of `respond_to` without a template, as the
    # library defines them.
    ARM_HALTS = %i[head redirect_to redirect_back redirect_back_or_to raise fail].to_set.freeze #: Set[Symbol]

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
      target_of(call.arguments&.arguments || [])
    end

    # What `render` with these arguments renders.
    # @rbs arguments: Array[Prism::Node]
    #: (Array[Prism::Node]) -> Target
    def self.target_of(arguments)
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

    # Whether the research allowlist for renders outside an action is on.
    #: () -> bool
    def self.render_callers? = ENV["SIGFACTORY_RENDER_CALLERS"] == "1"

    # Whether the research allowlist for a helper `render` the text does
    # not name is on.
    #: () -> bool
    def self.helper_renders? = ENV["SIGFACTORY_HELPER_RENDERS"] == "1"

    # Whether a `respond_to` on self is a block the text settles, whose
    # every arm performs a response that renders no template. A missing
    # block, an arm with no block, a variant arm, a statement that is no
    # arm, or an arm that can finish without performing all leave Rails
    # to render a template, so they keep today's reading of `respond_to`.
    # `defined` is true for a name the app defines, because a def of
    # `head` or `render` may return without performing.
    # @rbs call: Prism::CallNode
    # @rbs defined: ^(Symbol) -> bool
    #: (Prism::CallNode, ?^(Symbol) -> bool) -> bool
    def self.no_template_respond?(call, defined = ->(_name) { false })
      return false unless call.name == :respond_to
      return false unless call.arguments.nil? || call.arguments.arguments.empty?
      return false if defined.call(:respond_to) || defined.call(:render)

      block = call.block
      return false unless block.is_a?(Prism::BlockNode)

      format = format_parameter(block) or return false
      body = block.body
      statements = body.is_a?(Prism::StatementsNode) ? body.body : (body ? [body] : []) #: Array[Prism::Node]
      return false if statements.empty?
      return false unless statements.all? { |statement| format_arm?(statement, format) }

      statements.all? { |arm| arm_without_template?(arm, defined) }
    end

    # The one required block parameter of a `respond_to` block.
    # @rbs block: Prism::BlockNode
    #: (Prism::BlockNode) -> Symbol?
    def self.format_parameter(block)
      params = block.parameters
      return nil unless params.is_a?(Prism::BlockParametersNode)

      inner = params.parameters
      return nil unless inner.is_a?(Prism::ParametersNode)
      return nil unless inner.requireds.size == 1 && inner.optionals.empty? && inner.posts.empty? &&
                        inner.keywords.empty? && inner.rest.nil? && inner.keyword_rest.nil? && inner.block.nil?

      required = inner.requireds.first
      required.name if required.is_a?(Prism::RequiredParameterNode)
    end

    # Whether the statement is `format.name` or `format.name { ... }` on
    # the block parameter, with no arguments: a variant chain is another
    # shape, and the text does not settle it here.
    # @rbs node: Prism::Node
    # @rbs format: Symbol
    #: (Prism::Node, Symbol) -> bool
    def self.format_arm?(node, format)
      return false unless node.is_a?(Prism::CallNode)
      return false unless node.arguments.nil? || node.arguments.arguments.empty?

      receiver = node.receiver
      receiver.is_a?(Prism::LocalVariableReadNode) && receiver.name == format
    end

    # Whether an arm performs a response that renders no template on
    # every path. An arm with no block is `format.html`, which leaves
    # Rails to render the template.
    # @rbs arm: Prism::Node
    # @rbs defined: ^(Symbol) -> bool
    #: (Prism::Node, ^(Symbol) -> bool) -> bool
    def self.arm_without_template?(arm, defined)
      return false unless arm.is_a?(Prism::CallNode)

      block = arm.block
      return false unless block.is_a?(Prism::BlockNode)
      return false unless block.parameters.nil?

      performed_without_template?(block.body, defined) == :ok
    end

    # How a piece of an arm ends: `:ok` when every path has performed a
    # response that renders no template, `:open` when a path can leave
    # the arm without performing, `:bad` when a path renders a template
    # or a template the text does not name.
    # @rbs node: Prism::Node?
    # @rbs defined: ^(Symbol) -> bool
    #: (Prism::Node?, ^(Symbol) -> bool) -> Symbol
    def self.performed_without_template?(node, defined)
      return :open if node.nil?

      case node
      when Prism::StatementsNode
        node.body.inject(:open) do |state, child|
          return :bad if state == :bad

          nxt = performed_without_template?(child, defined)
          state == :ok ? :ok : nxt
        end
      when Prism::ParenthesesNode then performed_without_template?(node.body, defined)
      when Prism::IfNode
        at = performed_without_template?(node.predicate, defined)
        return :bad if at == :bad
        return :ok if at == :ok

        meet_arm(performed_without_template?(node.statements, defined),
                 node.subsequent ? performed_without_template?(node.subsequent, defined) : :open)
      when Prism::UnlessNode
        at = performed_without_template?(node.predicate, defined)
        return :bad if at == :bad
        return :ok if at == :ok

        meet_arm(performed_without_template?(node.statements, defined),
                 node.else_clause ? performed_without_template?(node.else_clause, defined) : :open)
      when Prism::ElseNode then performed_without_template?(node.statements, defined)
      when Prism::BeginNode
        body = performed_without_template?(node.statements, defined)
        rescued = node.rescue_clause ? performed_without_template?(node.rescue_clause, defined) : :ok
        combined = meet_arm(body, rescued)
        ensured = performed_without_template?(node.ensure_clause&.statements, defined)
        return :bad if combined == :bad || ensured == :bad
        return :ok if ensured == :ok

        combined
      when Prism::RescueNode
        meet_arm(performed_without_template?(node.statements, defined),
                 node.subsequent ? performed_without_template?(node.subsequent, defined) : :open)
      when Prism::ReturnNode, Prism::BreakNode, Prism::NextNode
        inner = performed_without_template?(node.arguments, defined)
        inner == :ok ? :ok : :bad
      when Prism::CallNode
        halt = halt_without_template(node, defined)
        return halt if halt

        node.compact_child_nodes.each do |child|
          return :bad if performed_without_template?(child, defined) == :bad
        end
        :open
      else
        node.compact_child_nodes.each do |child|
          return :bad if performed_without_template?(child, defined) == :bad
        end
        :open
      end
    end

    # @rbs left: Symbol
    # @rbs right: Symbol
    #: (Symbol, Symbol) -> Symbol
    def self.meet_arm(left, right)
      return :bad if left == :bad || right == :bad
      return :ok if left == :ok && right == :ok

      :open
    end

    # `:ok` when the call is a library halt that renders no template,
    # `:bad` when it renders a template or a template the text does not
    # name, nil when it is no halt.
    # @rbs node: Prism::CallNode
    # @rbs defined: ^(Symbol) -> bool
    #: (Prism::CallNode, ^(Symbol) -> bool) -> Symbol?
    def self.halt_without_template(node, defined)
      return nil unless node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode)
      return :bad if defined.call(node.name) && (node.name == :render || ARM_HALTS.include?(node.name))

      if node.name == :render
        return no_template_render?(node) ? :ok : :bad
      end
      return :ok if ARM_HALTS.include?(node.name)
      return :bad if %i[respond_to mail].include?(node.name)

      nil
    end

    # Whether `render` names a key that renders no template, and does
    # not also name a partial.
    # @rbs call: Prism::CallNode
    #: (Prism::CallNode) -> bool
    def self.no_template_render?(call)
      return false unless target(call).kind == :other

      first = call.arguments&.arguments&.first
      return false unless first.is_a?(Prism::KeywordHashNode) || first.is_a?(Prism::HashNode)

      keys = first.elements.filter_map do |element|
        element.key.unescaped if element.is_a?(Prism::AssocNode) && element.key.is_a?(Prism::SymbolNode)
      end
      keys.any? { |key| NO_TEMPLATE.any? { |name| name.to_s == key } } && keys.none? { |key| key == "partial" }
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
      # @rbs @texts: Hash[String, String]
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
        @texts = texts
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
          next if allowed_outside?(site, name, owner, full, action)
          helper = allowed_helper?(site, name, owner, template, full, action)
          next if helper == true
          return [nil, helper] if helper.is_a?(String)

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

        if site.call.name == :respond_to
          # Today's reading treats every nearby `respond_to` as a render
          # of every page, because an arm can fall through to a template.
          # The switch lets a settled block whose every arm performs
          # without a template count as no render of any page.
          return false if ViewVariables.render_callers? &&
                          ViewVariables.no_template_respond?(site.call, ->(name) { @code.defines?(name) })

          return true
        end

        case target.kind
        when :action then target.name == action
        when :default then true
        when :unknown
          # A helper `render` the text does not name is a render of this
          # page only when a caller passes this template's name. Until
          # that allowlist settles the callers, the unknown target is a
          # render of every nearby page.
          resolved = helper_targets(site)
          return true unless resolved

          resolved.any? { |each| page_target?(each, full, action) }
        else false
        end
      end

      # The targets a helper `render` the text does not name becomes,
      # one per caller, an empty list when no call and no reachable
      # send or method can run the helper, or nil when the switch is
      # off or the callers and their arguments are not all settled.
      # @rbs site: Site
      #: (Site) -> Array[Target]?
      def helper_targets(site)
        return nil unless ViewVariables.helper_renders?
        return nil unless site.call.name == :render && site.target.kind == :unknown

        found = helper_host(site) or return nil
        method, node = found
        return nil unless forwarded_render?(node, site.call)
        return nil unless unique_helper?(method, site)
        return nil if @facts.templates.any? { _1.code.nil? }
        # helper_callers sees a call only when the call's name is the
        # helper. send, public_send, __send__, and method do not carry
        # that name, so a reach through them is not an enumerated caller.
        return nil if helper_opaque_reach?(method)

        callers = helper_callers(method)
        # No call of the name, and no send or method that can reach the
        # helper: the render does not run, so it is no render of this page.
        return [] if callers.empty?
        return nil unless callers.all? { |caller| settled_helper_caller?(caller) }

        targets = callers.map { |caller| caller_target(node, site.call, caller.fetch(:call)) }
        return nil if targets.any? { _1.kind == :unknown || _1.kind == :default }

        targets
      end

      # Whether a resolved helper render of this template has the
      # variable written before every caller that names it. True when
      # that holds, a reason when a caller names it and the write is
      # not shown, and nil when this site is not such a helper render.
      # @rbs site: Site
      # @rbs name: String
      # @rbs owner: String
      # @rbs template: Facts::Template
      # @rbs full: String
      # @rbs action: String
      #: (Site, String, String, Facts::Template, String, String) -> (bool | String | nil)
      def allowed_helper?(site, name, owner, template, full, action)
        targets = helper_targets(site) or return nil
        found = helper_host(site) or return nil
        method, node = found
        callers = helper_callers(method)
        callers.zip(targets).each do |caller, target|
          next unless target && page_target?(target, full, action)

          reason = helper_caller_written?(caller, name, owner, template)
          return reason if reason
        end
        true
      end

      # The helper method and its def, when the site sits in a module
      # the texts hold.
      # @rbs site: Site
      #: (Site) -> [Symbol, Prism::DefNode]?
      def helper_host(site)
        node = site.def_node or return nil
        owner = site.owner or return nil
        return nil unless @code.modules.key?(owner)

        found = @code.modules[owner]&.defs&.[](node.name) or return nil
        return nil unless found.path == site.path && found.node.location.start_offset == node.location.start_offset

        [node.name, node]
      end

      # Whether this is the only def of the name in the texts.
      # @rbs method: Symbol
      # @rbs site: Site
      #: (Symbol, Site) -> bool
      def unique_helper?(method, site)
        modules = @code.modules.values.count { _1.defs.key?(method) }
        classes = @code.classes.values.count { _1.defs.key?(method) }
        modules == 1 && classes.zero? && helper_host(site)&.first == method
      end

      # Whether the helper passes its parameters to `render` as the
      # caller passed them: `render(*args)` of a rest parameter,
      # `render(name)` of a parameter, or `render` with `template:` or
      # `action:` of a parameter.
      # @rbs node: Prism::DefNode
      # @rbs call: Prism::CallNode
      #: (Prism::DefNode, Prism::CallNode) -> bool
      def forwarded_render?(node, call)
        arguments = call.arguments&.arguments || []
        return false unless arguments.size == 1

        first = arguments.fetch(0)
        names = helper_param_names(node)
        rest = helper_rest_name(node)
        if first.is_a?(Prism::SplatNode)
          read = first.expression
          return read.is_a?(Prism::LocalVariableReadNode) && rest == read.name
        end
        if first.is_a?(Prism::LocalVariableReadNode)
          return names.include?(first.name)
        end
        return false unless first.is_a?(Prism::KeywordHashNode) || first.is_a?(Prism::HashNode)

        keys = first.elements
        return false unless keys.size == 1

        assoc = keys.first
        return false unless assoc.is_a?(Prism::AssocNode) && assoc.key.is_a?(Prism::SymbolNode)
        return false unless %w[template action].include?(assoc.key.unescaped)

        value = assoc.value
        value.is_a?(Prism::LocalVariableReadNode) && names.include?(value.name)
      end

      # @rbs node: Prism::DefNode
      #: (Prism::DefNode) -> Array[Symbol]
      def helper_param_names(node)
        params = node.parameters
        return [] unless params.is_a?(Prism::ParametersNode)

        names = [] #: Array[Symbol]
        [*params.requireds, *params.optionals, *params.posts].each do |param|
          case param
          when Prism::RequiredParameterNode, Prism::OptionalParameterNode
            names << param.name
          end
        end
        names
      end

      # @rbs node: Prism::DefNode
      #: (Prism::DefNode) -> Symbol?
      def helper_rest_name(node)
        params = node.parameters
        return nil unless params.is_a?(Prism::ParametersNode)

        rest = params.rest
        rest.name if rest.is_a?(Prism::RestParameterNode)
      end

      # Every call of the helper in the texts and in the templates.
      # @rbs method: Symbol
      #: (Symbol) -> Array[{ path: String, def_node: Prism::DefNode?, call: Prism::CallNode, owner: String?, module: bool }]
      def helper_callers(method)
        from_texts = @texts.sort.flat_map { |path, text| calls_in(path, Prism.parse(text).value, nil, nil, false, method) }
        from_templates = @templates.sort_by(&:path).flat_map do |template|
          calls_in(template.path, Prism.parse(template.code.to_s).value, nil, nil, false, method)
        end
        from_texts + from_templates
      end

      # Whether the call is one this decision can read: on self, with
      # no splat, in a template or in a def the texts hold.
      # @rbs caller: { path: String, def_node: Prism::DefNode?, call: Prism::CallNode, owner: String?, module: bool }
      #: ({ path: String, def_node: Prism::DefNode?, call: Prism::CallNode, owner: String?, module: bool }) -> bool
      def settled_helper_caller?(caller)
        call = caller.fetch(:call)
        return false unless call.receiver.nil? || call.receiver.is_a?(Prism::SelfNode)

        arguments = call.arguments&.arguments || []
        return false if arguments.any? { _1.is_a?(Prism::SplatNode) || _1.is_a?(Prism::ForwardingArgumentsNode) }

        path = caller.fetch(:path)
        return true if @by_path.key?(path)

        node = caller.fetch(:def_node) or return false
        owner = caller.fetch(:owner) or return false
        if caller.fetch(:module)
          found = @code.modules[owner]&.defs&.[](node.name)
        else
          found = @code.classes[owner]&.defs&.[](node.name)
        end
        !found.nil? && found.path == path && found.node.location.start_offset == node.location.start_offset
      end

      # The target the helper `render` has for this caller.
      # @rbs node: Prism::DefNode
      # @rbs render: Prism::CallNode
      # @rbs caller: Prism::CallNode
      #: (Prism::DefNode, Prism::CallNode, Prism::CallNode) -> Target
      def caller_target(node, render, caller)
        arguments = render.arguments&.arguments || []
        first = arguments.fetch(0)
        passed = caller.arguments&.arguments || []
        if first.is_a?(Prism::SplatNode)
          return ViewVariables.target_of(passed)
        end

        ViewVariables.target_of(passed.first(1))
      end

      # Whether a target names this page.
      # @rbs target: Target
      # @rbs full: String
      # @rbs action: String
      #: (Target, String, String) -> bool
      def page_target?(target, full, action)
        case target.kind
        when :template then target.name == full
        when :action then target.name == action
        when :default, :unknown then true
        else false
        end
      end

      # Why a caller that names this template can render it before a
      # write, or nil when the write is shown first.
      # @rbs caller: { path: String, def_node: Prism::DefNode?, call: Prism::CallNode, owner: String?, module: bool }
      # @rbs name: String
      # @rbs owner: String
      # @rbs template: Facts::Template
      #: ({ path: String, def_node: Prism::DefNode?, call: Prism::CallNode, owner: String?, module: bool }, String, String, Facts::Template) -> String?
      def helper_caller_written?(caller, name, owner, template)
        path = caller.fetch(:path)
        call = caller.fetch(:call)
        place = "#{path}:#{call.location.start_line}"
        if (calling = @by_path[path])
          # The helper runs while that template runs. The same page is
          # already held to a write before its own action renders it.
          return nil if calling.path == template.path

          found, = safe(calling, name)
          return "#{place} renders #{template.path} outside an action of #{owner.delete_prefix("::")}" unless found

          return nil
        end

        node = caller.fetch(:def_node)
        host_owner = caller.fetch(:owner)
        return "#{place} renders #{template.path} outside an action of #{owner.delete_prefix("::")}" unless node && host_owner
        return "#{place} renders #{template.path} outside an action of #{owner.delete_prefix("::")}" if caller.fetch(:module)
        return "#{place} renders #{template.path} outside an action of #{owner.delete_prefix("::")}" unless family(owner).include?(host_owner)

        # The family is read from the texts, and a class of that family
        # need not be a controller the facts hold, so the lookup can miss.
        return "#{place} renders #{template.path} outside an action of #{owner.delete_prefix("::")}" unless @controllers.key?(host_owner)

        host = @controllers.fetch(host_owner)
        return "#{place} renders #{template.path} outside an action of #{owner.delete_prefix("::")}" unless host.actions.include?(node.name.to_s)

        written = probed_written?(host, node.name.to_s, node, call, entered?(host, node.name.to_s, name), name)
        return nil if written

        "#{place} renders before #{host.name.delete_prefix("::")}##{node.name} writes #{name}"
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

      # Whether a named-template render outside an action is one the
      # switch can type: every call of the name anywhere in the texts
      # is a call in a def of a class in the chain, that def is an
      # action or an unconditional symbol callback, and Assigned's
      # flow shows the variable written before that call, or before
      # the render when Rails itself calls the method as a callback.
      # A call in a class-body block, a module def, a lambda, or
      # another class stays untyped with today's reason.
      # @rbs site: Site
      # @rbs name: String
      # @rbs owner: String
      # @rbs full: String
      # @rbs action: String
      #: (Site, String, String, String, String) -> bool
      def allowed_outside?(site, name, owner, full, action)
        return false unless ViewVariables.render_callers?
        return false unless named_render_of?(site, full, action)

        host = host_method(site) or return false
        klass, method, found = host
        return false if method == :initialize
        # An action of a descendant is still an action, but of a class
        # that does not own the template; that shape stays untyped.
        return false if family_action?(method, found)
        # A subclass that defines the same name can take the call, and
        # that body is another site.
        return false if family(klass).any? { |other| other != klass && @code.classes[other]&.defs&.key?(method) }

        callers = callers_of(method)
        callbacks = callback_hosts(method)
        return false if callers.empty? && callbacks.empty?
        return false if opaque_reach?(method)
        return false unless symbols_accounted?(method)
        # A public method that is no callback can be an action Rails
        # routes, or a call from outside the texts.
        return false if found.visibility == :public && callbacks.empty?
        # Every call of the name has to sit in a def of a class in the
        # chain. A class-body block, a module def, a lambda, or another
        # class can run before the write.
        return false unless callers.all? { |caller| enumerated_caller?(caller, klass) }

        return false unless callbacks.all? { |controller, callback| callback_render_written?(controller, callback, found, site, name) }
        callers.all? { |caller| caller_written?(caller, name) }
      end

      # Whether the site is a `render` of this template by its bare or
      # full name.
      # @rbs site: Site
      # @rbs full: String
      # @rbs action: String
      #: (Site, String, String) -> bool
      def named_render_of?(site, full, action)
        return false unless site.call.name == :render

        target = site.target
        (target.kind == :action && target.name == action) || (target.kind == :template && target.name == full)
      end

      # The class, name, and def the site is written in, when the texts
      # hold that def as an instance method.
      # @rbs site: Site
      #: (Site) -> [String, Symbol, Assigned::Def]?
      def host_method(site)
        node = site.def_node or return nil
        owner = site.owner or return nil
        found = @code.classes[owner]&.defs&.[](node.name) or return nil
        return nil unless found.path == site.path && found.node.location.start_offset == node.location.start_offset

        [owner, node.name, found]
      end

      # Whether a family controller runs this def as an action.
      # @rbs method: Symbol
      # @rbs found: Assigned::Def
      #: (Symbol, Assigned::Def) -> bool
      def family_action?(method, found)
        place = Facts::Place.new(path: found.path, line: found.node.location.start_line)
        @controllers.each_value.any? do |controller|
          controller.actions.include?(method.to_s) && controller.defined[method.to_s] == place
        end
      end

      # Every call of the name in the texts, with the class or module
      # and the instance def that hold it when the text shows those.
      # @rbs method: Symbol
      #: (Symbol) -> Array[{ path: String, def_node: Prism::DefNode?, call: Prism::CallNode, owner: String?, module: bool }]
      def callers_of(method)
        @texts.sort.flat_map { |path, text| calls_in(path, Prism.parse(text).value, nil, nil, false, method) }
      end

      # Walk a tree for calls of the name, keeping the instance def and
      # whether that def sits in a module.
      # @rbs path: String
      # @rbs node: Prism::Node
      # @rbs owner: String?
      # @rbs def_node: Prism::DefNode?
      # @rbs in_module: bool
      # @rbs method: Symbol
      # @rbs nesting: Array[String]
      #: (String, Prism::Node, String?, Prism::DefNode?, bool, Symbol, ?Array[String]) -> Array[{ path: String, def_node: Prism::DefNode?, call: Prism::CallNode, owner: String?, module: bool }]
      def calls_in(path, node, owner, def_node, in_module, method, nesting = [])
        case node
        when Prism::ClassNode
          written = node.constant_path.slice
          name = written.start_with?("::") ? written : "#{nesting.last}::#{written}"
          return node.compact_child_nodes.flat_map { calls_in(path, _1, name, nil, false, method, [*nesting, name]) }
        when Prism::ModuleNode
          written = node.constant_path.slice
          name = written.start_with?("::") ? written : "#{nesting.last}::#{written}"
          return node.compact_child_nodes.flat_map { calls_in(path, _1, name, nil, true, method, [*nesting, name]) }
        when Prism::DefNode
          inner = node.receiver ? nil : node
          return node.compact_child_nodes.flat_map { calls_in(path, _1, owner, inner, in_module, method, nesting) }
        when Prism::CallNode
          found = [] #: Array[{ path: String, def_node: Prism::DefNode?, call: Prism::CallNode, owner: String?, module: bool }]
          found << { path:, def_node:, call: node, owner:, module: in_module } if node.name == method
          return found + node.compact_child_nodes.flat_map { calls_in(path, _1, owner, def_node, in_module, method, nesting) }
        end
        node.compact_child_nodes.flat_map { calls_in(path, _1, owner, def_node, in_module, method, nesting) }
      end

      # Whether the call is on self, in an instance def of a class in
      # the chain.
      # @rbs caller: { path: String, def_node: Prism::DefNode?, call: Prism::CallNode, owner: String?, module: bool }
      # @rbs klass: String
      #: ({ path: String, def_node: Prism::DefNode?, call: Prism::CallNode, owner: String?, module: bool }, String) -> bool
      def enumerated_caller?(caller, klass)
        return false if caller.fetch(:module)
        node = caller.fetch(:def_node) or return false
        owner = caller.fetch(:owner) or return false
        return false unless family(klass).include?(owner)

        call = caller.fetch(:call)
        return false unless call.receiver.nil? || call.receiver.is_a?(Prism::SelfNode)

        found = @code.classes[owner]&.defs&.[](node.name)
        !found.nil? && found.path == caller.fetch(:path) && found.node.location.start_offset == node.location.start_offset
      end

      # Controllers whose callbacks name the method, with that callback.
      # @rbs method: Symbol
      #: (Symbol) -> Array[[Facts::Controller, Facts::ActionCallback]]
      def callback_hosts(method)
        @controllers.each_value.flat_map do |controller|
          controller.callbacks.filter_map do |callback|
            [controller, callback] if callback.method == method.to_s
          end
        end
      end

      # Whether a send, a method object, or a call of the name outside
      # the class family can reach the method.
      # @rbs method: Symbol
      #: (Symbol) -> bool
      def opaque_reach?(method)
        @texts.each_value.any? { |text| opaque_in?(text, method) }
      end

      # Whether a controller, a helper, or a template can reach the
      # helper through send, public_send, __send__, or method on self
      # or with no receiver. A send on a receiver that cannot be the
      # view is no call of the helper. A send whose name is not a
      # literal can name the helper too.
      # @rbs method: Symbol
      #: (Symbol) -> bool
      def helper_opaque_reach?(method)
        @texts.any? { |path, text| helper_view_path?(path) && opaque_in?(text, method, view_send: true) } ||
          @templates.any? { |template| opaque_in?(template.code.to_s, method, view_send: true) }
      end

      # Whether this path is a controller or a helper, whose self in a
      # view or an action can be the view that calls the helper.
      # @rbs path: String
      #: (String) -> bool
      def helper_view_path?(path)
        path.start_with?("app/controllers/", "app/helpers/")
      end

      # Whether this text can reach the method through send,
      # public_send, __send__, or method. view_send counts only a send
      # on self or with no receiver, which is the send that can be a
      # call of a helper on the view.
      # @rbs text: String
      # @rbs method: Symbol
      # @rbs view_send: bool
      #: (String, Symbol, ?view_send: bool) -> bool
      def opaque_in?(text, method, view_send: false)
        pending = [Prism.parse(text).value] #: Array[Prism::Node]
        until pending.empty?
          child = pending.pop or break
          pending.concat(child.compact_child_nodes)
          next unless child.is_a?(Prism::CallNode)
          next if view_send && !(child.receiver.nil? || child.receiver.is_a?(Prism::SelfNode))

          if ClosedWorld::SENDS.include?(child.name) || ClosedWorld::METHOD_OBJECTS.include?(child.name)
            first = child.arguments&.arguments&.first
            return true unless first.is_a?(Prism::SymbolNode) || first.is_a?(Prism::StringNode)
            return true if first.unescaped == method.to_s
          end
        end
        false
      end

      # Whether every symbol of the name is a visibility or callback
      # macro argument: any other symbol can hand the name to Rails or
      # to `send`.
      # @rbs method: Symbol
      #: (Symbol) -> bool
      def symbols_accounted?(method)
        named = 0
        argued = 0
        @texts.each_value do |text|
          pending = [Prism.parse(text).value] #: Array[Prism::Node]
          until pending.empty?
            child = pending.pop or break
            named += 1 if child.is_a?(Prism::SymbolNode) && child.unescaped == method.to_s
            if child.is_a?(Prism::CallNode) && (CALLBACK_MACROS.include?(child.name) || VISIBILITY.include?(child.name))
              child.arguments&.arguments&.each do |argument|
                argued += 1 if argument.is_a?(Prism::SymbolNode) && argument.unescaped == method.to_s
              end
            end
            pending.concat(child.compact_child_nodes)
          end
        end
        named == argued
      end

      # Whether the call sits in an action or a callback, and Assigned's
      # flow shows the variable written before it on every path.
      # @rbs caller: { path: String, def_node: Prism::DefNode?, call: Prism::CallNode, owner: String?, module: bool }
      # @rbs name: String
      #: ({ path: String, def_node: Prism::DefNode?, call: Prism::CallNode, owner: String?, module: bool }, String) -> bool
      def caller_written?(caller, name)
        node = caller.fetch(:def_node) or return false
        host = family_controllers.find do |controller|
          controller.defined[node.name.to_s] == Facts::Place.new(path: caller.fetch(:path), line: node.location.start_line)
        end
        return false unless host

        method = node.name
        if host.actions.include?(method.to_s)
          return probed_written?(host, method.to_s, node, caller.fetch(:call), entered?(host, method.to_s, name), name)
        end

        callbacks = host.callbacks.select { _1.method == method.to_s }
        return false if callbacks.empty? || callbacks.any?(&:conditional)

        host.actions.all? do |each|
          next true unless callbacks.any? { |callback| callback_applies?(callback, each) }

          start = written_before_callback?(host, method.to_s, each, name)
          probed_written?(host, method.to_s, node, caller.fetch(:call), start, name)
        end
      end

      # Whether a callback that holds the render writes the variable
      # before that render, for every action the callback runs for.
      # @rbs controller: Facts::Controller
      # @rbs callback: Facts::ActionCallback
      # @rbs found: Assigned::Def
      # @rbs site: Site
      # @rbs name: String
      #: (Facts::Controller, Facts::ActionCallback, Assigned::Def, Site, String) -> bool
      def callback_render_written?(controller, callback, found, site, name)
        return false if callback.conditional
        method = callback.method or return false

        controller.actions.all? do |each|
          next true unless callback_applies?(callback, each)

          start = written_before_callback?(controller, method, each, name)
          probed_written?(controller, method, found.node, site.call, start, name)
        end
      end

      # @rbs callback: Facts::ActionCallback
      # @rbs action: String
      #: (Facts::ActionCallback, String) -> bool
      def callback_applies?(callback, action)
        return false if (only = callback.only) && !only.include?(action)
        return false if callback.except.include?(action)

        true
      end

      # Whether initialize or an earlier unconditional callback has
      # written the variable before this callback runs.
      # @rbs controller: Facts::Controller
      # @rbs method: String
      # @rbs action: String
      # @rbs name: String
      #: (Facts::Controller, String, String, String) -> bool
      def written_before_callback?(controller, method, action, name)
        verdict = Assigned::Verdict.new(@code, @facts.controllers, controller.name, name.to_sym)
        constructor = @code.find(controller.name, :initialize)
        if constructor
          flow = Assigned::Flow.new(verdict, controller.name, name.to_sym, halts: false)
          return true if flow.run(constructor.last.node.body, false).equal?(true) && !flow.early_return
        end
        # Stop at this callback: a later one has not run yet. take_while
        # keeps the value of the walk an Array, which a bare break would not.
        controller.callbacks.take_while { |callback| callback.method != method }.each do |callback|
          called = callback.method
          next unless called && !callback.conditional && callback_applies?(callback, action)

          return true if verdict.writes?(controller.name, called.to_sym, true)
        end
        false
      end

      # Whether Assigned's flow of the def finds the variable written at
      # the call.
      # @rbs controller: Facts::Controller
      # @rbs action: String
      # @rbs node: Prism::DefNode
      # @rbs call: Prism::CallNode
      # @rbs start: bool
      # @rbs name: String
      #: (Facts::Controller, String, Prism::DefNode, Prism::CallNode, bool, String) -> bool
      def probed_written?(controller, action, node, call, start, name)
        verdict = Assigned::Verdict.new(@code, @facts.controllers, controller.name, name.to_sym)
        flow = Assigned::Flow.new(verdict, controller.name, name.to_sym, halts: true, probes: Set[call.location.start_offset])
        flow.run(node.body, start)
        flow.probed[call.location.start_offset].equal?(true)
      end

      #: () -> Array[Facts::Controller]
      def family_controllers
        @controllers.values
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
