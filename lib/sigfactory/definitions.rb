# frozen_string_literal: true
# rbs_inline: enabled

require_relative "bodies"

module Sigfactory
  # Says, inside a booted app, what the app holds of each method of a
  # library that a shipped contract stands on: the body the def has in the
  # gem of the app's bundle, as a digest, and whether that def is the one
  # Ruby runs. A digest says what the file holds; Ruby can still run
  # another body under the same name, from a module prepended to the owner
  # or from a file that opens the class again. So the owner is asked.
  #
  # That check is about the owner alone. For a method a contract types,
  # the app also says what answers the name ahead of the owner, in any
  # class or module that has the owner: a type of the owner's method is
  # not the type of what such a one runs.
  #
  # Reflect loads this file, and through it Bodies and TreeDigest, only
  # when the request names a method: they need Prism, which every Ruby
  # sigfactory runs on ships, and an app no contract speaks of boots as it
  # did without them. It writes no absolute path into an answer: a gem's
  # folder is another one on each machine.
  module Definitions
    # A key of Bodies: the nesting, whether the def is in `class << self`,
    # `#` or `.`, the name, and the place among the defs of that name.
    KEY = /\A((?:[A-Z]\w*)(?:::[A-Z]\w*)*)(::<<self)?([#.])(.+?)(?:@\d+)?\z/ #: Regexp

    # The values of the booted app that a premise stands on and no def
    # holds, by the name the premise gives in place of a key: each read
    # gives the values by the class that holds them. Rails stops a
    # controller's before callbacks once one has rendered, redirected, or
    # raised through the terminator of its process_action chain, which a
    # lambda in the body of an `included` block makes for each class that
    # includes the module, and a class can define the chain again. So each
    # controller class the app holds is asked.
    VALUES = {
      "ActionController process_action terminator" => lambda do
        controller = Object.const_get(:ActionController) #: untyped
        roots = [controller.const_get(:Base), controller.const_get(:API)] #: Array[untyped]
        (roots + roots.flat_map(&:descendants)).to_h { [_1.name.to_s, _1.__callbacks.fetch(:process_action).config[:terminator]] }
      end
    }.freeze #: Hash[String, ^() -> Hash[String, untyped]]

    # One answer per asked method, in the order asked. asked is the
    # request's list: the gem, the path in it, and the keys. root is the
    # app's folder, which a file of the app is named from, and specs the
    # gems of the bundle by name.
    # @rbs asked: Array[Hash[String, untyped]]
    # @rbs root: String
    # @rbs specs: Hash[String, untyped]
    #: (Array[Hash[String, untyped]], String, ?Hash[String, untyped]) -> Array[Hash[Symbol, untyped]]
    def self.read(asked, root, specs = Gem.loaded_specs)
      asked.flat_map do |row|
        name = row.fetch("gem") #: String
        path = row.fetch("path") #: String
        spec = specs[name]
        file = spec && real(File.join(spec.full_gem_path, path))
        source = file && File.file?(file) ? File.read(file) : nil
        row.fetch("keys").map do |key|
          digest, state, detail = answer(key, file, source, root, spec ? ["unwritten", "the gem has no such file"] : ["missing", "the bundle has no such gem"])
          { gem: name, version: spec&.version&.to_s, path: path, key: key, digest: digest, state: state, detail: detail }
        end
      end
    end

    # @rbs key: String
    # @rbs file: String?
    # @rbs source: String?
    # @rbs root: String
    # @rbs lacking: [String, String]
    #: (String, String?, String?, String, [String, String]) -> [String?, String, String?]
    def self.answer(key, file, source, root, lacking)
      return [nil, lacking[0], lacking[1]] unless file && source
      return value(key, file, source, root) if VALUES.key?(key)

      listed = Bodies.digest(source, key) or return [nil, "unwritten", "the file has no such def"]
      digest, reason = listed
      return [nil, "unread", reason] unless digest

      state, detail = running(key, file, source, root)
      [digest, state, detail]
    end

    # A value that no def holds, as VALUES reads it: active with the
    # digest of the lambda when every class holds one that starts on the
    # same line of this file, else why not. An error of the read says
    # that the app holds no such value.
    # @rbs key: String
    # @rbs file: String
    # @rbs source: String
    # @rbs root: String
    #: (String, String, String, String) -> [String?, String, String?]
    def self.value(key, file, source, root)
      held = begin
        VALUES.fetch(key).call
      rescue StandardError => e
        return [nil, "missing", "the app holds no such value (#{e.class})"]
      end
      lines = held.map do |owner, found|
        at = found.respond_to?(:source_location) ? found.source_location : nil #: Array[untyped]?
        return [nil, "displaced", "#{owner} holds one that Ruby wrote"] unless at
        return [nil, "displaced", "#{owner} holds one from #{place(at[0], root)}"] unless real(at[0]) == file

        at[1]
      end.uniq
      return [nil, "displaced", "the classes hold ones from #{lines.size} lines"] unless lines.size == 1

      line = lines.fetch(0) #: Integer
      digest = Bodies.lambda_at(source, line) or return [nil, "unread", "no one lambda of a known form starts on line #{line}"]
      [digest, "active", nil]
    end

    # Whether the def with this key in this file is what its owner answers
    # the name with.
    # @rbs key: String
    # @rbs file: String
    # @rbs source: String
    # @rbs root: String
    #: (String, String, String, String) -> [String, String?]
    def self.running(key, file, source, root)
      match = KEY.match(key) or return ["unsettled", "the nesting names no class or module"]
      owner = constant(match[1].to_s) or return ["unloaded", "the app cannot load #{match[1]}"]
      target = owner
      target = Kernel.instance_method(:singleton_class).bind_call(owner) if match[2] || match[3] == "."
      # This def sits in config.instance_exec. The receiver is the
      # existing configuration, not the module that encloses the def.
      if key == "RSpec::Rails#infer_spec_type_from_file_location!@0"
        config = constant("RSpec")&.instance_variable_get(:@configuration)
        return ["unloaded", "RSpec has no configuration"] unless config

        target = Kernel.instance_method(:singleton_class).bind_call(config)
      end
      active = begin
        Module.instance_method(:instance_method).bind_call(target, match[4].to_s.to_sym)
      rescue NameError
        return ["displaced", "#{match[1]} does not answer the name"]
      end
      at, line = active.source_location
      same = BasicObject.instance_method(:equal?)
      unless same.bind_call(active.owner, target)
        ancestors = Module.instance_method(:ancestors).bind_call(target)
        first = ancestors.index { |item| same.bind_call(item, active.owner) }
        position = ancestors.index { |item| same.bind_call(item, target) }
        # Module#name, not the owner's own: a module can define name, and
        # one with none must not put an address into the facts.
        named = Module.instance_method(:name).bind_call(active.owner) || "a module with no name"
        return ["displaced", "#{named} is prepended and answers first"] if first && position && first < position

        return ["unsettled", "#{match[1]} does not define the name itself"]
      end
      return ["displaced", "defined again in #{place(at, root)}"] unless at && real(at) == file

      found = Bodies.around(source, line, digests: false)
      return ["displaced", "defined again by something that is not a def of the name"] unless found && found.key.sub(/@\d+\z/, "") == key.sub(/@\d+\z/, "")
      return ["displaced", "#{found.key} answers"] unless found.key == key

      ["active", nil]
    end

    # One answer per method a contract types, in the order asked: whether
    # the owner defines the name itself, the file that definition is
    # written in, and what answers the name ahead of the owner. A row with
    # answered_by asks about a class the library made for a value of the
    # app, which answers the name with that module's def: the answer is
    # that def, with its parameters, and anything else that answers for
    # the class or a class below it is ahead.
    # @rbs asked: Array[Hash[String, untyped]]
    # @rbs root: String
    #: (Array[Hash[String, untyped]], String) -> Array[Hash[Symbol, untyped]]
    def self.typed(asked, root)
      # Every lookup runs before the modules are listed, so a module that
      # a later lookup loads is asked about for each row, and the process's
      # modules are walked once for all rows, not once a row: the walk took
      # most of the time a boot spent here.
      holders = asked.map { constant(_1.fetch("owner")) }
      ancestors = asked.map { _1["answered_by"]&.then { |answered_by| constant(answered_by) } }
      modules = ObjectSpace.each_object(Module).to_a
      under = {} #: Hash[Module, Array[Module]]
      under.compare_by_identity
      asked.each_with_index.map do |row, index|
        holder = holders[index]
        ancestor = ancestors[index]
        owner = row.fetch("owner") #: String
        name = row.fetch("name") #: String
        own = if row["public_call"]
                # A public send sees inherited methods but cannot call a private override.
                holder && public_target(holder, name.to_sym)
              elsif row["answered_by"] then holder && ancestor && answered(holder, name.to_sym, ancestor)
              else holder && own_method(holder, name.to_sym)
              end
        state = if holder.nil? then "unloaded"
                elsif own then "defined"
                else "absent"
                end
        file, line = own&.source_location
        gem, path = own ? written(file, root) : [nil, nil]
        defined_as, defined_by = own ? definition(file, line, name) : ["none", nil]
        answer = { owner: owner, name: name, state: state, gem: gem, path: path, defined_as: defined_as, defined_by: defined_by, reads: own && reads(own),
                   ahead: own && !row["public_call"] ? ahead(holder, name.to_sym, ancestor || holder, under[holder] ||= below(holder, modules)) : [] } #: Hash[Symbol, untyped]
        answer[:parameters] = own.parameters.map { |kind, parameter| parameter ? [kind.to_s, parameter.to_s] : [kind.to_s] } if own && (row["answered_by"] || row["public_call"])
        answer
      end
    end

    # @rbs holder: Module
    # @rbs name: Symbol
    #: (Module, Symbol) -> UnboundMethod?
    def self.public_target(holder, name)
      Module.instance_method(:public_instance_method).bind_call(holder, name)
    rescue NameError
      nil
    end

    # The def of the ancestor that the class answers the name with, nil
    # when the class does not have the ancestor or the ancestor does not
    # define the name. A module prepended to the class may answer first;
    # it is ahead, and the def behind it is still the ancestor's.
    # @rbs holder: Module
    # @rbs name: Symbol
    # @rbs ancestor: Module
    #: (Module, Symbol, Module) -> UnboundMethod?
    def self.answered(holder, name, ancestor)
      return nil unless Module.instance_method(:<=).bind_call(holder, ancestor)

      behind(Module.instance_method(:instance_method).bind_call(holder, name), ancestor)
    rescue NameError
      nil
    end

    # The instance variable a method reads when it is Ruby's own attribute
    # reader, nil for any other. Ruby says so, not the text: such a reader
    # has no instruction sequence, takes no argument, and has a source
    # location, where a method written in C has none; its original name is
    # the attribute's, also under an alias, as attr_internal leaves it. A
    # def, a define_method, and a method of a Struct each fail one test.
    # @rbs method: UnboundMethod
    #: (UnboundMethod) -> String?
    def self.reads(method)
      return nil unless method.source_location && method.arity.zero? && method.parameters.empty?
      return nil if RubyVM::InstructionSequence.of(method)

      name = method.original_name.to_s
      "@#{name}" if name.match?(/\A[a-z_]\w*\z/)
    end

    # What stands on the line Ruby names as a method's source location:
    # a def of the name; a line inside the body of another def, which
    # defined the method when it ran, as `class_eval` with `__FILE__` and
    # `__LINE__` names a line of its string, with that def's key; or
    # another statement, such as a `delegate` call, with its digest. A
    # def's key says which def it is and not what its body holds: a
    # contract stands on that body as a premise, and the premise holds the
    # digest. The innermost statement that starts on the line is
    # the one: a call in a class body holds no statement of its own on
    # that line. A shared line, as the one a reader of attr_internal names,
    # does not say which method it made; that is for a contract to refuse.
    # @rbs file: String?
    # @rbs line: Integer?
    # @rbs name: String
    #: (String?, Integer?, String) -> [String, String?]
    def self.definition(file, line, name)
      full = file && real(file)
      return ["unread", nil] unless full && line && File.file?(full)

      source = File.read(full)
      # Many typed methods are written in one file of a gem, and a parse
      # of it for each took most of the time this method took.
      parsed = (@parsed ||= {}) #: Hash[String, Prism::ParseResult]
      result = parsed[source] ||= Prism.parse(source)
      return ["def", nil] if def_at?(result.value, line, name)

      inside = Bodies.around(source, line, digests: false)
      return ["generated", inside.key] if inside

      found = statement_at(result.value, line) or return ["unread", nil]

      ["statement", TreeDigest.of(found, result.source.encoding)]
    rescue TreeDigest::Unknown
      ["unread", nil]
    end

    # Whether a def of the name starts on the line, with no receiver or
    # `self.` (a method of the object, which Ruby asks about the same
    # way), as a statement or as the argument of one, such as `private def name`.
    # @rbs node: Prism::Node
    # @rbs line: Integer
    # @rbs name: String
    #: (Prism::Node, Integer, String) -> bool
    def self.def_at?(node, line, name)
      return true if node.is_a?(Prism::DefNode) && node.location.start_line == line && (node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode)) && node.name.to_s == name

      node.compact_child_nodes.any? { (_1.location.start_line.._1.location.end_line).cover?(line) && def_at?(_1, line, name) }
    end

    # The innermost statement of a list that starts on the line. A def's
    # own body defines nothing on the class, so it is not looked into.
    # @rbs node: Prism::Node
    # @rbs line: Integer
    #: (Prism::Node, Integer) -> Prism::Node?
    def self.statement_at(node, line)
      found = nil #: Prism::Node?
      if node.is_a?(Prism::StatementsNode)
        found = node.body.find { _1.location.start_line == line }
      end
      return found if node.is_a?(Prism::DefNode)

      node.compact_child_nodes.each do |child|
        next unless (child.location.start_line..child.location.end_line).cover?(line)

        inner = statement_at(child, line)
        found = inner if inner
      end
      found
    end

    # The class's or module's own definition of the name, nil when it has
    # none. A module prepended to it answers first, and the own one is
    # behind that.
    # @rbs holder: Module
    # @rbs name: Symbol
    #: (Module, Symbol) -> UnboundMethod?
    def self.own_method(holder, name)
      behind(Module.instance_method(:instance_method).bind_call(holder, name), holder)
    rescue NameError
      nil
    end

    # The first of the method and the ones behind it that the class or
    # module defines itself.
    # @rbs found: UnboundMethod?
    # @rbs holder: Module
    #: (UnboundMethod?, Module) -> UnboundMethod?
    def self.behind(found, holder)
      return found if found.nil? || BasicObject.instance_method(:equal?).bind_call(found.owner, holder)

      behind(found.super_method, holder)
    end

    # Each class and module that answers the name in place of the owner
    # for something that has the owner among its ancestors, the owner
    # itself among them: a subclass that defines the name again, a module
    # that stands before the owner in a class or is prepended to the owner,
    # or a class that removed the name. Every class and module
    # the process holds is asked, the singleton classes among them, since
    # a module can be mixed into any of them at any time before now. The
    # one that should answer is the owner, or the ancestor whose def a
    # class made for a value answers with.
    # @rbs owner: Module
    # @rbs name: Symbol
    # @rbs answering: Module
    # holders are the modules that have the owner among their ancestors,
    # as below gives them.
    # @rbs holders: Array[Module]
    #: (Module, Symbol, ?Module, ?Array[Module]) -> Array[Hash[Symbol, String?]]
    def self.ahead(owner, name, answering = owner, holders = below(owner))
      # The checked modules can define instance_method, equal?, hash
      # and eql? themselves. Asking those hooks can hide a displacement.
      lookup = Module.instance_method(:instance_method)
      same = BasicObject.instance_method(:equal?)
      found = {} #: Hash[Module, true]
      found.compare_by_identity
      holders.each do |holder|
        answers = begin
          lookup.bind_call(holder, name).owner
        rescue NameError
          holder
        end
        found[answers] = true unless same.bind_call(answers, answering)
      end
      rows = found.keys.map do |answers|
        kind = if Module.instance_method(:singleton_class?).bind_call(answers) then "singleton"
               elsif Class === answers then "class"
               else "module"
               end
        { name: Module.instance_method(:name).bind_call(singleton_of(answers) || answers), kind: kind }
      end
      rows.uniq.sort_by { [_1.fetch(:kind).to_s, _1.fetch(:name).to_s] }
    end

    # Each of the modules that has the owner among its ancestors, the
    # owner itself among them. Every class and module the process holds is
    # asked unless the caller lists them.
    # @rbs owner: Module
    # @rbs modules: Enumerable[Module]
    #: (Module, ?Enumerable[Module]) -> Array[Module]
    def self.below(owner, modules = ObjectSpace.each_object(Module))
      under = Module.instance_method(:<=)
      modules.select { under.bind_call(_1, owner) }
    end

    # The class or module whose own object a singleton class is, nil for
    # any other module, or for the singleton of an object that is no
    # module. A singleton has no name of its own, and the caller names it
    # by its object, so a signature that declares the object's own
    # method can be told apart from one that leaves it to a mixin.
    # @rbs holder: Module
    #: (Module) -> Module?
    def self.singleton_of(holder)
      return nil unless Class === holder && Module.instance_method(:singleton_class?).bind_call(holder)

      object = Class.instance_method(:attached_object).bind_call(holder)
      Module === object ? object : nil
    end

    # The gem a file belongs to and its path in the gem; for a file of the
    # app, no gem and the path from the app's folder; neither for a file
    # of neither, or where Ruby names no file. The gems are asked first:
    # an app can keep its bundle under its own folder.
    # @rbs file: String?
    # @rbs root: String
    #: (String?, String) -> [String?, String?]
    def self.written(file, root)
      full = file && real(file) or return [nil, nil]
      Gem.loaded_specs.each_value do |spec|
        folder = real(spec.full_gem_path) or next
        return [spec.name, full.delete_prefix("#{folder}/")] if full.start_with?("#{folder}/")
      end
      full.start_with?("#{root}/") ? [nil, full.delete_prefix("#{root}/")] : [nil, nil]
    end

    # The class or module a name is bound to. The lookup may load it, as
    # the app's first use of the name would, and a hook that changes the
    # owner when it loads has then run. `Owner::<<self` names the
    # singleton class of the owner, whose instance methods are the
    # methods of the owner's own object, as the reviewed list keys them.
    # @rbs name: String
    #: (String) -> untyped
    def self.constant(name)
      base = name.delete_suffix("::<<self")
      found = Object.const_get(base)
      return nil unless Module === found

      base == name ? found : Kernel.instance_method(:singleton_class).bind_call(found)
    rescue NameError, LoadError
      nil
    end

    # @rbs!
    #   self.@resolved: Hash[String, String]?
    #   self.@parsed: Hash[String, Prism::ParseResult]?

    # The real path of a file, nil where there is none, kept for the rest
    # of the process where it resolves: each answer asks it of the folder
    # of every gem in the bundle.
    # @rbs path: String
    #: (String) -> String?
    def self.real(path)
      resolved = (@resolved ||= {}) #: Hash[String, String]
      resolved[path] ||= File.realpath(path)
    rescue SystemCallError
      nil
    end

    # A file as an answer names it: from the app's folder, by its gem, or
    # by its name alone.
    # @rbs file: String?
    # @rbs root: String
    #: (String?, String) -> String
    def self.place(file, root)
      return "no Ruby source" unless file

      full = real(file) || file
      return full.delete_prefix("#{root}/") if full.start_with?("#{root}/")

      Gem.loaded_specs.each_value do |spec|
        folder = real(spec.full_gem_path) or next
        return "#{spec.name}/#{full.delete_prefix("#{folder}/")}" if full.start_with?("#{folder}/")
      end
      File.basename(full)
    end
  end
end
