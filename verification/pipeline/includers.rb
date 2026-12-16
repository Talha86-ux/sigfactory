# frozen_string_literal: true

# Which classes mix in each module of an application, read from its
# source: the one class that alone includes a module, the classes that
# share one, and the modules some code mixes in where the outline does
# not see it. The pipeline gives a module the self of its includer from
# these, and a contract that reads a concern's body on its host asks the
# same question, so the answer is in one place.
#
# Boundary: it reads Ruby text with Prism and Outline, and knows nothing
# of signatures.

require "prism"
require "set"
require_relative "../../lib/sigfactory"
require_relative "skeletons"

module Pipeline
  module Includers
    extend self

    OUTLINES = {} # rubocop:disable Style/MutableConstant
    TREES = {} # rubocop:disable Style/MutableConstant

    # The outlines and the syntax tree of a text, kept for the life of the
    # process. The chain checks the same files at every stage, and each
    # check read every file's outlines again for each module it declared:
    # 6130 outlines of 43 files on the shop. Both read nothing but the
    # text, which is the key.
    def outlines_of(text) = OUTLINES[text] ||= Sigfactory::Outline.of(text).freeze
    def tree_of(text) = TREES[text] ||= Prism.parse(text).value

    # Each app module that exactly one class includes, by that class, when
    # the signatures declare it.
    def sole_includers(files, classes, elsewhere = Set.new)
      outlines = files.flat_map { |path, text| path.end_with?(".rb") ? outlines_of(text) : [] }
      names = outlines.map(&:name).to_set
      includers = {}
      outlines.each do |outline|
        outline.includes.each { (includers[Skeletons.resolve(_1, names)] ||= Set.new) << outline.name }
      end
      includers.reject! { |mod, _| mixed_elsewhere?(elsewhere, mod) }
      sole = includers.filter_map { |mod, owners| [mod, owners.first] if names.include?(mod) && owners.one? && classes.include?(owners.first) }.to_h
      # A module that one such module alone includes runs on the same class.
      loop do
        more = includers.filter_map do |mod, owners|
          [mod, sole[owners.first]] if !sole.key?(mod) && names.include?(mod) && owners.one? && sole.key?(owners.first)
        end.to_h
        break if more.empty?
        sole.merge!(more)
      end
      sole
    end

    # The names of the modules some code mixes in where Outline does not see
    # it: a call with a receiver, such as ActiveStorage::DiskController.include
    # M, or one inside a block or a method, such as class_eval do include M.
    # Such a module also runs on what that code names, so no self is given.
    def mixed_elsewhere(files)
      found = Set.new
      files.each do |path, text|
        next unless path.end_with?(".rb")
        walk = lambda do |node, in_body|
          if node.is_a?(Prism::CallNode) && %i[include extend prepend].include?(node.name) &&
             (!in_body || (node.receiver && !node.receiver.is_a?(Prism::SelfNode)))
            (node.arguments&.arguments || []).each do |arg|
              found << arg.slice.delete_prefix("::") if arg.is_a?(Prism::ConstantReadNode) || arg.is_a?(Prism::ConstantPathNode)
            end
          end
          case node
          when Prism::ClassNode, Prism::ModuleNode
            (node.body&.body || []).each { walk.(_1, true) }
          when Prism::ProgramNode
            node.statements.body.each { walk.(_1, true) }
          else
            node.compact_child_nodes.each { walk.(_1, false) }
          end
        end
        walk.(tree_of(text), true)
      end
      found
    end

    # Whether a module's name may be one of those names.
    def mixed_elsewhere?(elsewhere, name)
      elsewhere.any? { name == _1 || name.end_with?("::#{_1}") }
    end

    # Each app module two or more declared classes include directly, and no
    # module does, with those classes.
    def shared_includers(files, classes)
      outlines = files.flat_map { |path, text| path.end_with?(".rb") ? outlines_of(text) : [] }
      names = outlines.map(&:name).to_set
      includers = {}
      outlines.each do |outline|
        outline.includes.each { (includers[Skeletons.resolve(_1, names)] ||= Set.new) << outline.name }
      end
      includers.filter_map do |mod, owners|
        [mod, owners.to_a.sort] if names.include?(mod) && owners.size > 1 && owners.all? { classes.include?(_1) }
      end.to_h
    end
    # Each name an `include` in a class body may mean, from the class's own
    # name outward, as Ruby looks a constant up in the class body.
    def included_names(name, klass)
      outer = name.split("::")
      (klass.body&.body || []).grep(Prism::CallNode).select { _1.name == :include && !_1.receiver }
        .flat_map { (_1.arguments&.arguments || []).select { |arg| arg.is_a?(Prism::ConstantReadNode) || arg.is_a?(Prism::ConstantPathNode) } }
        .flat_map { |arg| outer.size.downto(0).map { [*outer.first(_1), arg.slice.delete_prefix("::")].join("::") } }
    end

    # The files that define the modules a class includes by name.
    def included_paths(files, name, klass)
      included = included_names(name, klass)
      files.filter_map do |path, text|
        next unless path.end_with?(".rb")
        found = false
        walk = lambda do |node, nesting|
          case node
          when Prism::ModuleNode, Prism::ClassNode
            inner = [*nesting, node.constant_path.slice]
            found ||= node.is_a?(Prism::ModuleNode) && included.include?(inner.join("::"))
            node.body&.compact_child_nodes&.each { walk.(_1, inner) }
          else
            node.compact_child_nodes.each { walk.(_1, nesting) }
          end
        end
        walk.(tree_of(text), [])
        path if found
      end
    end
  end
end
