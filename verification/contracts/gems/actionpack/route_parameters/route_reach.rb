# frozen_string_literal: true

# Which reads of `params[:key]` in the application's controllers only run
# in a request whose route gives that key as a required path segment. A
# read stands for every route that reaches its method: as an action,
# through a filter, a helper method, a name in a class body, a hook that a
# library calls by name, a name that a view calls on its controller, or a
# call on self from a method that one of those reaches.
#
# Boundary: this file reads the text of the application's files with
# Prism and the facts that the conformance saw in the booted application.
# It boots nothing and writes no signature.

require "prism"

module Contracts
  module RouteReach
    # The calls on params, or on the parameters of the request, that change
    # what a later read finds.
    WRITERS = %i[[]= merge! delete reverse_merge! deep_merge! update replace clear delete_if keep_if select! reject!
      transform_values! transform_keys! deep_transform_keys! extract! slice! except! compact! compact_blank! store
      params= path_parameters= parameters=].freeze
    REQUEST = %i[params parameters path_parameters request_parameters query_parameters].freeze
    # A call that runs a method whose name the text does not give.
    SENDS = %i[send public_send __send__].freeze
    DISPATCH = %i[process process_action dispatch instance_exec instance_eval class_exec class_eval].freeze
    FILTER = /\A(?:prepend_|append_|skip_)?(?:before|after|around)_action\z/
    # Calls in a class body whose symbols name actions, not methods to run.
    ACTION_NAMES = %i[caches_page caches_action].freeze

    # What each class and module of the controllers' files holds, by its
    # full name: its methods and the names each calls, its reads and writes
    # of params, its filters, and the names its body hands to Rails.
    def self.summary(files)
      classes = {}
      modules = {}
      files.sort.each do |path, text|
        walk(Prism.parse(text).value, [], path, classes, modules)
      end
      { "classes" => classes, "modules" => modules }
    end

    def self.walk(node, nesting, path, classes, modules)
      case node
      when Prism::ClassNode
        name = [*nesting, node.constant_path.slice.delete_prefix("::")].join("::")
        entry = classes[name] ||= { "paths" => [], "methods" => {}, "reads" => [], "writes" => [], "filters" => [],
          "names" => [], "dynamic" => false }
        entry["paths"] |= [path]
        read_class(node, entry)
        inner(node.body, [*nesting, node.constant_path.slice.delete_prefix("::")], path, classes, modules)
      when Prism::ModuleNode
        name = [*nesting, node.constant_path.slice.delete_prefix("::")].join("::")
        entry = modules[name] ||= { "paths" => [], "names" => [], "writes" => [], "dynamic" => false }
        entry["paths"] |= [path]
        (node.body&.body || []).each do |statement|
          next if statement.is_a?(Prism::ClassNode) || statement.is_a?(Prism::ModuleNode)
          entry["names"] |= names_in(statement)
          entry["writes"] |= writes_in(statement)
          entry["dynamic"] ||= dynamic?(statement)
        end
        inner(node.body, [*nesting, node.constant_path.slice.delete_prefix("::")], path, classes, modules)
      else
        node.compact_child_nodes.each { walk(_1, nesting, path, classes, modules) }
      end
    end

    def self.inner(body, nesting, path, classes, modules)
      (body&.body || []).each do |statement|
        walk(statement, nesting, path, classes, modules) if statement.is_a?(Prism::ClassNode) || statement.is_a?(Prism::ModuleNode)
      end
    end

    def self.read_class(node, entry)
      private = false
      (node.body&.body || []).each do |statement|
        case statement
        when Prism::DefNode
          # A method of the class's singleton runs outside a request's
          # instance, so its reads are of no controller's params.
          next if statement.receiver
          name = statement.name.to_s
          method = entry["methods"][name] ||= { "calls" => [], "line" => statement.location.start_line, "private" => private }
          method["calls"] |= names_in(statement.body)
          entry["writes"] |= writes_in(statement.body)
          entry["dynamic"] ||= dynamic?(statement.body)
          reads(statement.body).each { entry["reads"] << { "method" => name, "key" => _1, "line" => _2 } }
        when Prism::CallNode
          if %i[private protected].include?(statement.name) && !statement.receiver && !statement.arguments
            private = true
          elsif statement.name == :public && !statement.receiver && !statement.arguments
            private = false
          elsif !statement.receiver && statement.name.match?(FILTER)
            filter(statement, entry)
          else
            entry["names"] |= body_names(statement)
          end
          entry["writes"] |= writes_in(statement)
          entry["dynamic"] ||= dynamic?(statement)
        else
          entry["names"] |= names_in(statement)
          entry["writes"] |= writes_in(statement)
          entry["dynamic"] ||= dynamic?(statement)
        end
      end
    end

    # A filter runs the methods it names, and the calls of its block, for
    # the actions its only: and except: leave; its other options, such as
    # if:, run for every action. A skip_ filter runs nothing, but what it
    # names may still run, so its names count as any filter's.
    def self.filter(call, entry)
      arguments = call.arguments&.arguments || []
      options = arguments.grep(Prism::KeywordHashNode).flat_map(&:elements).grep(Prism::AssocNode)
      by_key = options.select { _1.key.is_a?(Prism::SymbolNode) }.to_h { [_1.key.unescaped, _1.value] }
      only = actions(by_key["only"])
      except = actions(by_key["except"])
      # An only: or except: that is no literal list of names leaves the
      # filter on every action.
      only = nil if by_key.key?("only") && only.nil?
      except = [] if by_key.key?("except") && except.nil?
      run = arguments.reject { _1.is_a?(Prism::KeywordHashNode) }.flat_map { names_in(_1) }
      run |= names_in(call.block&.body) if call.block.is_a?(Prism::BlockNode)
      run.each { entry["filters"] << [_1, only, except] }
      by_key.except("only", "except").each_value { entry["names"] |= names_in(_1) }
    end

    def self.actions(node)
      items = node.is_a?(Prism::ArrayNode) ? node.elements : [node].compact
      names = items.map { _1.respond_to?(:unescaped) ? _1.unescaped : nil }
      names.compact.size == names.size && names.any? ? names : nil
    end

    # The names a call in a class body may run for any action.
    def self.body_names(call)
      names = []
      stack = call.compact_child_nodes.dup
      action_names = ACTION_NAMES.include?(call.name)
      while (node = stack.pop)
        next if node.is_a?(Prism::AssocNode) && node.key.is_a?(Prism::SymbolNode) && %w[only except].include?(node.key.unescaped)
        names << node.unescaped if node.is_a?(Prism::SymbolNode) && !action_names
        names << node.unescaped if node.is_a?(Prism::StringNode) && !action_names && node.unescaped.match?(/\A[a-z_]\w*[?!]?\z/)
        names << node.name.to_s if self_call?(node)
        stack.concat(node.compact_child_nodes)
      end
      names.uniq
    end

    # The names of the methods a node may call on self: each call with no
    # receiver or self as receiver, and each symbol, which `method(:name)`,
    # `send(:name)`, or a callback option may turn into a call.
    def self.names_in(node)
      return [] unless node
      names = []
      stack = [[node, false]]
      while (pair = stack.pop)
        current, quiet = pair
        names << current.name.to_s if self_call?(current)
        names << current.unescaped if current.is_a?(Prism::SymbolNode) && !quiet
        quiet = naming?(current) if current.is_a?(Prism::CallNode)
        # A key of a hash names no method: `redirect_to(show: 1)`.
        children = current.compact_child_nodes
        children -= [current.key] if current.is_a?(Prism::AssocNode) && current.key.is_a?(Prism::SymbolNode)
        stack.concat(children.map { [_1, quiet] })
      end
      names.uniq
    end

    # Calls whose symbols name a template, a status, a route, or a key of
    # params, and run no method: `render :show`, `head :ok`,
    # `redirect_to action: :index`, `params[:show]`. The calls in their
    # arguments still run.
    NAMING = %i[render render_to_string head redirect_to redirect_back respond_with url_for].freeze

    def self.naming?(call) = NAMING.include?(call.name) || call.name.end_with?("_path", "_url") ||
      (call.name == :[] && params_call?(call.receiver))

    def self.self_call?(node)
      node.is_a?(Prism::CallNode) && (node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode))
    end

    def self.params_call?(node)
      node.is_a?(Prism::CallNode) && node.name == :params && (node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode)) &&
        !node.arguments && !node.block
    end

    def self.literal(node)
      node.unescaped if node.is_a?(Prism::SymbolNode) || node.is_a?(Prism::StringNode)
    end

    # Each read of params[key] under a node, with its key (nil where the key
    # is no literal) and its line.
    def self.reads(node)
      found = []
      stack = [node].compact
      while (current = stack.pop)
        if current.is_a?(Prism::CallNode) && current.name == :[] && params_call?(current.receiver)
          arguments = current.arguments&.arguments || []
          key = arguments.one? ? literal(arguments.first) : nil
          found << [key, current.location.start_line]
        end
        stack.concat(current.compact_child_nodes)
      end
      found.sort_by(&:last)
    end

    # The keys a node writes on params, or "*" for a write of any key: an
    # assignment to params or to the request's parameters, and a call that
    # changes them.
    def self.writes_in(node)
      written = []
      stack = [node].compact
      while (current = stack.pop)
        if current.is_a?(Prism::CallNode)
          if current.name == :[]= && params_call?(current.receiver)
            key = literal(current.arguments&.arguments&.first)
            written << (key || "*")
          elsif current.name == :params= && (current.receiver.nil? || current.receiver.is_a?(Prism::SelfNode))
            written << "*"
          elsif WRITERS.include?(current.name) && (params_call?(current.receiver) || request_parameters?(current.receiver))
            written << "*"
          end
        end
        stack.concat(current.compact_child_nodes)
      end
      written.uniq
    end

    def self.request_parameters?(node)
      node.is_a?(Prism::CallNode) && REQUEST.include?(node.name) && node.receiver.is_a?(Prism::CallNode) &&
        node.receiver.name == :request
    end

    # Whether a node calls a method whose name its text does not give.
    def self.dynamic?(node)
      stack = [node].compact
      while (current = stack.pop)
        # A send on another object runs that object's method, not one of
        # the controller's.
        if self_call?(current)
          return true if DISPATCH.include?(current.name)
          if SENDS.include?(current.name) || current.name == :method
            first = current.arguments&.arguments&.first
            return true unless first.is_a?(Prism::SymbolNode) || first.is_a?(Prism::StringNode)
          end
        end
        stack.concat(current.compact_child_nodes)
      end
      false
    end

    # The names that a view or a helper calls on its controller, and
    # whether one calls one whose name its text does not give.
    def self.controller_calls(texts)
      names = []
      dynamic = false
      texts.each_value do |text|
        text.scan(/\bcontroller\s*\.\s*([a-z_]\w*[?!]?)/) { names << _1.first }
        dynamic ||= text.match?(/\bcontroller\s*\.\s*(?:send|public_send|__send__|method|instance_exec|instance_eval)\b/)
      end
      { "names" => names.uniq.sort, "dynamic" => dynamic }
    end

    # The reads of each class with the reason each one does not hold, nil
    # where it holds, and the routes that reach it. `observed` is what the
    # conformance saw: the routes, each dispatched class with the classes
    # and modules of the application among its ancestors, the hooks, and
    # the key params wrapping writes.
    def self.held(summary, observed, views)
      classes = summary.fetch("classes")
      modules = summary.fetch("modules")
      dispatched = observed.fetch("classes")
      routes = observed.fetch("routes")
      hooks = observed.fetch("hooks")
      chain = ->(klass) { dispatched.fetch(klass).fetch("ancestors") }
      defines = ->(klass, name) { chain.(klass).find { classes.dig(_1, "methods", name) } }
      routed = Hash.new { |hash, key| hash[key] = [] }
      routes.each { routed[_1.fetch("class")] |= [_1.fetch("action")] }
      reach = Hash.new { |hash, key| hash[key] = [] }
      grown = false
      add = lambda do |owner, name, reachers|
        key = [owner, name]
        before = reach[key].size
        reach[key] |= reachers
        grown ||= reach[key].size != before
      end
      # What every action of a dispatched class may run, besides the action
      # itself: the names a body, a module, a hook, or a view hands on.
      dispatched.each do |klass, facts|
        actions = routed[klass].map { [klass, _1] }
        names = views.fetch("names").dup
        chain.(klass).each do |owner|
          entry = classes[owner]
          names |= entry["names"] if entry
          names |= hooks.fetch(owner, [])
        end
        facts.fetch("modules").each { names |= modules.dig(_1, "names") || [] }
        names.each do |name|
          owner = defines.(klass, name)
          add.(owner, name, actions) if owner
        end
        routed[klass].each do |action|
          owner = defines.(klass, action)
          if owner
            add.(owner, action, [[klass, action]])
          else
            # An action the class does not define runs action_missing or
            # method_missing where the application defines one.
            %w[action_missing method_missing].each do |name|
              found = defines.(klass, name)
              add.(found, name, [[klass, action]]) if found
            end
          end
        end
        chain.(klass).each do |owner|
          (classes.dig(owner, "filters") || []).each do |name, only, except|
            ran = routed[klass].select { |action| (only.nil? || only.include?(action)) && (except.nil? || !except.include?(action)) }
            found = defines.(klass, name)
            add.(found, name, ran.map { [klass, _1] }) if found
          end
        end
      end
      loop do
        grown = false
        reach.keys.each do |(owner, name)|
          callees = classes.dig(owner, "methods", name, "calls") || []
          reach[[owner, name]].group_by(&:first).each do |klass, reachers|
            callees.each do |callee|
              found = defines.(klass, callee)
              add.(found, callee, reachers) if found
            end
          end
        end
        break unless grown
      end
      by_action = routes.group_by { [_1.fetch("class"), _1.fetch("action")] }
      everywhere = everywhere(observed, views)
      classes.each_with_object({}) do |(owner, entry), result|
        next if entry.fetch("reads").empty?
        result[owner] = entry.fetch("reads").map do |read|
          key = read.fetch("key")
          reachers = reach[[owner, read.fetch("method")]].sort
          met = reachers.flat_map { by_action.fetch(_1, []) }
          # What keeps the read wide whatever its routes give, apart from
          # what its routes give.
          block = everywhere || (key.nil? ? "the key is no literal" : blocked(reachers, key, dispatched, classes, modules))
          missing = met.find { !_1.fetch("required").include?(key) }
          reason = block ||
            if reachers.empty? then "no route reaches #{read.fetch('method')}"
            elsif missing then "#{missing.fetch('class')}##{missing.fetch('action')} has a route with no :#{key} segment"
            end
          read.merge("reason" => reason, "cleared" => block.nil?, "routes" => met.map { _1.fetch("required") }.uniq.sort)
        end
      end
    end

    # The reason no read holds in this application, or nil.
    def self.everywhere(observed, views)
      if observed.fetch("dynamic") then "a route takes its controller or its action from the path"
      elsif observed.fetch("blocks").positive? then "a route runs a block or a Rack application that may run a controller"
      elsif views.fetch("dynamic") then "a view calls its controller by a name its text does not give"
      end
    end

    # The reason a read in a method that these actions reach does not hold
    # whatever the routes, or nil: something on the way writes params, runs
    # a name it does not give, or wraps the key.
    def self.blocked(reachers, key, dispatched, classes, modules)
      reachers.map(&:first).uniq.each do |klass|
        facts = dispatched.fetch(klass)
        return "#{klass} wraps the parameters in :#{key}" if facts["wrapper"] == key
        facts.fetch("ancestors").each do |owner|
          entry = classes[owner] or next
          return "#{owner} writes params" if entry.fetch("writes").include?("*") || entry.fetch("writes").include?(key)
          return "#{owner} calls a method by a name its text does not give" if entry.fetch("dynamic")
        end
        facts.fetch("modules").each do |name|
          entry = modules[name]
          return "#{klass} includes #{name}, which the contract does not read" unless entry
          return "#{name} writes params" if entry.fetch("writes").include?("*") || entry.fetch("writes").include?(key)
          return "#{name} calls a method by a name its text does not give" if entry.fetch("dynamic")
        end
      end
      nil
    end

    # The keys each class's params types, for the classes the contract may
    # write on: a key that every read of it under that params holds. The
    # params of a class is its own where it has typed keys, and the nearest
    # ancestor's otherwise, so a key of a class must hold in each
    # descendant that keeps its params.
    def self.typed(reads, parents, writable)
      own = reads.to_h do |owner, list|
        keys = list.group_by { _1.fetch("key") }.select { |key, found| key && found.all? { _1.fetch("reason").nil? } }.keys.sort
        [owner, writable.include?(owner) ? keys : []]
      end
      ancestors = lambda do |owner|
        found = []
        while (owner = parents[owner])
          found << owner
        end
        found
      end
      keys = own.select { _2.any? }
      loop do
        holder = ->(owner) { [owner, *ancestors.(owner)].find { keys.key?(_1) } }
        narrowed = keys.to_h do |owner, typed|
          kept = typed.select do |key|
            reads.all? { |other, list| holder.(other) != owner || list.none? { _1.fetch("key") == key && _1.fetch("reason") } }
          end
          [owner, kept]
        end.select { _2.any? }
        break if narrowed == keys
        keys = narrowed
      end
      keys
    end

    # The class whose params a read in this class's methods reaches.
    def self.holder(owner, keys, parents)
      while owner
        return owner if keys.key?(owner)
        owner = parents[owner]
      end
    end
  end
end
