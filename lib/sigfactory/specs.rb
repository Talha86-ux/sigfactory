# frozen_string_literal: true
# rbs_inline: enabled

require "digest/sha2"
require "prism"

module Sigfactory
  # The example groups of an RSpec file, read from its text. RSpec makes a
  # class for each `describe` or `context` block at run time, a subclass
  # of the group around it, and runs the block with that class as self
  # (ExampleGroup.subclass, then module_exec); an example's block, and
  # each hook's and `let`'s, runs on an instance of it (instance_exec).
  # The checker sees none of these classes, so a group here gets a name of
  # its own, from the file and the line it opens on, which Outline gives a
  # class and Implements gives the block. It knows Prism and nothing of
  # Steep, Rails, or files. A group whose block opens where a comment
  # cannot say its self, or that is not at the top of the file or in
  # another group, has no class, and nor have the groups in it: they stay
  # as the checker reads them now.
  module Specs
    # The module the classes of the groups are written in.
    NAMESPACE = "Sigfactory::Specs" #: String

    MATCHER = "Sigfactory::Matcher" #: String
    DECLARATION = "RSpec::Matchers::DSL::Matcher#initialize" #: String

    # The block opens on a singleton class. Give each literal its own
    # owner only when every statement is a helper or a known macro.
    # @rbs node: Prism::Node
    # @rbs path: String
    #: (Prism::Node, String) -> [String, Integer, Prism::StatementsNode]?
    def self.matcher(node, path)
      return unless node.is_a?(Prism::CallNode) && node.name == :define
      return unless ["RSpec::Matchers", "::RSpec::Matchers"].include?(node.receiver&.slice)
      args = node.arguments&.arguments
      return unless args && args.one? && args.first.is_a?(Prism::SymbolNode)
      block = node.block
      return unless block.is_a?(Prism::BlockNode) && (line = do_line(block))
      body = block.body
      return unless body.is_a?(Prism::StatementsNode)

      helpers = body.body.filter_map { _1 if _1.is_a?(Prism::DefNode) }
      return if helpers.empty? || helpers.any? { _1.receiver || %i[matches? failure_message actual_arg_for].include?(_1.name) }
      macros = body.body.reject { _1.is_a?(Prism::DefNode) }
      return unless macros.all? do |call|
        call.is_a?(Prism::CallNode) && !call.receiver && !call.arguments &&
          %i[match failure_message].include?(call.name) && call.block.is_a?(Prism::BlockNode)
      end

      ["#{MATCHER}#{Digest::SHA256.hexdigest(path)}L#{line}", line, body]
    end

    # The class RSpec makes every group a subclass of.
    EXAMPLE_GROUP = "RSpec::Core::ExampleGroup" #: String

    # The calls that open a group, as RSpec and Capybara's feature DSL
    # define them on RSpec and on a group's class.
    GROUPS = %w[
      describe context example_group feature
      xdescribe xcontext xfeature fdescribe fcontext ffeature
    ].freeze #: Array[String]

    # The calls of a group's class whose block runs on an instance of it:
    # examples, hooks, and the memoized helpers, each with the parameters
    # RBS writes for it. A hook's block takes no argument but `around`'s,
    # which takes the example.
    INSTANCE_BLOCKS = {
      "it" => "(*untyped, **untyped)", "specify" => "(*untyped, **untyped)", "example" => "(*untyped, **untyped)",
      "scenario" => "(*untyped, **untyped)", "xit" => "(*untyped, **untyped)", "xspecify" => "(*untyped, **untyped)",
      "xexample" => "(*untyped, **untyped)", "xscenario" => "(*untyped, **untyped)", "fit" => "(*untyped, **untyped)",
      "fspecify" => "(*untyped, **untyped)", "fexample" => "(*untyped, **untyped)", "focus" => "(*untyped, **untyped)",
      "skip" => "(*untyped, **untyped)", "pending" => "(*untyped, **untyped)",
      "before" => "(*untyped)", "after" => "(*untyped)", "prepend_before" => "(*untyped)", "append_before" => "(*untyped)",
      "prepend_after" => "(*untyped)", "append_after" => "(*untyped)", "background" => "(*untyped)",
      "let" => "(untyped name)", "let!" => "(untyped name)", "given" => "(untyped name)", "given!" => "(untyped name)",
      "subject" => "(?untyped name)", "subject!" => "(?untyped name)"
    }.freeze #: Hash[String, String]

    # The memoized helpers: each defines a method of the group named by
    # its first argument, a literal symbol. `subject` defines `subject`
    # too.
    LETS = %w[let let! given given! subject subject!].freeze #: Array[String]

    # rspec-core's let, whose forwarding contract says what the method it
    # defines returns: what its block gives.
    LET = "RSpec::Core::MemoizedHelpers::ClassMethods#let" #: String

    # One group: the line its block opens on, which takes the note, the
    # name of its class, and the `type:` its call gives it as a literal
    # symbol, without the colon, nil where it gives none or another value.
    Group = Data.define(
      :line, #: Integer
      :name, #: String
      :type, #: String?
      :infer #: bool
    )

    # A module that `config.include` mixes into example groups: into every
    # group when type is nil, else into each group whose metadata has that
    # type.
    Included = Data.define(
      :path, #: String
      :type #: String?
    )

    # Whether the call opens a group RSpec makes a class for: one of the
    # group calls, on RSpec or on nothing, with a block.
    # @rbs node: Prism::Node
    #: (Prism::Node) -> bool
    def self.group?(node)
      return false unless node.is_a?(Prism::CallNode) && GROUPS.include?(node.name.to_s) && node.block.is_a?(Prism::BlockNode)

      receiver = node.receiver
      receiver.nil? || (receiver.is_a?(Prism::ConstantReadNode) && receiver.name == :RSpec) ||
        (receiver.is_a?(Prism::ConstantPathNode) && receiver.parent.nil? && receiver.name == :RSpec)
    end

    # The name of the class of the group that opens on the line of the
    # file. Keep the path in the digest because a directory and a word
    # separated by an underscore can give the same class name.
    # @rbs path: String
    # @rbs line: Integer
    #: (String, Integer) -> String
    def self.name(path, line)
      "#{NAMESPACE}::Group#{Digest::SHA256.hexdigest(path)}L#{line}"
    end

    # The line a block opens on, when it opens with `do` on a line that
    # ends with its parameters, where a comment can say its self.
    # @rbs block: Prism::Node?
    #: (Prism::Node?) -> Integer?
    def self.do_line(block)
      return unless block.is_a?(Prism::BlockNode) && block.opening == "do"

      opening = block.opening_loc
      rest = opening.slice_lines.byteslice((opening.start_column + 2)..).to_s
      rest.match?(/\A[ \t]*(\|[^|#\n]*\|)?[ \t]*\r?\n?\z/) ? opening.start_line : nil
    end

    # The line of the group's block when it gets a class: the call opens a
    # group and its block can take a note.
    # @rbs node: Prism::Node
    #: (Prism::Node) -> Integer?
    def self.opening(node)
      return nil unless node.is_a?(Prism::CallNode) && group?(node)

      do_line(node.block)
    end

    # The groups of a parsed file that get a class, outermost first, in
    # the order they open: the ones at the top of the file, and the ones
    # directly in the block of such a group.
    # @rbs program: Prism::ProgramNode
    # @rbs path: String
    #: (Prism::ProgramNode, String) -> Array[Group]
    def self.groups(program, path)
      found = [] #: Array[Group]
      queue = program.statements.body.dup
      until queue.empty?
        node = queue.shift
        line = opening(node) or next
        arguments = node.is_a?(Prism::CallNode) ? node.arguments : nil
        found << Group.new(line: line, name: name(path, line), type: type(arguments), infer: missing_type?(arguments))
        block = node.is_a?(Prism::CallNode) ? node.block : nil
        body = block.is_a?(Prism::BlockNode) ? block.body : nil
        queue.concat(body.body) if body.is_a?(Prism::StatementsNode)
      end
      found.sort_by(&:line)
    end

    # The modules a file mixes into example groups: each constant that
    # `config.include` names in an `RSpec.configure` block at the top of
    # the file, as written. RSpec's Configuration#include keeps a module
    # for every group when it names no metadata, and for the groups whose
    # metadata matches when it does: `type: :request` matches a group
    # whose metadata holds that symbol under `type`. Such a module is read
    # only where the call names `type:` alone, with a literal symbol;
    # other metadata chooses groups by what the text does not settle, and
    # the module is not read.
    # @rbs program: Prism::ProgramNode
    #: (Prism::ProgramNode) -> Array[Included]
    def self.included(program)
      program.statements.body.flat_map do |node|
        next [] unless configure?(node) && node.is_a?(Prism::CallNode)

        block = node.block
        next [] unless block.is_a?(Prism::BlockNode)

        config = block.parameters.is_a?(Prism::BlockParametersNode) ? block.parameters.parameters&.requireds&.first : nil
        next [] unless config.is_a?(Prism::RequiredParameterNode)

        body = block.body
        statements = body.is_a?(Prism::StatementsNode) ? body.body : [] #: Array[Prism::Node]
        statements.flat_map do |statement|
          next [] unless statement.is_a?(Prism::CallNode) && statement.name == :include && statement.block.nil?

          receiver = statement.receiver
          next [] unless receiver.is_a?(Prism::LocalVariableReadNode) && receiver.name == config.name

          arguments = statement.arguments&.arguments || []
          last = arguments.last
          metadata = last.is_a?(Prism::KeywordHashNode) ? last : nil
          modules = metadata ? arguments[0...-1] || [] : arguments
          paths = modules.map { constant(_1) }
          next [] unless paths.all? && !paths.empty?

          type = type(statement.arguments) if metadata
          next [] if metadata && (type.nil? || metadata.elements.size != 1)

          paths.compact.map { Included.new(path: _1, type: type) }
        end
      end
    end

    # The `type:` the arguments of a call give in a hash at their end, as
    # a literal symbol without the colon; nil where they give none, or a
    # value that is not one.
    # @rbs arguments: Prism::ArgumentsNode?
    #: (Prism::ArgumentsNode?) -> String?
    def self.type(arguments)
      last = arguments&.arguments&.last
      return nil unless last.is_a?(Prism::KeywordHashNode) || last.is_a?(Prism::HashNode)

      return nil if last.elements.any? { !_1.is_a?(Prism::AssocNode) || !_1.key.is_a?(Prism::SymbolNode) }

      keys = last.elements.select { _1.is_a?(Prism::AssocNode) && _1.key.is_a?(Prism::SymbolNode) && _1.key.unescaped == "type" }
      return nil unless keys.one?

      found = keys.first
      value = found.is_a?(Prism::AssocNode) ? found.value : nil
      value.is_a?(Prism::SymbolNode) ? value.unescaped : nil
    end

    # A computed type or a hash supplied by a splat can beat the path.
    # @rbs arguments: Prism::ArgumentsNode?
    #: (Prism::ArgumentsNode?) -> bool
    def self.missing_type?(arguments)
      args = arguments&.arguments || []
      return false if args.any? { _1.is_a?(Prism::SplatNode) }

      last = args.last
      return args.size <= 1 || last.is_a?(Prism::StringNode) || last.is_a?(Prism::SymbolNode) unless last.is_a?(Prism::KeywordHashNode) || last.is_a?(Prism::HashNode)

      last.elements.all? { _1.is_a?(Prism::AssocNode) && _1.key.is_a?(Prism::SymbolNode) && _1.key.unescaped != "type" }
    end

    # Only a direct call on the helper's configuration enables inference.
    # @rbs program: Prism::ProgramNode
    #: (Prism::ProgramNode) -> bool
    def self.inference?(program)
      program.statements.body.any? do |node|
        next false unless configure?(node) && node.is_a?(Prism::CallNode)

        block = node.block
        next false unless block.is_a?(Prism::BlockNode)

        config = block.parameters.is_a?(Prism::BlockParametersNode) ? block.parameters.parameters&.requireds&.first : nil
        body = block.body
        next false unless config.is_a?(Prism::RequiredParameterNode) && body.is_a?(Prism::StatementsNode)

        body.body.any? do |call|
          next false unless call.is_a?(Prism::CallNode) && call.name == :infer_spec_type_from_file_location! && !call.arguments && !call.block

          receiver = call.receiver
          receiver.is_a?(Prism::LocalVariableReadNode) && receiver.name == config.name
        end
      end
    end

    # The option of RSpec's configuration that keeps each framework module
    # in every group: a module of a test library goes into the groups only
    # while no file names another framework for its option.
    FRAMEWORKS = {
      "RSpec::Matchers" => :expect_with,
      "RSpec::Mocks::ExampleMethods" => :mock_with
    }.freeze #: Hash[String, Symbol]

    # The predicate a name of RSpec's dynamic matchers calls on the value,
    # as RSpec::Matchers reads the name: be_<x>, be_a_<x>, and be_an_<x>
    # call <x>?, or <x>s? where the value has no <x>?, and have_<x> calls
    # has_<x>?. Nil for a name of neither form.
    # @rbs name: String
    #: (String) -> Array[String]?
    def self.predicates(name)
      if (root = name[/\Abe_(?:an?_)?(.*)\z/, 1])
        ["#{root}?", "#{root}s?"]
      elsif (root = name[/\Ahave_(.*)\z/, 1])
        ["has_#{root}?"]
      end
    end

    # The names of the calls that RSpec's dynamic matchers can answer, each
    # as a value of the expansion that fills the contract's name: a name
    # no method of any class or module holds, since a def of it answers
    # ahead of method_missing, and whose predicate some class or module
    # holds. A name whose predicate no one holds may be a misspelling, so
    # it is left for the checker to report.
    # @rbs names: Array[String]
    # @rbs known: ^(String) -> bool
    #: (Array[String], ^(String) -> bool) -> Array[Hash[String, String]]
    def self.predicate_matchers(names, known)
      names.uniq.sort.filter_map do |name|
        predicates = predicates(name) or next
        { "accessor" => name } if !known.(name) && predicates.any? { known.(_1) }
      end
    end

    # A helper can choose the adapter without requiring rspec/mocks.
    # Only the configuration block's own parameter makes that choice.
    # A second call, even in a branch, leaves the choice open.
    # @rbs program: Prism::ProgramNode
    #: (Prism::ProgramNode) -> Symbol?
    def self.mock_choice(program)
      writes = [] #: Array[Symbol]
      queue = [program] #: Array[Prism::Node]
      calls = [] #: Array[Prism::CallNode]
      while (current = queue.pop)
        case current
        when Prism::LocalVariableWriteNode, Prism::LocalVariableOperatorWriteNode, Prism::LocalVariableOrWriteNode,
             Prism::LocalVariableAndWriteNode, Prism::LocalVariableTargetNode
          writes << current.name
        when Prism::CallNode
          calls << current if current.name == :mock_with
        end
        queue.concat(current.compact_child_nodes)
      end
      return nil if calls.empty?
      return :unknown unless calls.size == 1

      call = calls.fetch(0)
      args = call.arguments&.arguments || []
      arg = args.first
      receiver = call.receiver
      return :unknown unless args.size == 1 && arg.is_a?(Prism::SymbolNode) && arg.unescaped == "rspec" && receiver.is_a?(Prism::LocalVariableReadNode)

      program.statements.body.each do |node|
        next unless node.is_a?(Prism::CallNode) && configure?(node)

        block = node.block
        next unless block.is_a?(Prism::BlockNode)

        config = block.parameters.is_a?(Prism::BlockParametersNode) ? block.parameters.parameters&.requireds&.first : nil
        body = block.body
        next unless config.is_a?(Prism::RequiredParameterNode) && receiver.name == config.name && body.is_a?(Prism::StatementsNode)

        return :rspec if body.body.include?(call) && !writes.include?(config.name)
      end
      :unknown
    end

    # The framework options a file sets to anything but `:rspec` alone,
    # such as `config.mock_with :mocha`, in an `RSpec.configure` block at
    # the top of the file.
    # @rbs program: Prism::ProgramNode
    #: (Prism::ProgramNode) -> Array[Symbol]
    def self.other_frameworks(program)
      program.statements.body.flat_map do |node|
        next [] unless configure?(node) && node.is_a?(Prism::CallNode)

        block = node.block
        body = block.is_a?(Prism::BlockNode) ? block.body : nil
        statements = body.is_a?(Prism::StatementsNode) ? body.body : [] #: Array[Prism::Node]
        statements.filter_map do |statement|
          next unless statement.is_a?(Prism::CallNode) && FRAMEWORKS.value?(statement.name)

          arguments = statement.arguments&.arguments || []
          rspec = arguments.size == 1 && (only = arguments.first).is_a?(Prism::SymbolNode) && only.unescaped == "rspec"
          statement.name unless rspec
        end
      end
    end

    # The files a test helper loads that an app's boot need not: the ones
    # it names to `require` and to `require_relative` with a literal
    # string, at the top of the file, as written.
    # @rbs program: Prism::ProgramNode
    #: (Prism::ProgramNode) -> Array[[Symbol, String]]
    def self.requires(program)
      program.statements.body.filter_map do |node|
        next unless node.is_a?(Prism::CallNode) && node.receiver.nil? && %i[require require_relative].include?(node.name) && node.block.nil?

        arguments = node.arguments&.arguments || []
        only = arguments.first
        [node.name, only.unescaped] if arguments.size == 1 && only.is_a?(Prism::StringNode)
      end
    end

    # Whether the call is `RSpec.configure` with a block.
    # @rbs node: Prism::Node
    #: (Prism::Node) -> bool
    def self.configure?(node)
      return false unless node.is_a?(Prism::CallNode) && node.name == :configure && node.block.is_a?(Prism::BlockNode)

      receiver = node.receiver
      (receiver.is_a?(Prism::ConstantReadNode) && receiver.name == :RSpec) ||
        (receiver.is_a?(Prism::ConstantPathNode) && receiver.parent.nil? && receiver.name == :RSpec)
    end

    # A constant as written, such as `FactoryBot::Syntax::Methods`, nil for
    # anything else.
    # @rbs node: Prism::Node
    #: (Prism::Node) -> String?
    def self.constant(node)
      case node
      when Prism::ConstantReadNode then node.name.to_s
      when Prism::ConstantPathNode
        parent = node.parent
        return "::#{node.name}" if parent.nil?

        outer = constant(parent) or return nil
        "#{outer}::#{node.name}"
      end
    end
  end
end
