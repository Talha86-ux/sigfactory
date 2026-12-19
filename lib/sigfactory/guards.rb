# frozen_string_literal: true
# rbs_inline: enabled

require "prism"
require "set"
require_relative "facts"
require_relative "assigned"
require_relative "guarded"
require_relative "changed_reads"

module Sigfactory
  # A note changes self for a whole controller method. Give it only
  # where the callback or the tests in the method guard every read
  # that uses a value. Keep nil when the code needs to see it.
  #
  # One rule decides a callback, whoever wrote it. A callback that the
  # app's code does not define is the library's, and it guards when the
  # caller says that the library's own def answers the name in the booted
  # app. A callback that the app defines guards when its body is exactly
  # one statement that stops the request unless the reader holds a value:
  # `redirect_to`, `head`, `render`, or `raise`, with `unless <test>`,
  # `unless <reader>`, or `if <reader>.nil?`. Rails stops the chain once a
  # before callback has performed a response, and an exception leaves it
  # anyway. Any other body does not guard, and the reason says why.
  #
  # A private method inherits a guard only at known call sites.
  # The guard ends when the controller can change its stored value.
  #
  # It is pure: the app's Ruby texts, the facts' controllers, and the
  # guards in; the notes and the reasons out. It knows Prism and the
  # facts, and nothing of Steep, files, or Devise's names.
  module Guards
    # A callback that leaves the reader with a value once it lets the
    # request go on. test is the predicate that is true when the reader
    # holds one, type the interface that gives the reader without nil,
    # clears the methods that can change the reader's value, kept the
    # variable the reader keeps its value in, and library whether the
    # library's own def answers the callback's name in the booted app.
    # owner is the library's module that defines the reader and the test.
    Guard = Data.define(
      :callback, #: String
      :reader, #: String
      :test, #: String
      :type, #: String
      :clears, #: Array[String]
      :kept, #: String?
      :library, #: bool
      :owner #: String
    )

    # A note for the checker: at the end of a line of a def, the type of
    # self there.
    Note = Data.define(
      :path, #: String
      :line, #: Integer
      :owner, #: String
      :type #: String
    )

    # Why a callback of the app's that a controller runs does not guard.
    Refusal = Data.define(
      :path, #: String
      :line, #: Integer
      :callback, #: String
      :reason #: String
    )

    # The calls that stop a before callback's request.
    HALTS = %i[redirect_to head render raise].freeze #: Array[Symbol]

    # The classes a controller of the app has to descend from, through
    # the app's own classes, for the library's callback to run its check.
    ROOTS = %w[::ActionController::Base ::ActionController::API].freeze #: Array[String]

    # @rbs files: Hash[String, String]
    # @rbs controllers: Array[Facts::Controller]
    # @rbs guards: Array[Guard]
    # @rbs taken: Hash[String, Set[Integer]]
    #: (Hash[String, String], Array[Facts::Controller], Array[Guard], ?taken: Hash[String, Set[Integer]], ?reads: Array[Refusal]) -> [Array[Note], Array[Refusal]]
    def self.notes(files, controllers, guards, taken: {}, reads: [])
      return [[], []] if guards.empty?

      code = Assigned::Code.new(files)
      Walk.new(code, files, controllers, guards).notes(taken.transform_values(&:dup), reads)
    end

    # Why the body of a callback the app defines does not guard the
    # reader, or nil when it does.
    # @rbs node: Prism::DefNode
    # @rbs guard: Guard
    #: (Prism::DefNode, Guard) -> String?
    def self.refusal(node, guard)
      shape = "a body of one statement, `redirect_to`, `head`, `render`, or `raise` " \
              "with `unless #{guard.test}`, `unless #{guard.reader}`, or `if #{guard.reader}.nil?`"
      body = node.body
      statements = body.is_a?(Prism::StatementsNode) ? body.body : [] #: Array[Prism::Node]
      return "#{guard.callback} has #{statements.size} statements, and only #{shape} shows it stops the request" unless statements.size == 1

      statement = statements.first
      condition, action = case statement
                          when Prism::UnlessNode
                            [statement.else_clause ? nil : unless_holds?(statement.predicate, guard), statement.statements]
                          when Prism::IfNode
                            [statement.subsequent ? nil : if_empty?(statement.predicate, guard), statement.statements]
                          end
      return "#{guard.callback} is no `if` or `unless` with no other branch, and only #{shape} shows it stops the request" if condition.nil?
      return "#{guard.callback} does not test #{guard.reader} as #{shape} does" unless condition

      calls = action&.body || [] #: Array[Prism::Node]
      halt = calls.first if calls.size == 1
      unless halt.is_a?(Prism::CallNode) && halt.receiver.nil? && HALTS.include?(halt.name) && !halt.block.is_a?(Prism::BlockNode)
        return "#{guard.callback} does not stop the request with one call of `redirect_to`, `head`, `render`, or `raise`"
      end

      nil
    end

    # `unless <test>` or `unless <reader>`.
    #: (Prism::Node, Guard) -> bool
    def self.unless_holds?(node, guard) = bare?(node, guard.test) || bare?(node, guard.reader)

    # `if <reader>.nil?`.
    #: (Prism::Node, Guard) -> bool
    def self.if_empty?(node, guard)
      node.is_a?(Prism::CallNode) && node.name == :nil? && node.arguments.nil? && !node.receiver.nil? && bare?(node.receiver, guard.reader)
    end

    # A call on self of the name with no arguments and no block.
    #: (Prism::Node?, String) -> bool
    def self.bare?(node, name)
      node.is_a?(Prism::CallNode) && node.receiver.nil? && node.name.to_s == name && node.arguments.nil? && node.block.nil?
    end

# Calls on self that hand self to the code they run, which may call a
# method of the guard on it.
HANDS_SELF = %i[itself tap then yield_self instance_exec instance_eval method public_method binding].freeze #: Array[Symbol]

# Whether the def lets other code reach the controller and change the
# reader: self as a value (an argument, a written value, an element),
# a call of HANDS_SELF on self, or a call of a name in the guard's
# clears on any receiver, since a local or a block parameter can hold
# the controller. self as the receiver of a call is not a value: a
# call on self is read by the calls on self.
#: (Prism::Node, Guard) -> bool
def self.hands_self?(node, guard)
  pending = [node] #: Array[Prism::Node]
  until pending.empty?
    child = pending.pop or break
    case child
    when Prism::SelfNode then return true
    when Prism::CallNode
      receiver = child.receiver
      on_self = receiver.nil? || receiver.is_a?(Prism::SelfNode)
      return true if on_self && HANDS_SELF.include?(child.name)
      return true if !on_self && guard.clears.include?(child.name.to_s)

      pending.concat(child.compact_child_nodes.reject { _1.equal?(receiver) && on_self })
      next
    end
    pending.concat(child.compact_child_nodes)
  end
  false
end

    # The names a def calls on self, and whether it writes one of the
    # variables.
    #: (Prism::Node) -> Array[Symbol]
    def self.self_calls(node)
      found = [] #: Array[Symbol]
      pending = [node] #: Array[Prism::Node]
      until pending.empty?
        child = pending.pop or break
        found << child.name if child.is_a?(Prism::CallNode) && (child.receiver.nil? || child.receiver.is_a?(Prism::SelfNode))
        pending.concat(child.compact_child_nodes)
      end
      found
    end

    # The same writes and calls that invalidate an instance variable
    # can also change the result of a reader that remembers its value.
    class ReaderWalk < Guarded::Walk
      # @rbs @guard: Guard

      attr_reader :sites #: Hash[[String, Symbol], Array[bool]]

      #: (Assigned::Code, Hash[Symbol, Array[Prism::DefNode]], Guard) -> void
      def initialize(code, modules, guard)
        super(code, modules, [], "", guard.kept.to_s.to_sym)
        @guard = guard
        @sites = Hash.new { |h, key| h[key] = [] }
      end

      #: (String, Symbol) -> bool
      def writes?(klass, name)
        @guard.clears.include?(name.to_s) || ChangedReads::Effects::DYNAMIC.include?(name) || super
      end

      #: ([String, Symbol], bool) -> void
      def called(key, guarded) = @sites[key] << guarded
    end

    # Reuse the branch joins, exits and call order of the variable walk.
    # A test alone needs no value. A read that distinguishes nil must
    # keep the nullable signature even when another read needs a value.
    class ReaderPath < Guarded::Path
      # @rbs @guard: Guard
      # @rbs @authenticate: bool

      #: (ReaderWalk, String, String, Guard, ?authenticate: bool) -> void
      def initialize(walk, klass, path, guard, authenticate: false)
        super(walk, klass, guard.kept.to_s.to_sym, path, halts: authenticate)
        @guard = guard
        @authenticate = authenticate
      end

      private

      #: (Prism::Node?) -> bool
      def ours?(node)
        node.is_a?(Prism::CallNode) && (node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode)) &&
          node.name.to_s == @guard.reader && node.arguments.nil? && node.block.nil?
      end

      #: (Prism::Node?) -> Symbol?
      def test(node)
        part = inner(node)
        return :held if Guards.bare?(part, @guard.test)
        return nil if part.is_a?(Prism::InstanceVariableWriteNode)
        return nil if part.is_a?(Prism::CallNode) && (part.safe_navigation? || part.name == :presence || part.block)

        super
      end

      #: (Prism::CallNode, Guarded::Path::state) -> Guarded::Path::state
      def call(node, state)
        return true if @authenticate && Guards.bare?(node, @guard.callback)
        if ours?(node)
          @needed += 1
          @bare << node.location unless state == true
          return state
        end
        if ours?(node.receiver)
          if node.name == :try && !node.block && node.arguments&.arguments&.first.is_a?(Prism::SymbolNode)
            return step(node.arguments, state)
          end
          @bare << node.location if node.safe_navigation? || %i[presence nil? try].include?(node.name)
        end
        super
      end
    end

    # The guarded defs of the app's controllers, read for each guard.
    class Walk
      # @rbs @code: Assigned::Code
      # @rbs @files: Hash[String, String]
      # @rbs @controllers: Array[Facts::Controller]
      # @rbs @guards: Array[Guard]
      # @rbs @refusals: Hash[[String, Integer, String], Refusal]
      # @rbs @module_calls: Set[Symbol]
      # @rbs @loose_calls: Hash[String, Set[Symbol]]

      #: (Assigned::Code, Hash[String, String], Array[Facts::Controller], Array[Guard]) -> void
      def initialize(code, files, controllers, guards)
        @code = code
        @files = files
        @controllers = controllers
        @guards = guards
        @refusals = {}
        @module_calls = Guarded.module_defs(files).values.flatten.flat_map { Guards.self_calls(_1) }.to_set
        @loose_calls = {}
      end

      #: (Hash[String, Set[Integer]], Array[Refusal]) -> [Array[Note], Array[Refusal]]
      def notes(used, reads)
        defs = @code.classes.flat_map { |klass, body| body.defs.map { |name, found| [klass, name, found] } } #: Array[[String, Symbol, Assigned::Def]]
        types = Hash.new { |hash, key| hash[key] = [] } #: Hash[[String, Symbol], Array[String]]
        @guards.each do |guard|
          settle(defs, guard, reads).each { |key, held| types[key] << guard.type if held }
        end
        found = defs.filter_map do |klass, name, at|
          held = types[[klass, name]]
          next if held.empty?

          line = Guarded.place(at, @files.fetch(at.path, ""), used[at.path] ||= Set.new) or next
          Note.new(path: at.path, line:, owner: klass, type: ([klass] + held.uniq).join(" & "))
        end
        [found, @refusals.values]
      end

      private

      # Whether each def is guarded, read again until nothing changes: a
      # private def is guarded only when each def that calls it is.
      #: (Array[[String, Symbol, Assigned::Def]], Guard, Array[Refusal]) -> Hash[[String, Symbol], bool]
      def settle(defs, guard, reads)
        walk = ReaderWalk.new(@code, Guarded.module_defs(@files), guard)
        entries = defs.to_h { |klass, name, found| [[klass, name], found.visibility == :public && action?(klass, name, found, guard)] } #: Hash[[String, Symbol], bool]
        paths = {} #: Hash[[String, Symbol], ReaderPath]
        loop do
          walk.sites.clear
          defs.each do |klass, name, found|
            path = ReaderPath.new(walk, klass, found.path, guard)
            path.run(found.node.body, entries.fetch([klass, name]))
            paths[[klass, name]] = path
          end
          changed = false
          defs.each do |klass, name, found|
            next if found.visibility == :public || named?(klass, name)

            sites = walk.sites.fetch([klass, name], [])
            now = !sites.empty? && sites.all?
            changed ||= now != entries[[klass, name]]
            entries[[klass, name]] = now
          end
          break unless changed
        end
        defs.each do |klass, name, found|
          key = [klass, name] #: [String, Symbol]
          path = paths.fetch(key)
          allowed = rooted?(klass) && !@code.find(klass, guard.reader.to_sym) && !@code.find(klass, guard.test.to_sym)
          if allowed && (first = path.bare.first)
            reads << Refusal.new(path: found.path, line: first.start_line, callback: "#{klass}##{name}",
                                 reason: "this read of #{guard.reader} needs its type with nil")
          end
          entries[key] = allowed && path.bare.empty? && (path.needed.positive? || entries.fetch(key)) &&
                         !clears?(klass, name, guard, Set.new)
        end
        entries
      end

      # An action that each controller running it reaches only through
      # the guard.
      #: (String, Symbol, Assigned::Def, Guard) -> bool
      def action?(klass, name, found, guard)
        place = Facts::Place.new(path: found.path, line: found.node.location.start_line)
        running = @controllers.select { _1.actions.include?(name.to_s) && _1.defined[name.to_s] == place }
        !running.empty? && running.all? { guards?(_1, name.to_s, guard) }
      end

      # Whether the controller runs the guard for the action, with no
      # condition, and the guard stops the request.
      #: (Facts::Controller, String, Guard) -> bool
      def guards?(controller, action, guard)
        return false unless rooted?(controller.name)

        reaches = ->(callback) { (callback.only.nil? || callback.only.include?(action)) && !callback.except.include?(action) }
        at = controller.callbacks.index do |callback|
          method = callback.method
          next false unless method && !callback.conditional && reaches.(callback)
          next true if method == guard.callback

          wrapper = @code.find(controller.name, method.to_sym)
          next false unless wrapper && Guards.self_calls(wrapper.last.node).include?(guard.callback.to_sym)

          walk = ReaderWalk.new(@code, Guarded.module_defs(@files), guard)
          ReaderPath.new(walk, controller.name, wrapper.last.path, guard, authenticate: true).run(wrapper.last.node.body, false) == true
        end
        return false unless at && stops?(controller.name, guard)

        # A callback that runs after the guard can sign out before the
        # action, as a block can, and a conditional one may run.
        controller.callbacks.drop(at + 1).select(&reaches).none? do |callback|
          (name = callback.method).nil? || clears?(controller.name, name.to_sym, guard, Set.new)
        end
      end

      # Whether the callback the controller runs stops the request unless
      # the reader holds a value, and nothing of the app's answers a name
      # the rule stands on.
      #: (String, Guard) -> bool
      def stops?(klass, guard)
        return false if [guard.reader, guard.test].any? { @code.find(klass, _1.to_sym) }
        # A halting call stops the request only as the library defines it,
        # by performing or raising; a def of the name anywhere in the app
        # may be the one it reaches, and may return having done neither.
        return false if HALTS.any? { @code.defines?(_1) }

        found = @code.find(klass, guard.callback.to_sym)
        return guard.library unless found

        at, written = found
        reason = Guards.refusal(written.node, guard)
        line = written.node.location.start_line
        @refusals[[written.path, line, guard.callback]] ||= Refusal.new(path: written.path, line:, callback: "#{at}##{guard.callback}", reason:) if reason
        reason.nil?
      end

      # Whether the class reaches one of the roots through the app's own
      # classes: the chain ends at the first class the texts do not define.
      #: (String) -> bool
      def rooted?(klass)
        ROOTS.include?(@code.chain(klass).last)
      end

      # A send can enter a private method without a call site the
      # branch walk can follow. A computed name can reach any of them.
      #: (Prism::Node, Symbol) -> bool
      def sent?(node, name)
        if node.is_a?(Prism::CallNode) && %i[send __send__ public_send].include?(node.name)
          first = node.arguments&.arguments&.first
          return true unless first.is_a?(Prism::SymbolNode) || first.is_a?(Prism::StringNode)
          return true if first.unescaped == name.to_s
        end
        node.compact_child_nodes.any? { sent?(_1, name) }
      end

      # A private name may also be reached from inside a def.
      #: (String, Symbol) -> bool
      def named?(klass, name)
        return true if @code.family(klass).any? { |at| @code.classes.fetch(at).defs.values.any? { sent?(_1.node, name) } }

        @code.family(klass).any? { @code.classes.fetch(_1).named.include?(name) } || @module_calls.include?(name) ||
          @code.chain(klass).any? { @code.classes[_1]&.named&.include?(name) }
      end

      # Whether the def, or an app def it reaches through calls on self,
      # can change the reader's value.
      #: (String, Symbol, Guard, Set[[String, Symbol]]) -> bool
      def clears?(klass, name, guard, seen)
        return false unless seen.add?([klass, name])

        found = @code.find(klass, name) or return false
        node = found.last.node
        return true if guard.kept && Assigned::Code.writes(node).include?(guard.kept.to_sym)
        return true if Guards.hands_self?(node, guard)

        Guards.self_calls(node).any? do |called|
          guard.clears.include?(called.to_s) || clears?(klass, called, guard, seen)
        end
      end
    end
  end
end
