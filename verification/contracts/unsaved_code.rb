# frozen_string_literal: true

# The code that can run on a record whose row is not written yet: the
# callbacks of a model that run before the row is written, each writer
# that the model's own code defines, and initialize, with every method of
# the model that they reach through calls on self.
#
# A reader that is nil only until its record is saved is nil there for
# real. So the errors that only a kept nil gives are of two kinds: the
# ones in this code, which are to fix, and the ones elsewhere, which pass
# where a record reads as saved (pipeline/saved_world.rb).
#
# Which callbacks there are, and where each method is defined, comes from
# a booted copy of the application (models/writer_conformance.rb): a
# concern, a parent class, or a gem can add a callback that the model's
# own text does not show. A call whose name has no definition in the
# application's code, such as a gem's method or a column reader, ends the
# walk there.
#
# The checker reads self in that code as a record that may not be saved
# yet where a note at the end of a line says so (pipeline/saved_world.rb has the
# type). `places` gives the lines that can take the note.
#
# Boundary: this file reads the application's Ruby text with Prism and
# the rows of the booted copy. It loads no gem and runs no checker.

require "prism"

module Contracts
  module UnsavedCode
    # A def or a block of the application's code that the code before the
    # write reaches, with the names that lead to it from a root, such as
    # `validate > check_name > label`.
    Reached = Struct.new(:owner, :path, :first, :last, :through, keyword_init: true) do
      def to_h = { owner:, path:, first:, last:, through: }
    end

    # `files` maps each path of the application to its text. `models` are
    # rows of `owner`, `hooks`, and `defined`, as the booted copy wrote
    # them; the caller keeps only the chains and kinds that a conformance
    # saw run before the row was written.
    def self.reached(files, models)
      trees = Trees.new(files)
      models.flat_map { |model| walk(trees, model) }
    end

    # The errors that sit in a reached def or block, each with the names
    # that lead to the narrowest one around it.
    def self.within(errors, reached)
      errors.filter_map do |error|
        line = error.fetch(:line)
        around = reached.select { _1.path == error.fetch(:path) && line.between?(_1.first, _1.last) }
        narrowest = around.min_by { _1.last - _1.first } or next
        error.merge(through: narrowest.through)
      end
    end

    # A line where a note can say what self is in a reached def or block,
    # with the absolute name of the class that the code is written in.
    Place = Struct.new(:owner, :path, :line, :through, keyword_init: true) do
      def to_h = { owner:, path:, line:, through: }
    end

    # The lines that can take a note about self, one for each reached def
    # or block, and the reached code that can take none, each row with the
    # reason as `left`.
    #
    # A def or a block takes the note where it is written in the body of
    # the model's own class: in a concern or in a class above the model,
    # self is every class that has the method, and a row names one. The
    # note goes at the end of the line that the parameters end on, or the
    # opening `do`, so the code needs a line of its own after that, and
    # the line must end there: a comment at its end can be a note already.
    def self.places(files, reached)
      trees = Trees.new(files)
      places = []
      left = []
      reached.group_by { [_1.path, _1.first, _1.last] }.each do |(path, first, last), rows|
        node = trees.spanning(path, first, last)
        written = node && trees.written_in(path, node)
        row = rows.find { "::#{_1.owner.delete_prefix("::")}" == written }
        line = row && trees.note_line(path, node)
        reason = if node.nil? then "no def and no block spans these lines"
        elsif row.nil? then written ? "it is written in #{written}, where self is more than this model" : "it is written in a module, a singleton class, or another def"
        elsif line.nil? then "the line its parameters end on holds more, or it has no line of its own"
        end
        next places << Place.new(owner: written, path:, line:, through: row.through) unless reason
        left << rows.first.to_h.merge(left: reason)
      end
      [places, left]
    end

    class << self
      private

      # The breadth of the walk gives each def the shortest chain of
      # names from a root, which is the one a person reads first.
      def walk(trees, model)
        owner = fetch(model, :owner)
        defined = fetch(model, :defined).to_h { |name, place| [name.to_s, [fetch(place, :path), fetch(place, :line)]] }
        queue = roots(trees, fetch(model, :hooks), defined)
        seen = {}
        rows = []
        until queue.empty?
          node, path, through = queue.shift
          key = [path, node.location.start_line, node.location.start_column]
          next if seen[key]
          seen[key] = true
          rows << Reached.new(owner:, path:, first: node.location.start_line, last: node.location.end_line, through:)
          calls(node).each do |name|
            place = defined[name] or next
            found = trees.def_at(*place, name) or next
            queue << [found, place.first, "#{through} > #{name}"]
          end
        end
        rows
      end

      # Each callback filter and condition, each writer the model's own
      # code defines, and initialize, as the node it runs, its file, and
      # its name in a sentence.
      def roots(trees, hooks, defined)
        found = hooks.filter_map do |hook|
          label = hook_label(hook)
          if (name = fetch(hook, :method, nil))
            place = defined[name] or next
            node = trees.def_at(*place, name) or next
            [node, place.first, "#{label} > #{name}"]
          elsif (path = fetch(hook, :path, nil))
            node = trees.block_at(path, fetch(hook, :line)) or next
            [node, path, "#{label} block"]
          end
        end
        others = defined.filter_map do |name, place|
          next unless name.end_with?("=") || name == "initialize"
          node = trees.def_at(*place, name) or next
          [node, place.first, name.end_with?("=") ? "writer #{name}" : name]
        end
        found + others
      end

      def hook_label(hook)
        chain, kind = fetch(hook, :chain), fetch(hook, :kind)
        label = chain == "validate" ? "validate" : "#{kind}_#{chain}"
        condition = fetch(hook, :condition, nil)
        condition ? "#{label} #{condition}:" : label
      end

      # The names a def or a block calls on self: with no receiver, or
      # with `self`. A def inside it defines another method, which runs
      # only when something calls it.
      def calls(node)
        names = []
        visit = lambda do |child|
          return if child.is_a?(Prism::DefNode) && !child.equal?(node)
          names << child.name.to_s if child.is_a?(Prism::CallNode) && (child.receiver.nil? || child.receiver.is_a?(Prism::SelfNode))
          child.compact_child_nodes.each(&visit)
        end
        visit.(node)
        names.uniq
      end

      def fetch(row, key, *default) = row.key?(key) ? row[key] : row.fetch(key.to_s, *default)
    end


    # The parsed files, each parsed once, with the defs and blocks by the
    # line they start on, and the class each is written in.
    class Trees
      def initialize(files)
        @files = files
        @index = {}
      end

      # The def of this name that starts on the line, where
      # `source_location` puts a method.
      def def_at(path, line, name)
        index(path).fetch(:defs).fetch(line, []).find { _1.name.to_s == name }
      end

      # The block or lambda that starts on the line, where
      # `source_location` puts a proc. Of several, the outermost.
      def block_at(path, line) = index(path).fetch(:blocks).fetch(line, []).first

      # The def, block, or lambda that starts and ends on these lines.
      def spanning(path, first, last)
        found = index(path)
        (found.fetch(:defs).fetch(first, []) + found.fetch(:blocks).fetch(first, [])).find { _1.location.end_line == last }
      end

      # The absolute name of the class whose body holds the def or block,
      # or nil where a module or a singleton class is around it, or where
      # it sits in another def: its self is not an instance of a class
      # that the text names.
      def written_in(path, node) = index(path).fetch(:classes)[node]

      # The line that can take a note about the self of the def or block:
      # the one its parameters end on, or its name or opening without
      # them. nil where the code ends on that line too, as a one-line
      # block and an endless def do, or where the line goes on.
      def note_line(path, node)
        return if node.location.start_line == node.location.end_line || (node.is_a?(Prism::DefNode) && node.equal_loc)
        ends = if node.is_a?(Prism::DefNode) then node.rparen_loc || node.parameters&.location || node.name_loc
        else [node.opening_loc, node.parameters&.location].compact.max_by(&:end_offset)
        end
        return if ends.end_line == node.location.end_line
        rest = @files.fetch(path).lines.fetch(ends.end_line - 1).byteslice(ends.end_column..).to_s
        ends.end_line if rest.strip.empty?
      end

      private

      def index(path)
        @index[path] ||= begin
          defs = Hash.new { |hash, key| hash[key] = [] }
          blocks = Hash.new { |hash, key| hash[key] = [] }
          classes = {}.compare_by_identity
          text = @files[path]
          if text
            # `nesting` holds the class and module bodies around a node,
            # each as whether it is a class and the name as written, or
            # nil for a singleton class. `inside` is true in a def.
            visit = lambda do |node, nesting, inside|
              case node
              when Prism::ClassNode, Prism::ModuleNode
                around = nesting + [[node.is_a?(Prism::ClassNode), node.constant_path.slice]]
                next node.body&.compact_child_nodes&.each { visit.(_1, around, false) }
              when Prism::SingletonClassNode
                next node.body&.compact_child_nodes&.each { visit.(_1, nesting + [[false, nil]], false) }
              when Prism::DefNode
                defs[node.location.start_line] << node
                classes[node] = class_of(nesting) unless inside || node.receiver
                next node.compact_child_nodes.each { visit.(_1, nesting, true) }
              when Prism::BlockNode, Prism::LambdaNode
                blocks[node.location.start_line] << node
                classes[node] = class_of(nesting) unless inside
              end
              node.compact_child_nodes.each { visit.(_1, nesting, inside) }
            end
            visit.(Prism.parse(text).value, [], false)
          end
          { defs:, blocks:, classes: }
        end
      end

      # The absolute name of the innermost body, where it is a class and
      # every body around it has a name. A name written with a leading
      # `::` starts from the top.
      def class_of(nesting)
        return unless nesting.last&.first && nesting.none? { _2.nil? }
        nesting.map(&:last).inject("") { |outer, name| name.start_with?("::") ? name : "#{outer}::#{name}" }
      end
    end
  end
end
