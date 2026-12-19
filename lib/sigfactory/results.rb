# frozen_string_literal: true
# rbs_inline: enabled

require "rbs"

module Sigfactory
  # The result type of each method of the app's own, and the type of each
  # instance variable, from what the checker gave the bodies and the
  # written values of one round. It is pure: it knows no checker, no file,
  # and no Rails. A type it gives is the union of what the checker already
  # accepted, so the checker accepts the body at that type by construction;
  # what it cannot give that way stays untyped, with the reason a person
  # reads in `sigfactory untyped`.
  #
  # Nothing is typed from a call site: a result type never depends on who
  # calls the method.
  module Results
    # A def the checker read, with the type it gave the body ("nil" for no
    # body, "bot" for a body that ends in return), the source text of the
    # expression the body ends with (nil when the body is empty or unknown),
    # and the type of each return value that returns from the def, as the
    # text Steep prints. The owner is absolute ("::Shop::Order"), nil where
    # the def has none. built is true when the value the body ends with, or
    # a value it returns, is a hash the code builds with its keys written
    # out: a literal, or a merge of one.
    Result = Data.define(
      :path, #: String
      :line, #: Integer
      :owner, #: String?
      :name, #: String
      :singleton, #: bool
      :body, #: String
      :input, #: String?
      :body_text, #: String?
      :returns, #: Array[String]
      :built #: bool
    )

    class Result
      # @rbs path: String
      # @rbs line: Integer
      # @rbs owner: String?
      # @rbs name: String
      # @rbs singleton: bool
      # @rbs body: String
      # @rbs input: String?
      # @rbs body_text: String?
      # @rbs returns: Array[String]
      # @rbs built: bool
      #: (path: String, line: Integer, owner: String?, name: String, singleton: bool, body: String, body_text: String?, returns: Array[String], ?input: String?, ?built: bool) -> void
      def initialize(path:, line:, owner:, name:, singleton:, body:, body_text:, returns:, input: nil, built: false) = super
    end

    # A write of an instance variable, with the type of the value. within
    # is the def the write is in, nil at class level; it is not named
    # method, which would hide Object#method. built is true when the value
    # is a hash the code builds with its keys written out, as for Result.
    Assignment = Data.define(
      :path, #: String
      :line, #: Integer
      :owner, #: String?
      :name, #: String
      :type, #: String
      :input, #: String?
      :within, #: String?
      :singleton, #: bool
      :built #: bool
    )

    class Assignment
      # @rbs path: String
      # @rbs line: Integer
      # @rbs owner: String?
      # @rbs name: String
      # @rbs type: String
      # @rbs input: String?
      # @rbs within: String?
      # @rbs singleton: bool
      # @rbs built: bool
      #: (path: String, line: Integer, owner: String?, name: String, type: String, within: String?, singleton: bool, ?built: bool, ?input: String?) -> void
      def initialize(path:, line:, owner:, name:, type:, within:, singleton:, built: false, input: nil) = super
    end

    # A method the skeletons write for a class or module of the app's own.
    # declared is true when a signature the app reads, or one of the app's
    # own files, declares it: that declaration stands, and nothing here
    # writes over it. family holds the other owners of the app's whose
    # method of the name overrides this one or is overridden by it, and
    # library the owner of a method of the name this one overrides that a
    # signature declares, or that sigfactory writes from elsewhere than
    # the method's body. bounds holds, where the caller read the library's
    # declaration (a switch, `SIGFACTORY_OVERRIDES_ALIASES=1`, off by default),
    # the arms of the result of each of its overloads, as Steep prints
    # them; nil where it did not, or where an overload's result names
    # what the arms cannot hold, such as self or a type parameter.
    Method = Data.define(
      :owner, #: String
      :name, #: String
      :singleton, #: bool
      :overloaded, #: bool
      :declared, #: bool
      :family, #: Array[String]
      :library, #: String?
      :bounds #: Array[Array[String]]?
    )

    class Method
      # @rbs owner: String
      # @rbs name: String
      # @rbs singleton: bool
      # @rbs overloaded: bool
      # @rbs declared: bool
      # @rbs family: Array[String]
      # @rbs library: String?
      # @rbs bounds: Array[Array[String]]?
      #: (owner: String, name: String, singleton: bool, overloaded: bool, declared: bool, family: Array[String], library: String?, ?bounds: Array[Array[String]]?) -> void
      def initialize(owner:, name:, singleton:, overloaded:, declared:, family:, library:, bounds: nil) = super
    end

    # A method that Active Support's delegate makes: on owner, name calls
    # method on the target that `to:` names, and returns what it returns.
    # allow_nil is true where it returns nil for a nil target, false where
    # it raises then, and nil where the text does not settle which.
    Delegation = Data.define(
      :owner, #: String
      :name, #: String
      :method, #: String
      :to, #: String
      :allow_nil #: bool?
    )

    # What the pure step decided for a method: its result type, or nil
    # with the reason it stays untyped. pure says that two calls in a row
    # give the same value, as a delegate to a reader gives through a
    # reader, so Signatures writes it as such.
    Decision = Data.define(
      :owner, #: String
      :name, #: String
      :singleton, #: bool
      :type, #: String?
      :reason, #: String?
      :pure #: bool
    )

    # The same for an instance variable of a class.
    Variable = Data.define(
      :owner, #: String
      :name, #: String
      :type, #: String?
      :reason #: String?
    )

    # What Signatures writes from: every decision of a round. parameters
    # are Parameters' decisions, each for a parameter of a method.
    Decisions = Data.define(
      :methods, #: Array[Decision]
      :variables, #: Array[Variable]
      :parameters #: Array[Parameters::Decision]
    )

    NONE = Decisions.new(methods: [], variables: [], parameters: []) #: Decisions

    # The types a result or a variable may not be. untyped as a whole would
    # say nothing; self, instance, and class mean another type in each
    # class that inherits the method; top, void, and bot are no value a
    # caller can use.
    UNWRITTEN = %w[untyped self instance class top void bot].freeze #: Array[String]

    # How Steep prints a type it keeps for a predicate, such as the result
    # of `nil?` or `!`: a value of it is true or false, so it is written as
    # bool.
    LOGIC = /<%[^%]*%>/ #: Regexp

    # The decisions for the methods, from the results of one round.
    # in_blocks holds the places ("path:line") of the defs written in a
    # block, and unfollowed those of the defs that read a local the checker
    # does not follow (Reassigned).
    #
    # A family of overrides gets one result type or none: the checker
    # does not hold an override to the method it overrides, so a caller
    # that reaches a subclass's method through the superclass's type would
    # get a value of another type. Each member gets its type only when
    # every member gets the same one.
    # @rbs methods: Array[Method]
    # @rbs results: Array[Result]
    #
    # readers maps each of Ruby's own attribute readers that a checked file
    # leaves in place, by owner and name, to the instance variable it
    # returns, and variables are the round's decisions of those: such a
    # reader has no def for the checker to read, and returns its variable.
    #
    # forwards maps a method that calls another and returns its result,
    # with no def the checker reads, to the method it calls: Rails'
    # helper_method writes `controller.send(:name, ...)` into the
    # controller's HelperMethods module. It gets the type decided for the
    # method it calls, family included. unforwarded maps such a method to
    # why it is not followed, as where the app holds a helper_method that
    # nobody checked.
    #
    # class_forwards maps a class method that calls the instance method of
    # its class and returns its result, with no def the checker reads, to
    # that instance method: Active Support writes such a class method on a
    # subclass of CurrentAttributes for each instance method it defines.
    # class_unforwarded maps such a method to why it is not followed.
    #
    # delegations are the methods delegate makes. Each gets the type
    # decided for the method it calls on its target's class, where the
    # target is a method or an instance variable of its owner whose type is
    # one class, with nil where allow_nil says the delegate returns nil
    # for a nil target. undelegated is why none is followed, as where the
    # app holds a delegate that nobody checked. written gives the result
    # type sigfactory writes for a model's reader, by owner and name, as
    # an association's or a column's: a target or a called method with no
    # decision of its own takes it. nil_answers names the
    # methods nil answers: a nil target gets such a call, so its delegate
    # stays untyped.
    # @rbs in_blocks: Array[String]
    # @rbs unfollowed: Array[String]
    # @rbs readers: Hash[[String, String], String]
    # @rbs variables: Array[Variable]
    # @rbs forwards: Hash[[String, String], [String, String]]
    # @rbs unforwarded: Hash[[String, String], String]
    # @rbs class_forwards: Hash[[String, String], [String, String]]
    # @rbs class_unforwarded: Hash[[String, String], String]
    # @rbs delegations: Array[Delegation]
    # @rbs undelegated: String?
    # @rbs nil_answers: Set[String]
    # @rbs written: Hash[[String, String], String]
    #
    # aliases maps a method that an alias makes, by owner, name, and
    # whether it is a singleton method, to the name of the def of its owner
    # it copies, where the text settles that (Outline.aliases). It has no
    # def for the checker to read, and returns what that def returns.
    # @rbs aliases: Hash[[String, String, bool], String]
    #: (Array[Method], Array[Result], ?in_blocks: Array[String], ?unfollowed: Array[String], ?readers: Hash[[String, String], String], ?variables: Array[Variable], ?forwards: Hash[[String, String], [String, String]], ?unforwarded: Hash[[String, String], String], ?class_forwards: Hash[[String, String], [String, String]], ?class_unforwarded: Hash[[String, String], String], ?delegations: Array[Delegation], ?undelegated: String?, ?nil_answers: Set[String], ?written: Hash[[String, String], String], ?aliases: Hash[[String, String, bool], String]) -> Array[Decision]
    def self.decide(methods, results, in_blocks: [], unfollowed: [], readers: {}, variables: [], forwards: {}, unforwarded: {}, class_forwards: {}, class_unforwarded: {}, delegations: [], undelegated: nil, nil_answers: Set.new, written: {}, aliases: {})
      read = results.group_by { [_1.owner, _1.name, _1.singleton] }
      held = variables.to_h { [[_1.owner, _1.name], _1] } #: Hash[[String, String], Variable]
      blocks = in_blocks.to_set
      reassigned = unfollowed.to_set
      decided = methods.filter_map do |method|
        next if method.declared || method.overloaded || (method.name == "initialize" && !method.singleton)

        type, reason = verdict(method, read.fetch([method.owner, method.name, method.singleton], []), blocks, readers:, variables: held, unfollowed: reassigned)
        [method, Decision.new(owner: method.owner, name: method.name, singleton: method.singleton, type: type, reason: reason, pure: false)]
      end #: Array[[Method, Decision]]
      types = decided.to_h { |pair| [[pair[0].owner, pair[0].name, pair[0].singleton], pair[1].type] } #: Hash[[String, String, bool], String?]
      kept = decided.map do |pair|
        method = pair[0]
        decision = pair[1]
        next decision if method.family.empty? || decision.type.nil?

        family = [method.owner, *method.family].sort
        agreed = family.map { types[[_1, method.name, method.singleton]] }
        next decision if agreed.none?(&:nil?) && agreed.uniq.size == 1

        decision.with(type: nil, reason: "the methods of its family (#{family.join(", ")}) do not all get one result type, so sigfactory leaves its result untyped")
      end #: Array[Decision]
      return kept if forwards.empty? && unforwarded.empty? && class_forwards.empty? && class_unforwarded.empty? && delegations.empty? && aliases.empty?

      final = kept.to_h { [[_1.owner, _1.name, _1.singleton], _1] } #: Hash[[String, String, bool], Decision]
      # An alias returns what the def it copies returns. That def is a def
      # of the same owner, so its decision is already final here, family
      # included; an alias of an alias names the def itself.
      # An alias that overrides a method a signature declares keeps that
      # method's reason: the declared result was not checked against the
      # def's.
      overriding = methods.select(&:library).to_set { [_1.owner, _1.name, _1.singleton] }
      aliased = kept.map do |decision|
        key = [decision.owner, decision.name, decision.singleton] #: [String, String, bool]
        copied = aliases[key]
        next decision if copied.nil? || read.key?(key) || overriding.include?(key)

        target = final.fetch([decision.owner, copied, decision.singleton], nil)
        next decision.with(type: nil, reason: "it is an alias of #{copied}, for which sigfactory decides no type, so sigfactory leaves its result untyped") unless target
        next decision.with(type: target.type, reason: nil, pure: target.pure) if target.type

        decision.with(type: nil, reason: "it is an alias of #{copied}, which stays untyped: #{target.reason}")
      end #: Array[Decision]
      final = aliased.to_h { [[_1.owner, _1.name, _1.singleton], _1] } #: Hash[[String, String, bool], Decision]
      made = delegations.to_h { [[_1.owner, _1.name], _1] } #: Hash[[String, String], Delegation]
      followed = aliased.map do |decision|
        key = [decision.owner, decision.name]
        next decision if decision.singleton || read.key?([decision.owner, decision.name, false]) || made.key?(key)

        if (why = unforwarded[key])
          next decision.with(type: nil, reason: "#{why}, so sigfactory leaves its result untyped")
        end
        target = forwards.fetch(key, nil) or next decision
        forwarded(decision, target, final.fetch([target[0], target[1], false], nil))
      end #: Array[Decision]
      # A delegate can call another delegate, so each pass settles one
      # more link of a chain, and a chain is no longer than the list.
      passes = 0
      while passes <= made.size
        passes += 1
        final = followed.to_h { [[_1.owner, _1.name, _1.singleton], _1] }
        before = followed
        followed = followed.map do |decision|
          delegation = made[[decision.owner, decision.name]]
          next decision if delegation.nil? || decision.singleton || read.key?([decision.owner, decision.name, false])
          next decision.with(type: nil, reason: "#{undelegated}, so sigfactory leaves its result untyped") if undelegated

          delegated(decision, delegation, final, held, nil_answers, written)
        end #: Array[Decision]
        passes = made.size + 1 if followed == before
      end
      # A class method follows its instance method once that one has its
      # final type, a forward's or a delegate's included.
      unless class_forwards.empty? && class_unforwarded.empty?
        final = followed.to_h { [[_1.owner, _1.name, _1.singleton], _1] }
        followed = followed.map do |decision|
          key = [decision.owner, decision.name]
          next decision unless decision.singleton && !read.key?([decision.owner, decision.name, true])
          next decision.with(type: nil, reason: "#{class_unforwarded[key]}, so sigfactory leaves its result untyped") if class_unforwarded.key?(key)

          target = class_forwards.fetch(key, nil) or next decision
          forwarded(decision, target, final.fetch([target[0], target[1], false], nil))
        end #: Array[Decision]
      end
      changed = followed.zip(kept).filter_map { |now, before| now unless now == before }.to_set
      return followed if changed.empty?

      # A method that a forward or a delegate typed answers for its family
      # as any other does.
      types = followed.to_h { [[_1.owner, _1.name, _1.singleton], _1.type] } #: Hash[[String, String, bool], String?]
      families = methods.to_h { [[_1.owner, _1.name, _1.singleton], _1.family] } #: Hash[[String, String, bool], Array[String]]
      followed.map do |decision|
        family = families.fetch([decision.owner, decision.name, decision.singleton], [])
        next decision if family.empty? || decision.type.nil? || !changed.include?(decision)

        members = [decision.owner, *family].sort
        agreed = members.map { types[[_1, decision.name, decision.singleton]] }
        next decision if agreed.none?(&:nil?) && agreed.uniq.size == 1

        decision.with(type: nil, reason: "the methods of its family (#{members.join(", ")}) do not all get one result type, so sigfactory leaves its result untyped")
      end
    end

    # One class named from the root, as a type prints it, with whether nil
    # is beside it: `::Parcel`, `::Parcel?`, `::Parcel | nil`.
    TARGET = /\A(::[A-Z]\w*(?:::[A-Z]\w*)*)(\?| \| nil)?\z/ #: Regexp

    # What a delegate returns: what the method it calls returns on its
    # target's class, or untyped with why.
    # @rbs decision: Decision
    # @rbs delegation: Delegation
    # @rbs decisions: Hash[[String, String, bool], Decision]
    # @rbs variables: Hash[[String, String], Variable]
    # @rbs nil_answers: Set[String]
    # @rbs written: Hash[[String, String], String]
    #: (Decision, Delegation, Hash[[String, String, bool], Decision], Hash[[String, String], Variable], Set[String], ?Hash[[String, String], String]) -> Decision
    def self.delegated(decision, delegation, decisions, variables, nil_answers, written = {})
      left = "so sigfactory leaves its result untyped"
      owner = delegation.owner
      to = delegation.to
      calls = "it calls #{delegation.method} on #{to}"
      untyped = ->(why) { decision.with(type: nil, reason: "#{calls}, #{why}, #{left}", pure: false) }
      # Reading an instance variable, a model's reader sigfactory writes,
      # or a pure delegate changes nothing, so the delegate is pure when
      # both its target and the method it calls are.
      steady = true
      target =
        if to.match?(/\A@[a-z_]\w*\z/)
          found = variables[[owner, to]] or return untyped.("for which sigfactory decides no type")
          found.type or return untyped.("which stays untyped: #{found.reason}")
        elsif to.match?(/\A[a-z_]\w*[?!]?\z/)
          found = decisions.fetch([owner, to, false], nil)
          if found
            steady = found.pure
            found.type or return untyped.("and #{owner}##{to} stays untyped: #{found.reason}")
          else
            written[[owner, to]] or return untyped.("and sigfactory decides no type for #{owner}##{to}")
          end
        else
          return untyped.("which is no method or instance variable of #{owner}")
        end
      matched = TARGET.match(target) or return untyped.("whose type is #{target}, not one class")
      klass = matched[1].to_s
      nilable = !matched[2].nil?
      return untyped.("which can be nil, and the text does not settle what the delegate does then") if nilable && delegation.allow_nil.nil?
      return untyped.("which can be nil, and nil answers #{delegation.method} itself") if nilable && nil_answers.include?(delegation.method)

      called = decisions.fetch([klass, delegation.method, false], nil)
      type =
        if called
          steady &&= called.pure
          called.type or return untyped.("and #{klass}##{delegation.method} stays untyped: #{called.reason}")
        else
          written[[klass, delegation.method]] or return untyped.("and sigfactory decides no type for #{klass}##{delegation.method}")
        end
      # Without allow_nil a nil target raises, so only allow_nil adds nil.
      type = "#{type} | nil" if nilable && delegation.allow_nil && !type.split(" | ").include?("nil") && !type.end_with?("?")
      decision.with(type: type, reason: nil, pure: steady)
    end

    # A method that calls another and returns its result gets the type of
    # the one it calls, or untyped for that one's reason.
    # @rbs decision: Decision
    # @rbs target: [String, String]
    # @rbs called: Decision?
    #: (Decision, [String, String], Decision?) -> Decision
    def self.forwarded(decision, target, called)
      name = "#{target[0]}##{target[1]}"
      left = "so sigfactory leaves its result untyped"
      return decision.with(type: nil, reason: "it returns what #{name} returns, for which sigfactory decides no type, #{left}") unless called
      return decision.with(type: called.type, reason: nil) if called.type

      decision.with(type: nil, reason: "it returns what #{name} returns, which stays untyped: #{called.reason}")
    end

    # Ruby's own attribute reader returns its instance variable, so its
    # result is the type decided for the variable, or untyped for the
    # variable's reason.
    # @rbs method: Method
    # @rbs variable: String
    # @rbs variables: Hash[[String, String], Variable]
    #: (Method, String, Hash[[String, String], Variable]) -> [String?, String?]
    def self.reader(method, variable, variables)
      left = "so sigfactory leaves its result untyped"
      found = variables.fetch([method.owner, variable], nil)
      return [nil, "it is Ruby's attribute reader of #{variable}, for which sigfactory decides no type, #{left}"] unless found
      return [found.type, nil] if found.type

      [nil, "it is Ruby's attribute reader of #{variable}, which stays untyped: #{found.reason}"]
    end

    # @rbs method: Method
    # @rbs defs: Array[Result]
    # @rbs blocks: Set[String]
    # @rbs readers: Hash[[String, String], String]
    # @rbs variables: Hash[[String, String], Variable]
    # @rbs unfollowed: Set[String]
    #: (Method, Array[Result], Set[String], ?readers: Hash[[String, String], String], ?variables: Hash[[String, String], Variable], ?unfollowed: Set[String]) -> [String?, String?]
    def self.verdict(method, defs, blocks, readers: {}, variables: {}, unfollowed: Set.new)
      left = "so sigfactory leaves its result untyped"
      if method.library
        overridden = "#{method.library}#{method.singleton ? "." : "#"}#{method.name}"
        bounds = method.bounds
        return [nil, "it overrides #{overridden}, whose result a signature or a shipped contract gives, #{left}"] unless bounds

        # A caller that reaches the method through the library's type gets
        # what the declaration says, and one that reaches it through the
        # app's class gets what the body gives. Both hold when every arm
        # of the body's type is one the declaration's result holds, for
        # each overload a caller may pick.
        type, reason = verdict(method.with(library: nil, bounds: nil), defs, blocks, readers:, variables:, unfollowed:)
        return [type, reason] unless type
        return [type, nil] if bounds.all? { fits?(type, _1) }

        return [nil, "its result would be `#{type}`, which the result of #{overridden} does not hold for every overload, #{left}"]
      end
      return reader(method, readers.fetch([method.owner, method.name]), variables) if defs.empty? && !method.singleton && readers.key?([method.owner, method.name])
      return [nil, "the checker read no def of it, as with define_method or a file the check does not read, #{left}"] if defs.empty?
      return [nil, "the app's files define it #{defs.size} times, #{left}"] if defs.size > 1

      found = defs.fetch(0)
      place = "#{found.path}:#{found.line}"
      return [nil, "it is defined in a block at #{place}, which Ruby may run more than once or never, #{left}"] if blocks.include?(place)
      # The checker keeps a local at the type of its first write past a
      # write in a block, a loop, a rescue, or an ensure, without a word, so
      # the type it gives the body may be wrong.
      if unfollowed.include?(place)
        return [nil, "a local it reads is written again in a block, a lambda, a loop, a rescue, or an ensure (the def at #{place}), a write the checker does not follow, #{left}"]
      end

      # The write alone says nothing about a truthy old value. For a
      # single integer memo, require the variable decision for this
      # receiver to cover both the first call and all later reads.
      if !method.singleton && found.body == "untyped" && found.returns.empty?
        memo = /\A(@[a-z_]\w*)[ \t]*\|\|=[ \t]*[0-9]+\z/.match(found.body_text.to_s)
        if memo
          previous = variables[[method.owner, memo[1].to_s]]&.type
          return ["::Integer", nil] if ["::Integer", "::Integer | nil", "nil | ::Integer", "::Integer?"].include?(previous.to_s)
        end
      end

      ending = found.body_text ? "the value its body ends with (`#{found.body_text}`)" : "the value its body ends with"
      ends = found.body == "bot" ? [] : [[ending, found.body]] #: Array[[String, String]]
      values = ends + found.returns.map { ["a value it returns", _1] } #: Array[[String, String]]
      return [nil, "its body never returns a value (the def at #{place}), #{left}"] if values.empty?

      values.each do |value|
        refusal = unwritten(value[1]) or next
        input = found.input
        why = input && value[0] == ending ? " because the #{input} is untyped" : ""
        return [nil, "#{value[0]} is #{refusal}#{why} (the def at #{place}), #{left}"]
      end
      type = union(values.map(&:last))
      return [nil, "its result would be `#{type}`: #{KEYS_LOST} (the def at #{place}), #{left}"] if found.built && keys_lost?(type)

      typed(type, "its result", " (the def at #{place}), #{left}")
    end

    # The variables of the classes, from the writes of one round. declared
    # holds the variables (owner, name) a signature already declares, and
    # modules the owners that are modules. settled holds the variables
    # (owner, name) that every way into a method that reads them writes
    # first, as Assigned reads it: a before callback of an action, or each
    # call of a private method. Those get no nil for a read before a write.
    # related gives, for an owner, the other classes of the app's whose
    # instances run its methods or whose methods its instances run: the
    # classes it inherits from and the ones that inherit from it. A
    # variable that one of those writes too is one variable of two
    # classes, and is left out. ancestors gives, for an owner, the classes
    # of the app's it inherits from. Where the caller gives them, such a
    # variable is one variable of the family instead: the topmost class
    # that writes it gets the one type for every write below it, with
    # nil, since a class below may read it before any write, and a class
    # below gets no type of its own, so it reads the one it inherits.
    # reads gives, for each write, the variables its value reads, by path,
    # line, the name written, and the name read, and before the variables
    # the last round decided. Variables whose writes read each other, as
    # `@copy = @user.dup` and `@user = @copy` do, or one that reads itself,
    # form a cycle, and the rounds look for its least fixpoint: a write
    # that reads a variable of its cycle with no type yet is left out, so
    # the cycle starts from what its other writes give, not from untyped.
    # Once the variable it reads has a type, it counts as any other
    # write, and an untyped one keeps the variable untyped, which reaches
    # the rest of the cycle in the rounds after. A variable all of whose
    # writes wait so is untyped with NO_WRITE_TYPED, which the next round
    # reads as no type yet.
    # @rbs assignments: Array[Assignment]
    # @rbs declared: Array[[String, String]]
    # @rbs modules: Array[String]
    # @rbs attributes: Array[[String, String]]
    # @rbs settled: Array[[String, String]]
    # @rbs related: Hash[String, Array[String]]
    # @rbs reads: Array[[String, Integer, String, String]]
    # @rbs before: Array[Variable]
    # @rbs unchecked: Hash[String, String]
    # @rbs ancestors: Hash[String, Array[String]]?
    # hosted, where the caller gives it, is what is known of the classes
    # and modules (a research switch, `SIGFACTORY_MODULE_VARIABLES=1`). A
    # module's variable lives on the objects of the classes that mix the
    # module in, so its writes are every write that can land on such an
    # object (Receivers.shared?), the module's own and its hosts' alike,
    # with nil, since a host may read it before any write. A class's
    # variable takes the writes of the modules that can land on it too.
    # Without it, a module's variable stays untyped.
    # @rbs hosted: Receivers::Hierarchy?
    # mixins, where the caller gives it, says which modules each class mixes
    # in: a def of such a module, or of a module it mixes in, writes on the
    # class's objects, so a class's variable takes those writes too.
    # @rbs mixins: Receivers::Hierarchy?
    #: (Array[Assignment], ?declared: Array[[String, String]], ?modules: Array[String], ?settled: Array[[String, String]], ?related: Hash[String, Array[String]], ?attributes: Array[[String, String]], ?reads: Array[[String, Integer, String, String]], ?before: Array[Variable], ?unchecked: Hash[String, String], ?ancestors: Hash[String, Array[String]]?, ?hosted: Receivers::Hierarchy?, ?mixins: Receivers::Hierarchy?) -> Array[Variable]
    def self.variables(assignments, declared: [], modules: [], settled: [], related: {}, attributes: [], reads: [], before: [], unchecked: {}, ancestors: nil, hosted: nil, mixins: nil)
      known = declared.to_set
      within = modules.to_set
      external = attributes.to_set
      first = settled.to_set
      reading = reading_of(reads)
      decisions = before.to_h { [[_1.owner, _1.name], _1] } #: Hash[[String, String], Variable]
      writers = assignments.group_by(&:name).transform_values { |writes| writes.map { _1.owner.to_s }.to_set }
      cycles = cycles_of(assignments, reading)
      grouped = assignments.group_by { [_1.owner.to_s, _1.name] }
      grouped.filter_map do |_key, writes|
        owner = writes.fetch(0).owner.to_s
        name = writes.fetch(0).name
        next if owner.empty? || known.include?([owner, name])

        family = false
        if ancestors
          up = ancestors.fetch(owner, [])
          # The topmost class that writes it holds the family's one type.
          next if up.any? { writers.fetch(name).include?(_1) }

          below = (related.fetch(owner, []) - up).select { writers.fetch(name).include?(_1) }.sort
          family = !below.empty?
          writes = writes + below.flat_map { grouped.fetch([_1, name]) }
          shared = nil
        else
          shared = related.fetch(owner, []).sort.find { writers.fetch(name).include?(_1) }
        end
        in_module = within.include?(owner)
        writer = nil #: String?
        # RBS refuses a variable that a module declares where a class
        # reaches the module along two paths, as a view class does a helper
        # through two HelperMethods modules (InstanceVariableDuplicationError),
        # so only a module with one path from one class gets a type.
        two_paths = hosted && in_module && !one_path?(hosted, owner.delete_prefix("::"))
        if hosted && !two_paths
          # A module's variable takes every write that can land on a host's
          # object; a class's takes the modules' writes that can land on it.
          # A class takes the writes of the modules it or a class of its
          # lineage mixes in. Receivers.shared? would also count a module
          # that an unknown subclass might mix in, which every class above
          # a library's has; the rounds never counted those for a class,
          # and the switch keeps that as it was.
          mixed = in_module ? Set.new : mixed_modules(hosted, [owner, *related.fetch(owner, [])].map { _1.delete_prefix("::") })
          landing = assignments.select do |write|
            other = write.owner.to_s
            next false unless write.name == name && !other.empty?

            in_module ? Receivers.shared?(hosted, owner.delete_prefix("::"), other.delete_prefix("::")) : within.include?(other) && mixed.include?(other.delete_prefix("::"))
          end
          writes = (writes + landing).uniq
          writer = external.find { |klass, variable| variable == name && Receivers.shared?(hosted, owner.delete_prefix("::"), klass.delete_prefix("::")) }&.first
          # A host may read a module's variable before any write.
          family ||= in_module
          in_module = false
        end
        if mixins && !hosted && !in_module
          lineage = [owner, *related.fetch(owner, [])].map { _1.delete_prefix("::") }
          mixed = mixed_modules(mixins, lineage)
          landing = assignments.select { |write| write.name == name && within.include?(write.owner.to_s) && mixed.include?(write.owner.to_s.delete_prefix("::")) }
          writes = (writes + landing).uniq
          # An attribute writer of such a module stores other values too.
          writer = mixed.map { "::#{_1}" }.find { external.include?([_1, name]) }
        end
        writer ||= [owner, *related.fetch(owner, [])].find { external.include?([_1, name]) }
        # A file the checker gave no answer for may write it with any value.
        unread = unchecked.fetch(name, nil)
        type, reason = if two_paths
                         [nil, "a module writes it, and a class may mix the module in along more than one path, where RBS refuses a variable the module declares, so sigfactory leaves it untyped"]
                       elsif unread
                         [nil, "#{unread} names it, and the checker gave no answer for that file, so sigfactory leaves it untyped"]
                       elsif writer
                         [nil, "an attribute writer on #{writer} can store other values in #{name}, so sigfactory leaves it untyped"]
                       elsif shared
                         [nil, "#{shared}, which shares the instances of #{owner} through inheritance, writes it too, so sigfactory leaves it untyped"]
                       else
                         later = waiting(writes, [owner, *related.fetch(owner, [])], reading, cycles, decisions)
                         variable(writes, in_module, !family && first.include?([owner, name]), later: later)
                       end
        Variable.new(owner: owner, name: name, type: type, reason: reason)
      end.sort_by { [_1.owner, _1.name] }
    end

    # Whether one class mixes the module in, along one path: one host, a
    # class or a module that is so itself.
    # @rbs hierarchy: Receivers::Hierarchy
    # @rbs name: String
    # @rbs seen: Set[String]
    #: (Receivers::Hierarchy, String, ?Set[String]) -> bool
    def self.one_path?(hierarchy, name, seen = Set.new)
      return false unless seen.add?(name)

      hosts = hierarchy.hosts.fetch(name, [])
      return false unless hosts.size == 1

      host = hosts.fetch(0)
      return true if hierarchy.parents.key?(host) || hierarchy.views.include?(host)

      hierarchy.modules.include?(host) && one_path?(hierarchy, host, seen)
    end

    # The modules the classes mix in, and the modules those mix in.
    # @rbs hierarchy: Receivers::Hierarchy
    # @rbs classes: Array[String]
    #: (Receivers::Hierarchy, Array[String]) -> Set[String]
    def self.mixed_modules(hierarchy, classes)
      found = Set.new #: Set[String]
      queue = classes.flat_map { hierarchy.mixins.fetch(_1, []) }
      while (name = queue.pop)
        queue.concat(hierarchy.mixins.fetch(name, [])) if found.add?(name)
      end
      found
    end

    # A callback writes on the controller that runs it. Count all writes
    # that can reach that receiver, even those in another module or a
    # subclass. An answer on the module remains separate. With ancestors,
    # as in variables, a class whose ancestor also runs such a callback for
    # the name declares none: the ancestor's row holds the family's type.
    # A write of a cycle waits as in variables.
    # @rbs decisions: Array[Variable]
    # @rbs assignments: Array[Assignment]
    # @rbs concerns: Array[Assigned::Concern]
    # @rbs hierarchy: Receivers::Hierarchy
    # @rbs declared: Array[[String, String]]
    # @rbs attributes: Array[[String, String]]
    # @rbs unchecked: Hash[String, String]
    # @rbs ancestors: Hash[String, Array[String]]?
    # @rbs reads: Array[[String, Integer, String, String]]
    # @rbs before: Array[Variable]
    #: (Array[Variable], Array[Assignment], Array[Assigned::Concern], Receivers::Hierarchy, Array[[String, String]], ?attributes: Array[[String, String]], ?unchecked: Hash[String, String], ?ancestors: Hash[String, Array[String]]?, ?reads: Array[[String, Integer, String, String]], ?before: Array[Variable]) -> Array[Variable]
    def self.with_concerns(decisions, assignments, concerns, hierarchy, declared, attributes: [], unchecked: {}, ancestors: nil, reads: [], before: [])
      return decisions if concerns.empty?

      rows = decisions.to_h { |row| [[row.owner, row.name], row] } #: Hash[[String, String], Variable]
      by_name = assignments.group_by(&:name)
      reading = reading_of(reads)
      cycles = cycles_of(assignments, reading)
      last = before.to_h { [[_1.owner, _1.name], _1] } #: Hash[[String, String], Variable]
      run = concerns.to_set { [_1.owner, _1.name] }
      concerns.group_by { [_1.owner, _1.name] }.each_value do |callbacks|
        owner = callbacks.fetch(0).owner
        name = callbacks.fetch(0).name
        next if declared.include?([owner, name])

        if ancestors&.fetch(owner, [])&.any? { run.include?([_1, name]) }
          rows.delete([owner, name])
          next
        end

        writes = by_name.fetch(name, []).select do |write|
          writer = write.owner
          !writer || Receivers.shared?(hierarchy, owner.delete_prefix("::"), writer.delete_prefix("::"))
        end
        missing = callbacks.find do |callback|
          writes.none? do |write|
            write.owner == callback.source && write.path == callback.path && write.line == callback.line && write.within == callback.method_name
          end
        end
        # A callback cannot rule out a later write the checker never saw.
        writer = attributes.find do |klass, variable|
          variable == name && Receivers.shared?(hierarchy, owner.delete_prefix("::"), klass.delete_prefix("::"))
        end
        unread = unchecked.fetch(name, nil)
        reason = if unread
                   "#{unread} names it, and the checker gave no answer for that file, so sigfactory leaves it untyped"
                 elsif writer
                   "an attribute writer on #{writer.first} can store other values in #{name}, so sigfactory leaves it untyped"
                 end
        reason ||= callbacks.find { _1.reason }&.reason
        reason ||= "the checker gave no write at #{missing.path}:#{missing.line}, so sigfactory leaves it untyped" if missing
        # Keep the location of an untyped write even when a filter
        # would also prevent us from relying on the callback.
        later = waiting(writes, [owner], reading, cycles, last)
        type, why = writes.empty? ? [nil, reason] : variable(writes, false, true, later: later)
        if reason
          type = nil
          why ||= reason
        end
        rows[[owner, name]] = Variable.new(owner:, name:, type:, reason: why)
      end
      rows.values.sort_by { [_1.owner, _1.name] }
    end

    # The variables each write reads, by path, line, and the name written.
    # @rbs reads: Array[[String, Integer, String, String]]
    #: (Array[[String, Integer, String, String]]) -> Hash[[String, Integer, String], Array[String]]
    def self.reading_of(reads)
      reading = {} #: Hash[[String, Integer, String], Array[String]]
      reads.each { |path, line, written, read| (reading[[path, line, written]] ||= []) << read }
      reading
    end

    # The writes that wait: each reads a variable of its cycle that has no
    # type yet, on the owner, a class the caller names, or the writer.
    # One the last round left untyped for a reason of its own counts.
    # @rbs writes: Array[Assignment]
    # @rbs owners: Array[String]
    # @rbs reading: Hash[[String, Integer, String], Array[String]]
    # @rbs cycles: Hash[String, Set[String]]
    # @rbs decisions: Hash[[String, String], Variable]
    #: (Array[Assignment], Array[String], Hash[[String, Integer, String], Array[String]], Hash[String, Set[String]], Hash[[String, String], Variable]) -> Array[Assignment]
    def self.waiting(writes, owners, reading, cycles, decisions)
      writes.select do |write|
        reading.fetch([write.path, write.line, write.name], []).any? do |read|
          next false unless cycles.fetch(write.name, Set.new).include?(read)

          row = [*owners, write.owner.to_s].filter_map { decisions[[_1, read]] }.first
          row.nil? || (row.type.nil? && row.reason == NO_WRITE_TYPED)
        end
      end
    end

    # The reason a variable of a cycle keeps while no write gets a type.
    NO_WRITE_TYPED = "no write was typed: each write reads a variable of its cycle that no write from outside the cycle types, so sigfactory leaves it untyped" #: String

    # For each variable name, the names of the variables in its cycle: the
    # ones its writes read, directly or through other writes, that read it
    # back. A variable that reads itself is in its own cycle.
    # @rbs assignments: Array[Assignment]
    # @rbs reading: Hash[[String, Integer, String], Array[String]]
    #: (Array[Assignment], Hash[[String, Integer, String], Array[String]]) -> Hash[String, Set[String]]
    def self.cycles_of(assignments, reading)
      written = assignments.to_set(&:name)
      edges = {} #: Hash[String, Set[String]]
      assignments.each do |write|
        reading.fetch([write.path, write.line, write.name], []).each do |read|
          (edges[write.name] ||= Set.new) << read if written.include?(read)
        end
      end
      reached = edges.keys.to_h do |from|
        seen = Set.new #: Set[String]
        queue = edges.fetch(from).to_a
        while (name = queue.pop)
          queue.concat(edges.fetch(name, Set.new).to_a) if seen.add?(name)
        end
        [from, seen]
      end
      reached.to_h { |from, seen| [from, seen.select { reached.fetch(_1, Set.new).include?(from) }.to_set] }
    end

    # @rbs writes: Array[Assignment]
    # @rbs in_module: bool
    # @rbs settled: bool
    # @rbs later: Array[Assignment]
    #: (Array[Assignment], bool, bool, ?later: Array[Assignment]) -> [String?, String?]
    def self.variable(writes, in_module, settled, later: [])
      left = "so sigfactory leaves it untyped"
      return [nil, "a module writes it, and each class that includes the module holds its own, #{left}"] if in_module

      writes = writes.sort_by { [_1.path, _1.line] }
      outside = writes.find { _1.within.nil? || _1.singleton }
      return [nil, "it is written outside an instance method at #{outside.path}:#{outside.line}, #{left}"] if outside

      # A cycle that no write from outside it types has nothing to start from.
      return [nil, NO_WRITE_TYPED] if !writes.empty? && later.size == writes.size

      writes -= later
      writes.each do |write|
        reason = write_reason(write) or next
        return [nil, reason]
      end
      types = writes.map(&:type)
      lost = writes.find { _1.built && keys_lost?(_1.type) }
      return [nil, "the value written at #{lost.path}:#{lost.line} is `#{lost.type}`: #{KEYS_LOST}, #{left}"] if lost

      # Only Assigned sees whether a write in initialize can be skipped.
      types << "nil" unless settled
      typed(union(types), "its type", ", #{left}")
    end

    # @rbs write: Assignment
    #: (Assignment) -> String?
    def self.write_reason(write)
      refusal = unwritten(write.type) or return
      input = write.input ? " (first unknown: `#{write.input}`)" : ""
      "the value written at #{write.path}:#{write.line} is #{refusal}#{input}, so sigfactory leaves it untyped"
    end

    # An open hierarchy keeps possible writes in the type decision. Only
    # a write on this class or in its actual callback can explain it by
    # name. Do this after convergence: reasons also take part in a round.
    # @rbs variables: Array[Variable]
    # @rbs assignments: Array[Assignment]
    # @rbs concerns: Array[Assigned::Concern]
    #: (Array[Variable], Array[Assignment], Array[Assigned::Concern]) -> Array[Variable]
    def self.explain_concerns(variables, assignments, concerns)
      return variables if concerns.empty?

      by_name = assignments.group_by(&:name)
      by_owner = concerns.group_by { [_1.owner, _1.name] }
      variables.map do |row|
        callbacks = by_owner[[row.owner, row.name]]
        next row if row.type || !row.reason || !callbacks

        writes = by_name.fetch(row.name, []).select { _1.within && !_1.singleton }
        next row unless writes.any? { write_reason(_1) == row.reason }

        reasons = writes.filter_map do |write|
          next unless write.owner == row.owner || callbacks.any? do |callback|
            callback.source == write.owner && callback.method_name == write.within &&
              callback.path == write.path && callback.line == write.line
          end

          write_reason(write)
        end.uniq
        next row if reasons.include?(row.reason)

        reason = reasons.one? ? reasons.fetch(0) : "the checker cannot tell which write reaches #{row.owner}, so sigfactory leaves it untyped"
        row.with(reason: reason)
      end
    end

    # Whether a round changed nothing: the same decisions, variables, and
    # parameters, in any order.
    # @rbs before: Decisions
    # @rbs after: Decisions
    #: (Decisions, Decisions) -> bool
    def self.settled?(before, after)
      before.methods.to_set == after.methods.to_set && before.variables.to_set == after.variables.to_set &&
        before.parameters.to_set == after.parameters.to_set
    end

    # The type, or nil and the reason when RBS cannot read it: the checker
    # prints some types it keeps for itself.
    # @rbs type: String
    # @rbs what: String
    # @rbs tail: String
    #: (String, String, String) -> [String?, String?]
    def self.typed(type, what, tail)
      RBS::Parser.parse_type(type, require_eof: true)
      [type, nil]
    rescue RBS::ParsingError
      [nil, "#{what} would be `#{type}`, which RBS cannot read#{tail}"]
    end

    # Why a hash the code builds with its keys written out is not typed by
    # what the checker gives it. The checker widens such a hash to
    # Hash[Symbol, X], which is true but refuses the keyword and record
    # calls the code makes with it, as a model's create(attributes) does.
    KEYS_LOST = "the checker does not keep the keys of this hash, and that type would refuse the keyword calls the code makes with it" #: String
    
    # Whether an arm of the type is a hash keyed by Symbol, as the checker
    # gives a literal or a merge of one once it widens the keys.
    # @rbs type: String
    #: (String) -> bool
    def self.keys_lost?(type) = arms(type).any? { _1.start_with?("::Hash[::Symbol,") }
    
    # Why the type may not be written, as the words a reason ends with, or
    # nil when it may.
    # @rbs type: String
    #: (String) -> String?
    def self.unwritten(type)
      arms = arms(type)
      return "untyped" if arms.include?("untyped")

      bad = arms.find { UNWRITTEN.include?(_1) }
      bad && "#{bad}, which sigfactory does not write as a type"
    end

    # The union of the types, the same whatever order they come in, with
    # each arm once and nil last.
    # @rbs types: Array[String]
    #: (Array[String]) -> String
    def self.union(types)
      arms = types.flat_map { arms(_1) }.map { _1.gsub(LOGIC, "bool") }.uniq
      nil_arm = arms.delete("nil")
      arms = arms.sort.map { _1.start_with?("^") ? "(#{_1})" : _1 }
      arms << "nil" if nil_arm
      arms.join(" | ")
    end

    # The arms of a union as Steep prints it, split where a bar stands
    # outside brackets, braces, parentheses, and string literals. A proc
    # type is one arm: its own result may be a union.
    # @rbs type: String
    #: (String) -> Array[String]
    def self.arms(type)
      text = type.strip
      text = text[1...-1].to_s.strip while wrapped?(text)
      return [text] if text.start_with?("^")

      arms = [] #: Array[String]
      depth = 0
      quote = nil #: String?
      start = 0
      text.each_char.with_index do |char, index|
        if quote
          quote = nil if char == quote
        elsif char == '"' || char == "'"
          quote = char
        elsif "([{".include?(char)
          depth += 1
        elsif ")]}".include?(char)
          depth -= 1
        elsif char == "|" && depth.zero?
          arms << text[start...index].to_s.strip
          start = index + 1
        end
      end
      arms << text[start..].to_s.strip
      arms.flat_map { _1 == text ? [_1] : arms(_1) }
    end

    # Whether each arm of the type is one the arms of a declared result
    # hold: the same arm, true or false where it holds bool, bool where it
    # holds both, a literal where it holds the literal's class, or a
    # generic class where it holds the class with each argument the same
    # or untyped. A
    # declared untyped holds anything. A subclass is not looked up, so an
    # Integer under a Numeric does not count.
    # @rbs type: String
    # @rbs bound: Array[String]
    #: (String, Array[String]) -> bool
    def self.fits?(type, bound)
      return true if bound.include?("untyped")

      arms(type).map { _1.gsub(LOGIC, "bool") }.all? do |arm|
        next true if bound.include?(arm)
        next bound.include?("bool") if %w[true false].include?(arm)
        next bound.include?("true") && bound.include?("false") if arm == "bool"

        literal = LITERAL_CLASSES.find { |pattern, _| arm.match?(pattern) }
        next bound.include?(literal[1]) if literal

        name = arm[/\A(::[\w:]+)\[/, 1]
        next false unless name

        given = arms_of_arguments(arm)
        bound.any? do |held|
          next false unless held.start_with?("#{name}[")

          wanted = arms_of_arguments(held)
          wanted.size == given.size && wanted.zip(given).all? { |want, got| want == "untyped" || want == got }
        end
      end
    end

    # The class of a literal type, by its text.
    LITERAL_CLASSES = [[/\A-?\d+\z/, "::Integer"], [/\A"(?:[^"\\]|\\.)*"\z/, "::String"], [/\A:\w+[?!=]?\z/, "::Symbol"]].freeze #: Array[[Regexp, String]]

    # The type arguments of a generic class's text, split where a comma
    # stands outside brackets.
    # @rbs text: String
    #: (String) -> Array[String]
    def self.arms_of_arguments(text)
      inner = text[(text.index("[").to_i + 1)...-1].to_s
      found = [] #: Array[String]
      depth = 0
      start = 0
      inner.each_char.with_index do |char, index|
        depth += 1 if "([{".include?(char)
        depth -= 1 if ")]}".include?(char)
        next unless char == "," && depth.zero?

        found << inner[start...index].to_s.strip
        start = index + 1
      end
      found << inner[start..].to_s.strip
    end

    # Whether one pair of parentheses holds the whole text.
    # @rbs text: String
    #: (String) -> bool
    def self.wrapped?(text)
      return false unless text.start_with?("(") && text.end_with?(")")

      depth = 0
      text.each_char.with_index do |char, index|
        depth += 1 if char == "("
        depth -= 1 if char == ")"
        return false if depth.zero? && index < text.size - 1
      end
      true
    end
  end
end
