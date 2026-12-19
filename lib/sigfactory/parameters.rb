# frozen_string_literal: true
# rbs_inline: enabled

require "prism"
require "set"
require_relative "closed_world"
require_relative "facts"
require_relative "results"

module Sigfactory
  # The parameter types of the app's own private methods and of each
  # initialize, from every call that can reach the method. It is pure: the
  # calls the checker reached, the names found in the text of the checked
  # code, and the methods in; a type or the reason it stays untyped out,
  # per parameter. It knows no checker, no file, and no Rails.
  #
  # A parameter's type is a claim about every caller, so it is written only
  # when every call that can reach the method is seen, resolved by the
  # checker, and passes a typed value. Ruby limits who can call a private
  # method to the instances of its class (an implicit self or `self.`), so
  # those calls are a fact of the text; `new` hands its arguments to
  # initialize. Anything that may reach the method without the checker
  # saying so leaves every parameter untyped, with that place as the
  # reason.
  module Parameters
    # A call the checker read. kind is "typed" when the checker resolved
    # it, else "untyped" (its receiver is untyped), "no_method", "error",
    # or "unknown". receiver is the node of the receiver as the parser
    # names it ("self", "lvar", "const"), nil for a call with none, and
    # receiver_type the type the checker gave it. reached holds the methods
    # a typed call reached ("::Shop#price", "::Shop.new"). Each argument
    # is its node and the type the checker gave it; keywords hold the
    # `name: value` pairs by name. spread names what keeps the arguments
    # from being matched to parameters one by one (a splat, a keyword
    # splat, forwarded arguments), nil when nothing does.
    Call = Data.define(
      :path, #: String
      :line, #: Integer
      :name, #: String
      :kind, #: String
      :receiver, #: String?
      :receiver_type, #: String?
      :reached, #: Array[String]
      :arguments, #: Array[[String, String]]
      :keywords, #: Hash[String, String]
      :spread #: String?
    )

    # A name found in the text of the checked code: a symbol or a string
    # that something may call by name ("symbol", "string"), or a call of
    # the send family whose name is no literal ("dynamic", or "public" when
    # the call reaches public methods alone). owner is the class or module
    # it is written in ("::Shop"), nil at the top.
    #
    # passes is, for a call of the send family, how many positional
    # arguments it hands the method it names, nil when that is not plain
    # (a splat, a keyword, or for any other name).
    Name = Data.define(
      :path, #: String
      :line, #: Integer
      :owner, #: String?
      :name, #: String?
      :how, #: String
      :passes #: Integer?
    )

    # A method whose parameters may be typed here: a private instance
    # method, or an initialize. callers holds the classes and modules whose
    # instances run it: its owner and every one that inherits or includes
    # it. open is the reason every parameter stays untyped whatever the
    # calls say, nil when the calls decide.
    #
    # Research (SIGFACTORY_CLASS_METHODS=1): a public class method is named
    # `self.name`, so its decisions key apart from an instance method of the
    # same name without a field the results file would carry for every
    # row. Its callers are the types a call of its name may be made on:
    # `singleton(...)` of the class and of each class that inherits it.
    # forwarders are the declarations whose bodies pass their arguments on
    # to it unchanged, as a relation or a collection proxy of a model
    # passes a call of the model class method name to that method, so a
    # call that reaches one of them reaches the method too.
    Method = Data.define(
      :owner, #: String
      :name, #: String
      :parameters, #: Array[Facts::Parameter]
      :callers, #: Array[String]
      :open, #: String?
      :forwarders #: Array[String]
    )

    class Method
      # @rbs owner: String
      # @rbs name: String
      # @rbs parameters: Array[Facts::Parameter]
      # @rbs callers: Array[String]
      # @rbs open: String?
      # @rbs forwarders: Array[String]
      #: (owner: String, name: String, parameters: Array[Facts::Parameter], callers: Array[String], open: String?, ?forwarders: Array[String]) -> void
      def initialize(owner:, name:, parameters:, callers:, open:, forwarders: []) = super
    end

    # What was decided for one parameter: its type, or nil with the reason.
    Decision = Data.define(
      :owner, #: String
      :method, #: String
      :parameter, #: String
      :type, #: String?
      :reason #: String?
    )

    # The calls that hand a method its name as a value: one of these with
    # a name that is no literal may call any private method of self, or of
    # its receiver.
    # The sends and method objects are ClosedWorld's, which every rule reads.
    BY_NAME = [*ClosedWorld::SENDS, *ClosedWorld::METHOD_OBJECTS, :define_method, :alias_method, :try, :try!].map(&:to_s).uniq.freeze #: Array[String]

    # A Method object can receive its arguments later. Only immediate
    # dispatch consumes one selector and forwards the remaining arguments.
    IMMEDIATE = %w[send __send__ public_send try try!].freeze #: Array[String]

    # The ones among them that call public methods alone: Ruby's public_send
    # and public_method refuse a private method, and Active Support's try
    # calls public_send. Such a call cannot reach a private method or an
    # initialize, so it opens only a public method.
    PUBLIC_BY_NAME = %w[public_send public_method public_instance_method try try!].freeze #: Array[String]

    # Calls whose symbols name a method only to change how it is called:
    # `private :price` does not call price.
    VISIBILITY = %w[private public protected private_constant].freeze #: Array[String]

    # The types of a receiver that may be an instance of any class.
    ANY = %w[untyped top ::Object ::BasicObject ::Kernel].freeze #: Array[String]

    # The kinds of parameters a type is written for. A rest, a keyword
    # rest, and a block stay untyped.
    TYPED_KINDS = %w[req opt keyreq key].freeze #: Array[String]

    # The decisions for the parameters of the methods.
    # @rbs methods: Array[Method]
    # @rbs calls: Array[Call]
    # @rbs names: Array[Name]
    # @rbs unchecked: Hash[String, String]
    # @rbs arity: bool
    # @rbs new_shape: bool
    #: (Array[Method], Array[Call], Array[Name], ?unchecked: Hash[String, String], ?arity: bool, ?new_shape: bool) -> Array[Decision]
    def self.decide(methods, calls, names, unchecked: {}, arity: false, new_shape: false)
      by_name = calls.group_by(&:name)
      methods.flat_map do |method|
        typed = method.parameters.select { TYPED_KINDS.include?(_1.kind) && _1.name }
        next [] if typed.empty?

        # A reason the checked code gives holds whichever checker read it,
        # so it comes before a file one checker gave no answer for: the
        # same code then gets the same reason from Steep and from scarp.
        reason = method.open || opening(method, by_name, calls, names, arity:, new_shape:) || unread(method, unchecked)
        if reason
          next typed.map { Decision.new(owner: method.owner, method: method.name, parameter: _1.name.to_s, type: nil, reason: reason) }
        end

        types(method, reaching(method, by_name)).map do |parameter, (type, why)|
          Decision.new(owner: method.owner, method: method.name, parameter: parameter, type: type, reason: why)
        end
      end
    end

    # Research, on only with SIGFACTORY_CLOSED_WORLD=1: the parameters of
    # the app's public methods, from every call of the method's name in the
    # code sigfactory reads. It stands on an assumption, which a run can
    # withdraw: no code outside the files the check reads (a library, a
    # console, another app) calls one of these methods with an argument.
    # A public method may be called on any receiver, so every call of its
    # name must be one the checker resolved, on whatever receiver; a name
    # that a symbol, a string, a call of the send family, or a file the
    # check does not read holds keeps the parameters untyped, as does each
    # reason own_publics gives (Rails runs it by name, a view mixes it in,
    # a library declares the name, it overrides).
    CLOSED_WORLD = "no code outside the files sigfactory checks calls a public method of the app's own with an argument" #: String

    # @rbs methods: Array[Method]
    # @rbs calls: Array[Call]
    # @rbs names: Array[Name]
    # @rbs unread: Hash[String, String]
    #: (Array[Method], Array[Call], Array[Name], Hash[String, String]) -> Array[Decision]
    def self.decide_public(methods, calls, names, unread)
      by_name = calls.group_by(&:name)
      methods.flat_map do |method|
        typed = method.parameters.select { TYPED_KINDS.include?(_1.kind) && _1.name }
        next [] if typed.empty?

        place = unread.fetch(called_as(method), nil)
        reason = if method.open
                   "#{method.open}, so sigfactory leaves its parameters untyped"
                 else
                   public_opening(method, by_name, calls, names) ||
                     (place ? "#{place} names it, and the check does not read that file, so sigfactory leaves its parameters untyped" : nil)
                 end
        if reason
          next typed.map { Decision.new(owner: method.owner, method: method.name, parameter: _1.name.to_s, type: nil, reason: reason) }
        end

        types(method, reaching(method, by_name)).map do |parameter, (type, why)|
          Decision.new(owner: method.owner, method: method.name, parameter: parameter, type: type, reason: why)
        end
      end
    end

    # How many positional arguments a call of the send family hands the
    # method it names, when that count is plain: no splat, no keyword, and
    # a call that consumes its selector at once (IMMEDIATE). nil otherwise,
    # as for a method object, which takes its arguments later.
    # @rbs call: Call
    #: (Call) -> Integer?
    def self.passed(call)
      plain = IMMEDIATE.include?(call.name) && !call.spread && call.keywords.empty? && !call.arguments.empty?
      plain ? call.arguments.size - 1 : nil
    end

    # Whether a call that hands the method count positional arguments and
    # no keyword can run it, as Ruby matches them: a call with too few or
    # too many raises before the body runs, so it passes the parameters
    # nothing. nil, a count that is not plain, may run it.
    # @rbs method: Method
    # @rbs count: Integer?
    #: (Method, Integer?) -> bool
    def self.accepts?(method, count)
      return true if count.nil?

      kinds = method.parameters.map(&:kind)
      return false if kinds.include?("keyreq")

      required = kinds.count("req")
      count >= required && (kinds.include?("rest") || count <= required + kinds.count("opt"))
    end

    # Whether a call written with these arguments can run the method, as
    # Ruby 3 binds them: the positional count fits the required, optional,
    # and rest parameters, each keyword written is one the method names or
    # a keyword rest takes, and each required keyword is written. Keywords
    # to a method with no keyword parameter arrive as one more positional
    # hash. A splat, a keyword splat, or forwarded arguments may fit
    # anything. A call that cannot bind raises before the body runs, so it
    # passes the parameters nothing.
    # @rbs method: Method
    # @rbs call: Call
    #: (Method, Call) -> bool
    def self.takes?(method, call)
      return true if call.spread

      parameters = method.parameters
      kinds = parameters.map(&:kind)
      written = call.keywords.keys
      positional = call.arguments.size
      keyed = kinds.any? { %w[key keyreq keyrest].include?(_1) }
      return false if kinds.include?("nokey") && !written.empty?

      unless keyed
        positional += 1 unless written.empty?
        written = [] #: Array[String]
      end
      required = kinds.count("req")
      return false unless positional >= required && (kinds.include?("rest") || positional <= required + kinds.count("opt"))

      named = parameters.select { %w[key keyreq].include?(_1.kind) }.map { _1.name.to_s }
      return false if !kinds.include?("keyrest") && !(written - named).empty?

      parameters.select { _1.kind == "keyreq" }.all? { written.include?(_1.name.to_s) }
    end

    # The first reason a call the checker did not resolve may reach the
    # public method, nil when every call of its name is resolved and one
    # reaches it.
    # @rbs method: Method
    # @rbs by_name: Hash[String, Array[Call]]
    # @rbs calls: Array[Call]
    # @rbs names: Array[Name]
    #: (Method, Hash[String, Array[Call]], Array[Call], Array[Name]) -> String?
    def self.public_opening(method, by_name, calls, names)
      left = "so sigfactory leaves its parameters untyped"
      bare = called_as(method)
      named = names.find { %w[symbol string].include?(_1.how) && _1.name == bare }
      if named
        spelled = named.how == "symbol" ? ":#{bare}" : "\"#{bare}\""
        return "#{spelled} at #{named.path}:#{named.line} names it, and something may call it by that name, #{left}"
      end
      callers = method.callers.to_set
      dynamic = names.find { %w[dynamic public].include?(_1.how) && callers.include?(_1.owner.to_s) && accepts?(method, _1.passes) }
      return "a call at #{dynamic.path}:#{dynamic.line} names the method it calls at run time, #{left}" if dynamic

      sent = calls.find do |call|
        next false unless by_name_on_any?(call, callers)

        accepts?(method, passed(call))
      end
      return "a call of #{sent.name} at #{sent.path}:#{sent.line} names its method at run time, #{left}" if sent

      open = by_name.fetch(bare, []).find { _1.kind != "typed" }
      return "the checker could not resolve the call at #{open.path}:#{open.line} (#{open.kind}), which may reach it, #{left}" if open
      return "no call the checker read reaches it, #{left}" if reaching(method, by_name).empty?

      nil
    end

    # The public methods, by owner and name, that only calls on self the
    # checker resolved can reach: Guarded then reads every way in, as it
    # does for a private method. A public method may be called on any
    # receiver, so each call of its name counts, whatever its receiver,
    # and a call that reaches it on another receiver keeps it out, since
    # the walk does not see what that caller did to the variable. unread
    # holds, by name, a file the check does not read that names it: a
    # template, a test, or a script may call it there.
    # @rbs methods: Array[Method]
    # @rbs calls: Array[Call]
    # @rbs names: Array[Name]
    # @rbs unread: Hash[String, String]
    #: (Array[Method], Array[Call], Array[Name], Hash[String, String]) -> Set[[String, Symbol]]
    def self.seen(methods, calls, names, unread)
      by_name = calls.group_by(&:name)
      methods.each_with_object(Set.new) do |method, found|
        # A class method has no instance variables of the instance to guard.
        next if method.open || method.name.start_with?("self.") || unread.key?(method.name)
        next if opening(method, by_name, calls, names, any_receiver: true)

        found << [method.owner, method.name.to_sym]
      end
    end

    # Why a file the checker gave no answer for may call the method, nil
    # when none names it. unchecked holds each word of such a file with
    # the file: the calls in it are not among the calls the checker
    # answered with, so they cannot be weighed.
    # @rbs method: Method
    # @rbs unchecked: Hash[String, String]
    #: (Method, Hash[String, String]) -> String?
    def self.unread(method, unchecked)
      path = unchecked.fetch(called_as(method), nil) or return nil
      "#{path} names it, and the checker gave no answer for that file, so sigfactory leaves its parameters untyped"
    end

    # Each word of the texts that may name a method or an instance
    # variable, with the first path that holds it.
    # @rbs texts: Hash[String, String]
    #: (Hash[String, String]) -> Hash[String, String]
    def self.words(texts)
      found = {} #: Hash[String, String]
      texts.each { |path, text| text.scrub.scan(/@?[a-zA-Z_][a-zA-Z0-9_]*[?!]?/) { |word| found[word.to_s] ||= path } }
      found
    end

    # The methods a call of the method reaches as the checker names them.
    # @rbs method: Method
    #: (Method) -> String
    def self.target(method)
      return "#{method.owner}.new" if method.name == "initialize"

      class_method = method.name.delete_prefix("self.")
      class_method == method.name ? "#{method.owner}##{method.name}" : "#{method.owner}.#{class_method}"
    end

    # The name a caller writes to reach the method.
    # @rbs method: Method
    #: (Method) -> String
    def self.called_as(method) = method.name == "initialize" ? "new" : method.name.delete_prefix("self.")

    # @rbs method: Method
    # @rbs by_name: Hash[String, Array[Call]]
    #: (Method, Hash[String, Array[Call]]) -> Array[Call]
    def self.reaching(method, by_name)
      target = target(method)
      targets = [target, *method.forwarders]
      by_name.fetch(called_as(method), []).select { |call| call.kind == "typed" && call.reached.any? { targets.include?(_1) } }
    end

    # The first reason a call may reach the method without the checker
    # saying so, or nil when every call that can reach it is one the
    # checker resolved.
    # @rbs method: Method
    # @rbs by_name: Hash[String, Array[Call]]
    # @rbs calls: Array[Call]
    # @rbs names: Array[Name]
    # @rbs any_receiver: bool
    # @rbs arity: bool
    # @rbs new_shape: bool
    #: (Method, Hash[String, Array[Call]], Array[Call], Array[Name], ?any_receiver: bool, ?arity: bool, ?new_shape: bool) -> String?
    def self.opening(method, by_name, calls, names, any_receiver: false, arity: false, new_shape: false)
      left = "so sigfactory leaves its parameters untyped"
      callers = method.callers.to_set
      named = names.find { %w[symbol string].include?(_1.how) && _1.name == method.name }
      if named
        spelled = named.how == "symbol" ? ":#{method.name}" : "\"#{method.name}\""
        return "#{spelled} at #{named.path}:#{named.line} names it, and something may call it by that name, #{left}"
      end

      # Research (SIGFACTORY_SEND_ARITY): a send by a computed name that
      # passes a plain count of arguments reaches only a method that accepts
      # that many, as public_opening reads it; any other raises before its
      # body runs, so it passes the parameters nothing.
      dynamic = names.find { (_1.how == "dynamic" || (any_receiver && _1.how == "public")) && callers.include?(_1.owner.to_s) && (!arity || accepts?(method, _1.passes)) }
      return "a call at #{dynamic.path}:#{dynamic.line} names the method it calls at run time, #{left}" if dynamic

      sent = calls.find { by_name_on_any?(_1, callers) && (any_receiver || !PUBLIC_BY_NAME.include?(_1.name)) && (!arity || accepts?(method, passed(_1))) }
      return "a call of #{sent.name} at #{sent.path}:#{sent.line} on a receiver that may be any object names its method at run time, #{left}" if sent

      initialize = method.name == "initialize"
      target = target(method)
      by_name.fetch(called_as(method), []).each do |call|
        on_self = call.receiver.nil? || call.receiver == "self"
        if call.kind == "typed"
          next unless any_receiver && !on_self && call.reached.include?(target)

          return "the call at #{call.path}:#{call.line} reaches it on another receiver, #{left}"
        end
        # A private method is reached through self alone; another receiver's
        # call of the name is not this method.
        next unless initialize || any_receiver || on_self
        next if initialize && builds_another?(call, callers)
        # Research (SIGFACTORY_NEW_SHAPE): a new the checker did not resolve
        # runs an initialize only if its arguments bind to its parameters.
        # Signatures#built has already kept open every initialize that a
        # new of its own, of a class below, or of an extended module may
        # call with other arguments.
        next if initialize && new_shape && !takes?(method, call)

        return "the checker could not resolve the call at #{call.path}:#{call.line} (#{call.kind}), which may reach it, #{left}"
      end
      if initialize
        built = calls.find { builds?(_1, callers) }
        return "#{built.name} at #{built.path}:#{built.line} may build an instance without a call of new sigfactory sees, #{left}" if built
      end
      return "no call the checker read reaches it, #{left}" if reaching(method, by_name).empty?

      nil
    end

    # Whether an unresolved call of new is written on a constant whose type
    # the checker still knows as one class that is none of the callers. Such
    # a call builds that class, so it cannot reach a caller's initialize
    # even when the checker refused its arguments. A receiver of any other
    # shape may hold a caller class at run time, and stays open.
    # @rbs call: Call
    # @rbs callers: Set[String]
    #: (Call, Set[String]) -> bool
    def self.builds_another?(call, callers)
      built = call.receiver_type.to_s[/\Asingleton\((::[A-Z]\w*(?:::[A-Z]\w*)*)\)\z/, 1]
      call.receiver == "const" && !built.nil? && !callers.include?(built)
    end

    # Whether the call hands a method name that is no literal to the send
    # family on a receiver that may be an instance of one of the callers.
    # A call on self or with no receiver is read from the text instead.
    # @rbs call: Call
    # @rbs callers: Set[String]
    #: (Call, Set[String]) -> bool
    def self.by_name_on_any?(call, callers)
      return false unless BY_NAME.include?(call.name) && call.receiver && call.receiver != "self"

      first = call.arguments.first
      return false if first && %w[sym str].include?(first[0])

      arms = call.kind == "typed" ? Results.arms(call.receiver_type.to_s) : ["untyped"]
      # Box.instance_method(n) reads a method of a Box, even though
      # the receiver of this call is the class object.
      unbound = %w[instance_method public_instance_method].include?(call.name)
      arms.any? do |arm|
        next true if ANY.include?(arm) || callers.include?(arm)
        next false unless unbound

        %w[::Module ::Class].include?(arm) || callers.any? { arm == "singleton(#{_1})" }
      end
    end

    # Whether the call may make an instance of one of the callers other
    # than through their new: `Class.new(C)` makes a class that inherits
    # C's initialize, and `C.allocate` an instance with no initialize run
    # at all. An untyped class may be any of them.
    # @rbs call: Call
    # @rbs callers: Set[String]
    #: (Call, Set[String]) -> bool
    def self.builds?(call, callers)
      type = if call.name == "new" && call.reached.include?("::Class.new")
               call.arguments.first&.last or return false
             elsif call.name == "allocate"
               call.kind == "typed" ? call.receiver_type.to_s : "untyped"
             else
               return false
             end
      Results.arms(type).any? { _1 == "untyped" || callers.include?(_1[/\Asingleton\((.*)\)\z/, 1].to_s) }
    end

    # For each typed parameter, the union of what the calls pass, or nil
    # and the first reason it cannot be.
    # @rbs method: Method
    # @rbs calls: Array[Call]
    #: (Method, Array[Call]) -> Array[[String, [String?, String?]]]
    def self.types(method, calls)
      left = "so sigfactory leaves it untyped"
      typed = method.parameters.select { TYPED_KINDS.include?(_1.kind) && _1.name }
      passed = typed.to_h { [_1.name.to_s, []] } #: Hash[String, Array[String]]
      refused = {} #: Hash[String, String]
      calls.sort_by { [_1.path, _1.line] }.each do |call|
        place = "#{call.path}:#{call.line}"
        if call.spread
          typed.each { refused[_1.name.to_s] ||= "the call at #{place} passes #{call.spread}, which sigfactory does not match to parameters, #{left}" }
          next
        end
        matched = match(method.parameters, call)
        unless matched
          typed.each { refused[_1.name.to_s] ||= "the arguments of the call at #{place} do not match its parameters, #{left}" }
          next
        end
        # Research (SIGFACTORY_CLASS_METHODS): an instance variable a guard
        # holds, as a before_action that stops the request without it does,
        # still reads with nil in the rounds, since the guard's note comes
        # after them; so a class method's parameter that takes such a value
        # stays untyped rather than take a nil it may never get. A type is
        # matched to the argument by its text, which can only refuse more.
        held = call.arguments.filter_map { _2 if method.name.start_with?("self.") && _1 == "ivar" && Results.arms(_2).include?("nil") }
        typed.each do |parameter|
          name = parameter.name.to_s
          type = matched[name]
          if type.nil?
            refused[name] ||= "the call at #{place} leaves it to its default, #{left}"
          elsif held.include?(type)
            refused[name] ||= "the value passed at #{place} is an instance variable that may be nil there, and a guard may hold it, which sigfactory notes only after the rounds, #{left}"
          elsif (refusal = Results.unwritten(type))
            refused[name] ||= "the value passed at #{place} is #{refusal}, #{left}"
          else
            passed.fetch(name) << type
          end
        end
      end
      typed.map do |parameter|
        name = parameter.name.to_s
        next [name, [nil, refused[name]]] if refused.key?(name)

        [name, Results.typed(Results.union(passed.fetch(name)), "its type", ", #{left}")]
      end
    end

    # The type each typed parameter gets from the call, nil for one the
    # call leaves to its default; nil for the whole when the arguments do
    # not fit the parameters, as Ruby would raise.
    # @rbs parameters: Array[Facts::Parameter]
    # @rbs call: Call
    #: (Array[Facts::Parameter], Call) -> Hash[String, String?]?
    def self.match(parameters, call)
      positional = parameters.select { %w[req opt rest].include?(_1.kind) }
      leading = positional.take_while { _1.kind == "req" }
      trailing = positional.drop(leading.size).reverse.take_while { _1.kind == "req" }.reverse
      optional = positional.select { _1.kind == "opt" }
      rest = positional.any? { _1.kind == "rest" }
      given = call.arguments.map(&:last)
      required = leading.size + trailing.size
      return nil if given.size < required || (!rest && given.size > required + optional.size)

      found = {} #: Hash[String, String?]
      leading.each_with_index { |parameter, index| found[parameter.name.to_s] = given.fetch(index) }
      trailing.each_with_index { |parameter, index| found[parameter.name.to_s] = given.fetch(given.size - trailing.size + index) }
      filled = [given.size - required, optional.size].min
      optional.each_with_index { |parameter, index| found[parameter.name.to_s] = index < filled ? given.fetch(leading.size + index) : nil }

      keywords = parameters.select { %w[keyreq key].include?(_1.kind) }
      return nil if keywords.any? { _1.kind == "keyreq" && !call.keywords.key?(_1.name.to_s) }
      return nil unless parameters.any? { _1.kind == "keyrest" } || (call.keywords.keys - keywords.map { _1.name.to_s }).empty?

      keywords.each { found[_1.name.to_s] = call.keywords[_1.name.to_s] }
      found
    end

    # The names in a text that something may call: each symbol and each
    # plain string written as an argument of a call or as a value, and each
    # call of the send family on self whose name is no literal, with the
    # class or module it is written in. A symbol that is a hash's key or a
    # keyword, or that a visibility call names, calls nothing.
    # @rbs path: String
    # @rbs text: String
    #: (String, String) -> Array[Name]
    def self.names_in(path, text)
      found = [] #: Array[Name]
      walk(Prism.parse(text).value, [], path, found, false)
      found
    end

    # @rbs node: Prism::Node
    # @rbs nesting: Array[String]
    # @rbs path: String
    # @rbs found: Array[Name]
    # @rbs quiet: bool
    #: (Prism::Node, Array[String], String, Array[Name], bool) -> void
    def self.walk(node, nesting, path, found, quiet)
      owner = nesting.empty? ? nil : "::#{nesting.join("::")}"
      case node
      when Prism::ClassNode, Prism::ModuleNode
        inner = nesting + [node.constant_path.slice.delete_prefix("::")]
        node.compact_child_nodes.each { walk(_1, inner, path, found, false) }
        return
      when Prism::AssocNode
        # `price: 1` keys a hash or a keyword; the value may still name one.
        walk(node.value, nesting, path, found, false) if node.value
        walk(node.key, nesting, path, found, false) unless node.key.is_a?(Prism::SymbolNode)
        return
      when Prism::SymbolNode
        found << Name.new(path: path, line: node.location.start_line, owner: owner, name: node.unescaped, how: "symbol", passes: nil) unless quiet
      when Prism::StringNode
        found << Name.new(path: path, line: node.location.start_line, owner: owner, name: node.unescaped, how: "string", passes: nil) unless quiet
      when Prism::CallNode
        dynamic = BY_NAME.include?(node.name.to_s) && (node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode)) &&
                  !%w[SymbolNode StringNode].include?(node.arguments&.arguments&.first&.class&.name&.split("::")&.last)
        how = PUBLIC_BY_NAME.include?(node.name.to_s) ? "public" : "dynamic"
        if dynamic && (given = node.arguments)
          # The selector itself may be a splat or forwarding expression
          # containing both the name and values, as in send(*xs).
          plain = IMMEDIATE.include?(node.name.to_s) && !given.arguments.empty? && given.arguments.none? do |argument|
            argument.is_a?(Prism::SplatNode) || argument.is_a?(Prism::KeywordHashNode) || argument.is_a?(Prism::ForwardingArgumentsNode)
          end
          found << Name.new(path: path, line: node.location.start_line, owner: owner, name: nil, how: how, passes: plain ? given.arguments.size - 1 : nil)
        end
        hushed = VISIBILITY.include?(node.name.to_s) && node.receiver.nil?
        node.compact_child_nodes.each { walk(_1, nesting, path, found, hushed && _1.equal?(node.arguments)) }
        return
      when Prism::ArgumentsNode
        node.arguments.each { walk(_1, nesting, path, found, quiet) }
        return
      end
      node.compact_child_nodes.each { walk(_1, nesting, path, found, false) }
    end
  end
end
