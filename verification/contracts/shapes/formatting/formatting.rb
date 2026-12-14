# frozen_string_literal: true

# The rule of numeric formatters: a private method that a string
# interpolation calls with a local that holds an extremum or the mean of
# parsed floats, and that returns a String on each normal exit, takes a
# Float and gives a String. README.md beside this file says what it
# stands on.
#
# Boundary: this file reads the application's model files and the reports
# of the object and numeric stages, and writes signatures. It runs no code
# of the application; formatting_conformance.rb runs a formatter of its own.

require "prism"
require_relative "../../contract"
require_relative "../../../values/portable_constants"
require_relative "../../../values/portable_numeric"

module Contracts
  class Formatting < Contract
    about "A private method that an interpolation calls with a Float extremum or mean, and that returns a String on each normal exit, takes a Float and gives a String."
    # The stage of parsed floats and their extrema reads the values this
    # rule follows.
    after "parsed_collections"

    # It reads Ruby's own numeric methods, and no gem.
    observed_by "formatting_conformance"
    assumes "ordinary CRuby numeric dispatch", "local bindings follow the nonempty guard",
      "RBS describes normal returns; operations may raise for nonfinite operands or intermediate results"

    NUMERIC = %w[::Float ::Integer].freeze

    def self.write(page)
      # The object contract notes its rows, an empty list where it typed no class.
      objects = page.report.dig(:contracts, :objects, :rows) || []
      # The parser contract notes its parsers, an empty list where it typed none.
      parsers = page.report.dig(:contracts, :numeric_parsers, :parsers) || []
      rows, added = formatters(page.files, objects, parsers)
      page.note(formatters: rows)
      page.add(added)
    end

    # The formatter rows and their signatures: each private method of an
    # object stage's class that a parsed value reaches through a local.
    def self.formatters(files, objects, parsers)
      rows = []
      added = +""
      objects.each do |object|
        own = parsers.select { _1[:owner] == object[:owner] }
        next if own.empty?
        klass = PortableSchema.parse(files.fetch(object[:path])).grep(Prism::ClassNode).find { _1.constant_path.slice == object[:owner] }
        helper = klass.body.body.grep(Prism::DefNode).find { _1.name.to_s == object[:helper] }
        witnesses = sites(helper, own.flat_map { _1[:uses] })
        private_start = klass.body.body.index { _1.is_a?(Prism::CallNode) && _1.slice == "private" }
        next unless private_start
        klass.body.body.drop(private_start + 1).grep(Prism::DefNode).each do |node|
          inputs = witnesses.select { _1[:name] == node.name }
          next if inputs.empty? || !node.name.match?(/\A[a-z_]\w*[!?]?\z/)
          lines = exits(node) or next
          rows << { owner: object[:owner], method: node.name, path: object[:path], exits: lines, inputs:,
                    type: "(::Float) -> ::String" }
          added << "class ::#{object[:owner]}\n  private\n  def #{node.name}: (::Float) -> ::String\nend\n"
        end
      end
      [rows, added]
    end

    def self.expression(node, locals)
      case node
      when Prism::ParenthesesNode
        expression(node.body.body.first, locals) if node.body.is_a?(Prism::StatementsNode) && node.body.body.one?
      when Prism::LocalVariableReadNode
        locals[node.name] if node.depth.zero?
      when Prism::IfNode
        return unless expression(node.predicate, locals) == "bool" &&
                      node.statements&.body&.one? && node.subsequent.is_a?(Prism::ElseNode) &&
                      node.subsequent.statements&.body&.one?
        left = expression(node.statements.body.first, locals)
        left if left == expression(node.subsequent.statements.body.first, locals)
      when Prism::CallNode
        operation(node, locals)
      else
        PortableConstants.scalar(node)
      end
    end

    def self.operation(node, locals)
      return unless node.receiver && !node.block && !node.safe_navigation?
      receiver = expression(node.receiver, locals)
      return unless NUMERIC.include?(receiver)
      arguments = node.arguments&.arguments || []
      if arguments.empty?
        return "::String" if node.name == :to_s
        return "::Integer" if receiver == "::Float" && %i[round floor to_i].include?(node.name)
      elsif arguments.one?
        other = expression(arguments.first, locals)
        return unless NUMERIC.include?(other)
        return "bool" if node.name == :==
        return "::Float" if %i[* /].include?(node.name) && [receiver, other].include?("::Float")
      end
      nil
    end

    # The lines of each normal exit of a method that takes one Float, when
    # each gives a String, or nil.
    def self.exits(method)
      input = PortableObjects.parameter(method)
      return unless input && method.body.is_a?(Prism::StatementsNode)
      locals = { input => "::Float" }
      *prefix, tail = method.body.body
      return unless tail
      exits = []
      prefix.each do |stmt|
        if stmt.is_a?(Prism::LocalVariableWriteNode)
          type = expression(stmt.value, locals)
          return unless NUMERIC.include?(type)
          locals[stmt.name] = type
        elsif PortableTally.returns?(stmt)
          args = stmt.statements.body.first.arguments&.arguments
          return unless expression(stmt.predicate, locals) == "bool" && args&.one? &&
                        expression(args.first, locals) == "::String"
          exits << stmt.location.start_line
        else
          return
        end
      end
      (exits << tail.location.start_line) if expression(tail, locals) == "::String"
    end

    # The calls in an interpolation, under the nonempty guard, that pass a
    # local bound once to an extremum or the mean.
    def self.sites(helper, numeric)
      sites = []
      numeric.each do |use|
        annotations = PortableNumeric.annotation_sites(helper, use).reject { |_, _, via| via == "compact" }
        next if annotations.empty?
        names = annotations.to_h { |node, type, _| [node.name, [type, node.location.end_offset]] }
        branch = helper.body.body.find do |stmt|
          PortableNumeric.nonempty_guard?(stmt, use[:collection]) &&
            stmt.statements.body.include?(annotations.first.first)
        end
        next unless branch
        writes = Hash.new(0)
        branch.statements.breadth_first_search do |node|
          writes[node.name] += 1 if node.type.to_s.match?(/\Alocal_variable_.*(?:write|target)_node\z/)
          false
        end
        branch.statements.breadth_first_search do |node|
          if node.is_a?(Prism::InterpolatedStringNode)
            node.parts.grep(Prism::EmbeddedStatementsNode).each do |part|
              expr = part.statements&.body
              next unless expr&.one?
              call = expr.first
              next unless call.is_a?(Prism::CallNode) && call.receiver.nil? && !call.block && !call.safe_navigation?
              args = call.arguments&.arguments
              arg = args.first if args&.one?
              next unless arg.is_a?(Prism::LocalVariableReadNode) && arg.depth.zero?
              binding = names[arg.name]
              next unless binding && writes[arg.name] == 1 && binding.last < arg.location.start_offset
              sites << { name: call.name, line: call.location.start_line, variable: arg.name, type: binding.first }
            end
          end
          false
        end
      end
      sites
    end
  end
end
