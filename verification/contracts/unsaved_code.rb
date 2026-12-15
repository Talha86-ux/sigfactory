# frozen_string_literal: true

# The code that can run on a record whose row is not written yet: the
# callbacks of a model that run before the row is written, each writer
# that the model's own code defines, and initialize, with every method of
# the model that they reach through calls on self.
#
# A reader that is nil only until its record is saved is nil there for
# real. So the second group of the saved world (saved_world.rb), the
# errors that only a kept nil gives, splits in two: the ones in this code,
# and the ones elsewhere.
#
# Which callbacks there are, and where each method is defined, comes from
# a booted copy of the application (models/writer_conformance.rb): a
# concern, a parent class, or a gem can add a callback that the model's
# own text does not show. A call whose name has no definition in the
# application's code, such as a gem's method or a column reader, ends the
# walk there.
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
    # line they start on.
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

      private

      def index(path)
        @index[path] ||= begin
          defs = Hash.new { |hash, key| hash[key] = [] }
          blocks = Hash.new { |hash, key| hash[key] = [] }
          text = @files[path]
          if text
            visit = lambda do |node|
              defs[node.location.start_line] << node if node.is_a?(Prism::DefNode)
              blocks[node.location.start_line] << node if node.is_a?(Prism::BlockNode) || node.is_a?(Prism::LambdaNode)
              node.compact_child_nodes.each(&visit)
            end
            visit.(Prism.parse(text).value)
          end
          { defs:, blocks: }
        end
      end
    end
  end
end
