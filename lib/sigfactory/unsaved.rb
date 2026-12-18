# frozen_string_literal: true
# rbs_inline: enabled

require "prism"
require_relative "facts"

module Sigfactory
  # Finds the code that can run on a record whose row is not written yet:
  # the callbacks Rails runs before the row is written, each writer that
  # the model's own code defines, and initialize, with every method of the
  # model that they reach through calls on self. A column that is never
  # nil once the row is saved can still be nil there.
  #
  # The callbacks and the place of each method come from the facts, since
  # a concern, a parent class, or a gem can add a callback that the model's
  # own text does not show. A call whose name has no place in the app's
  # code, such as a gem's method or a column reader, ends the walk there.
  #
  # Every other method of a model is taken to run on a saved record. That
  # is a premise and not a fact, since any method can be called on a
  # record from `new`, so `taken` names those methods, and a check that
  # reads them as code before the write shows what the premise let pass.
  #
  # It is pure: the app's Ruby texts and the facts in, the reached code
  # and the lines where a note can say what self is out. It knows Prism
  # and the facts, and nothing of Steep or files.
  module Unsaved
    # Research (SIGFACTORY_UNSAVED_BODIES=1): the methods of Active Model's
    # conversion that Action Pack and Action View call on any record they
    # are handed, saved or not, as url_for calls to_param and render calls
    # to_partial_path. A model's own def of one of them runs on a record
    # from `new` with no call of the app's in between, so it is a root.
    FRAMEWORK_READS = %w[to_param to_key to_partial_path].freeze #: Array[String]

    # Where a walk starts. kind says what Rails runs: the method a callback
    # names (`callback`), a callback's block (`block`), a writer of the
    # model's own (`writer`), or initialize (`initialize`). name is the
    # callback as a model writes it, such as `validate` or `before_save`,
    # or the method's name. condition is `if` or `unless` when the method
    # or the block is a callback's condition and not what it runs. A root
    # of the kind `method` is a method that nothing above reaches: Rails
    # runs it on no unsaved record, and the app's own code may.
    Root = Data.define(
      :kind, #: Symbol
      :name, #: String
      :condition #: String?
    )

    class Root
      #: () -> String
      def to_s
        callback = condition ? "#{name} #{condition}:" : name
        case kind
        when :block then "#{callback} block"
        when :writer then "writer #{name}"
        else callback
        end
      end
    end

    # A def or a block that the code before the write reaches, with the
    # root it is reached from and the methods that lead to it from there,
    # itself last. A root's own block or method has no such name, or one.
    Reached = Data.define(
      :owner, #: String
      :path, #: String
      :first, #: Integer
      :last, #: Integer
      :root, #: Root
      :names #: Array[String]
    )

    class Reached
      # The names that lead here as one text, such as
      # `validate > check_name > label`.
      #: () -> String
      def through = [root.to_s, *names].join(" > ")
    end

    # A line where a note can say what self is in a reached def or block,
    # with the absolute name of the class that the code is written in, and
    # the reached code as that class's model reaches it.
    Note = Data.define(
      :owner, #: String
      :path, #: String
      :line, #: Integer
      :reached #: Reached
    )

    class Note
      #: () -> String
      def through = reached.through
    end

    # Reached code that can take no note, and why.
    Left = Data.define(
      :reached, #: Reached
      :reason #: String
    )

    # @rbs!
    #   type node = Prism::DefNode | Prism::BlockNode | Prism::LambdaNode

    # The breadth of the walk gives each def the shortest chain of names
    # from a root, which is the one a person reads first.
    # @rbs files: Hash[String, String]
    # @rbs models: Array[Facts::Model]
    #: (Hash[String, String], Array[Facts::Model]) -> Array[Reached]
    def self.reached(files, models)
      trees = Trees.new(files)
      models.flat_map { |model| walk(trees, model) }
    end

    # Each method of a model that the app's code defines and the walk did
    # not reach, as a root of its own: the code that a check reads as
    # running on a saved record.
    # @rbs files: Hash[String, String]
    # @rbs models: Array[Facts::Model]
    # @rbs reached: Array[Reached]
    #: (Hash[String, String], Array[Facts::Model], Array[Reached]) -> Array[Reached]
    def self.taken(files, models, reached)
      trees = Trees.new(files)
      walked = reached.to_set { [_1.owner, _1.path, _1.first] }
      models.flat_map do |model|
        model.unsaved.defined.filter_map do |name, place|
          node = trees.def_at(place.path, place.line, name) or next
          location = node.location
          next if walked.include?([model.name, place.path, location.start_line])

          Reached.new(owner: model.name, path: place.path, first: location.start_line, last: location.end_line,
                      root: Root.new(kind: :method, name:, condition: nil), names: [])
        end
      end
    end

    # The names that lead to the narrowest reached code around a line, or
    # nil where no reached code holds it.
    #: (String, Integer, Array[Reached]) -> String?
    def self.through(path, line, reached) = around(path, line, reached)&.through

    # The narrowest reached code around a line, or nil where none holds it.
    #: (String, Integer, Array[Reached]) -> Reached?
    def self.around(path, line, reached)
      reached.select { _1.path == path && line.between?(_1.first, _1.last) }.min_by { _1.last - _1.first }
    end

    # The lines that can take a note about self, one for each reached def
    # or block, and the reached code that can take none, with the reason.
    #
    # A def or a block takes the note only where it is written in the body
    # of the model's own class: in a concern or in a class above the model,
    # self is every class that has the method, and a row names one. The
    # note goes at the end of the line that the parameters end on, or the
    # opening `do`, so the code needs a line of its own after that, and the
    # line must end there: a comment at its end can be a note already.
    #: (Hash[String, String], Array[Reached]) -> [Array[Note], Array[Left]]
    def self.notes(files, reached)
      trees = Trees.new(files)
      notes = [] #: Array[Note]
      left = [] #: Array[Left]
      reached.group_by { [_1.path, _1.first, _1.last] }.each_value do |rows|
        first = rows.fetch(0)
        node = trees.spanning(first.path, first.first, first.last)
        unless node
          left << Left.new(reached: first, reason: "no def and no block spans these lines")
          next
        end
        written = trees.written_in(first.path, node)
        row = rows.find { "::#{_1.owner.delete_prefix("::")}" == written }
        unless row && written
          reason = written ? "it is written in #{written}, where self is more than this model" : "it is written in a module, a singleton class, or another def"
          left << Left.new(reached: first, reason:)
          next
        end
        line = trees.note_line(first.path, node)
        unless line
          left << Left.new(reached: first, reason: "the line its parameters end on holds more, or it has no line of its own")
          next
        end
        notes << Note.new(owner: written, path: first.path, line:, reached: row)
      end
      [notes, left]
    end

    #: (Trees, Facts::Model) -> Array[Reached]
    def self.walk(trees, model)
      defined = model.unsaved.defined
      queue = roots(trees, model.unsaved.callbacks, defined)
      seen = {} #: Hash[[String, Integer, Integer], bool]
      rows = [] #: Array[Reached]
      until queue.empty?
        node, path, root, names = queue.shift || break
        location = node.location
        key = [path, location.start_line, location.start_column] #: [String, Integer, Integer]
        next if seen[key]

        seen[key] = true
        rows << Reached.new(owner: model.name, path:, first: location.start_line, last: location.end_line, root:, names:)
        calls(node).each do |name|
          place = defined[name] or next
          found = trees.def_at(place.path, place.line, name) or next
          queue << [found, place.path, root, [*names, name]]
        end
      end
      rows
    end

    # Each callback's method or block, each writer the model's own code
    # defines, and initialize, as the node it runs, its file, its root,
    # and the names from the root to it.
    #: (Trees, Array[Facts::Callback], Hash[String, Facts::Place]) -> Array[[node, String, Root, Array[String]]]
    def self.roots(trees, callbacks, defined)
      found = callbacks.filter_map do |callback|
        if (name = callback.method)
          place = defined[name] or next
          node = trees.def_at(place.path, place.line, name) or next
          [node, place.path, root(:callback, callback), [name]] #: [node, String, Root, Array[String]]
        elsif (path = callback.path) && (line = callback.line)
          block = trees.block_at(path, line) or next
          [block, path, root(:block, callback), []] #: [node, String, Root, Array[String]]
        end
      end
      framework = ENV["SIGFACTORY_UNSAVED_BODIES"] == "1" ? FRAMEWORK_READS : [] #: Array[String]
      others = defined.filter_map do |name, place|
        next unless name.end_with?("=") || name == "initialize" || framework.include?(name)

        node = trees.def_at(place.path, place.line, name) or next
        kind = if name.end_with?("=") then :writer
               elsif name == "initialize" then :initialize
               else :framework
               end
        [node, place.path, Root.new(kind:, name:, condition: nil), []] #: [node, String, Root, Array[String]]
      end
      found + others
    end

    # A callback as a model writes it: `validate`, or the kind and the
    # chain, such as `before_save`.
    #: (Symbol, Facts::Callback) -> Root
    def self.root(kind, callback)
      name = callback.chain == "validate" ? "validate" : "#{callback.kind}_#{callback.chain}"
      Root.new(kind:, name:, condition: callback.condition)
    end

    # The names a def or a block calls on self: with no receiver, or with
    # `self`. A def inside it defines another method, which runs only when
    # something calls it.
    #: (node) -> Array[String]
    def self.calls(node)
      names = [] #: Array[String]
      pending = node.compact_child_nodes
      until pending.empty?
        child = pending.pop || break
        next if child.is_a?(Prism::DefNode)

        names << child.name.to_s if child.is_a?(Prism::CallNode) && (child.receiver.nil? || child.receiver.is_a?(Prism::SelfNode))
        pending.concat(child.compact_child_nodes.reverse)
      end
      names.uniq
    end

    private_class_method :walk, :roots, :root, :calls

    # The parsed files, each parsed once, with the defs and blocks by the
    # line they start on, and the class each is written in.
    class Trees
      # @rbs!
      #   type index = { defs: Hash[Integer, Array[Prism::DefNode]], blocks: Hash[Integer, Array[Prism::BlockNode | Prism::LambdaNode]], classes: Hash[node, String?] }
      #   type nesting = Array[[bool, String?]]

      # @rbs @files: Hash[String, String]
      # @rbs @index: Hash[String, index]

      #: (Hash[String, String]) -> void
      def initialize(files)
        @files = files
        @index = {} #: Hash[String, index]
      end

      # The def of this name that starts on the line, where
      # `source_location` puts a method.
      #: (String, Integer, String) -> Prism::DefNode?
      def def_at(path, line, name)
        index(path)[:defs].fetch(line, []).find { _1.name.to_s == name }
      end

      # The block or lambda that starts on the line, where
      # `source_location` puts a proc. Of several, the outermost.
      #: (String, Integer) -> node?
      def block_at(path, line) = index(path)[:blocks].fetch(line, []).first

      # The def, block, or lambda that starts and ends on these lines.
      #: (String, Integer, Integer) -> node?
      def spanning(path, first, last)
        found = index(path)
        candidates = [*found[:defs].fetch(first, []), *found[:blocks].fetch(first, [])] #: Array[node]
        candidates.find { _1.location.end_line == last }
      end

      # The absolute name of the class whose body holds the def or block,
      # or nil where a module or a singleton class is around it, or where
      # it sits in another def: its self is not an instance of a class
      # that the text names.
      #: (String, node) -> String?
      def written_in(path, node) = index(path)[:classes][node]

      # The line that can take a note about the self of the def or block:
      # the one its parameters end on, or its name or opening without
      # them. nil where the code ends on that line too, as a one-line
      # block and an endless def do, or where the line goes on.
      #: (String, node) -> Integer?
      def note_line(path, node)
        location = node.location
        return if location.start_line == location.end_line
        return if node.is_a?(Prism::DefNode) && node.equal_loc

        ends = if node.is_a?(Prism::DefNode)
          node.rparen_loc || node.parameters&.location || node.name_loc
        else
          [node.opening_loc, node.parameters&.location].compact.max_by(&:end_offset) || node.opening_loc
        end
        return if ends.end_line == location.end_line

        text = @files.fetch(path, "").lines.fetch(ends.end_line - 1, "")
        rest = text.byteslice(ends.end_column, text.bytesize).to_s
        ends.end_line if rest.strip.empty?
      end

      private

      #: (String) -> index
      def index(path)
        @index[path] ||= build(@files[path])
      end

      #: (String?) -> index
      def build(text)
        defs = Hash.new { |hash, key| hash[key] = [] } #: Hash[Integer, Array[Prism::DefNode]]
        blocks = Hash.new { |hash, key| hash[key] = [] } #: Hash[Integer, Array[Prism::BlockNode | Prism::LambdaNode]]
        classes = {} #: Hash[node, String?]
        classes.compare_by_identity
        visit(Prism.parse(text).value, [], false, defs, blocks, classes) if text
        { defs:, blocks:, classes: }
      end

      # `nesting` holds the class and module bodies around a node, each as
      # whether it is a class and the name as written, or nil for a
      # singleton class. `inside` is true in a def.
      #: (Prism::Node, nesting, bool, Hash[Integer, Array[Prism::DefNode]], Hash[Integer, Array[Prism::BlockNode | Prism::LambdaNode]], Hash[node, String?]) -> void
      def visit(node, nesting, inside, defs, blocks, classes)
        case node
        when Prism::ClassNode, Prism::ModuleNode
          around = [*nesting, [node.is_a?(Prism::ClassNode), node.constant_path.slice]] #: nesting
          node.body&.compact_child_nodes&.each { visit(_1, around, false, defs, blocks, classes) }
          return
        when Prism::SingletonClassNode
          around = [*nesting, [false, nil]] #: nesting
          node.body&.compact_child_nodes&.each { visit(_1, around, false, defs, blocks, classes) }
          return
        when Prism::DefNode
          defs[node.location.start_line] << node
          classes[node] = class_of(nesting) unless inside || node.receiver
          node.compact_child_nodes.each { visit(_1, nesting, true, defs, blocks, classes) }
          return
        when Prism::BlockNode, Prism::LambdaNode
          blocks[node.location.start_line] << node
          classes[node] = class_of(nesting) unless inside
        end
        node.compact_child_nodes.each { visit(_1, nesting, inside, defs, blocks, classes) }
      end

      # The absolute name of the innermost body, where it is a class and
      # every body around it has a name. A name written with a leading
      # `::` starts from the top.
      #: (nesting) -> String?
      def class_of(nesting)
        return unless nesting.last&.first
        return if nesting.any? { _2.nil? }

        nesting.inject("") do |outer, (_, name)|
          name = name.to_s
          name.start_with?("::") ? name : "#{outer}::#{name}"
        end
      end
    end
  end
end
