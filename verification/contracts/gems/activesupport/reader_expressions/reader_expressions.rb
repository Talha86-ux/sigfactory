# frozen_string_literal: true

# The contract of model reader expressions: a model method whose body is
# one expression over readers that an earlier stage typed, as `present?`
# on a scalar or a time, `split` with a literal separator on a string, or
# a difference with a floor behind a nil guard. README.md beside this file
# says what it stands on.
#
# Boundary: this file reads the application's model files and the
# signatures written so far, and writes signatures. It loads no gem of the
# application; reader_expressions_conformance.rb does.

require "digest"
require "prism"
require_relative "../../../contract"
require_relative "../../../../dependencies/dependency_composition"
require_relative "../../../../models/portable_schema"

module Contracts
  class ReaderExpressions < Contract
    about "A model method that is one expression over typed readers: present?, split with a literal separator, or a difference with a floor behind a nil guard."
    # Where the chain read these expressions: after the records' GlobalID,
    # before the surface of the libraries.
    after "global_id"

    at_run_time "blank? and empty? on the returned value", assumed: "The classes selected for present? keep their usual predicates. A different receiver may replace them."

    stands_on "activesupport", "lib/active_support/core_ext/object/blank.rb" => [
      "def present?", "!blank?", "alias_method :blank?, :empty?"
    ]
    # It reads present? on the values a reader returns.
    observed_by "reader_expressions_conformance"
    assumes "no file of the application redefines present?, blank?, or empty? on the classes a reader returns"

    # The receivers whose present? the conformance checks. Another class
    # may define its own blank?, so it is not typed.
    PRESENCE_TYPES = %w[::String ::Integer ::Time ::ActiveSupport::TimeWithZone nil].freeze

    def self.write(page)
      page.observed
      rows = readers(page.text, page.files, page.report.fetch(:models))
      page.note(readers: rows)
      page.add(extension(page.text, rows)) unless rows.empty?
    end

    # Each model method that this contract types, with what it read: the
    # owner, the name, the operation, the receivers' types, and the place.
    def self.readers(text, files, models)
      declarations = DependencyComposition.declarations(text)
      existing = DependencyComposition.methods(declarations)
      known = declarations.grep(RBS::AST::Declarations::Class).each_with_object({}) do |declaration, returns|
        owner = declaration.name.to_s
        declaration.members.grep(RBS::AST::Members::MethodDefinition).each do |method|
          next unless method.kind == :instance && method.overloads.one? && existing.fetch([owner, :instance, method.name.to_s], []).one?
          overload = method.overloads.first.method_type
          returns[[owner, method.name]] = overload.type.return_type if overload.to_s.start_with?("() -> ")
        end
      end
      groups = PortableSchema.model_nodes(files.select { |file, _| file.start_with?("app/models/") }, true)
      models.flat_map do |model|
        owner = "::#{model.fetch(:owner)}"
        entries = groups.fetch(model.fetch(:owner))
        next [] unless entries.one? && !model.fetch(:blocked).include?("present?")
        source, klass = entries.first
        body = klass.body.is_a?(Prism::StatementsNode) ? klass.body.body : []
        methods = body.grep(Prism::DefNode).reject(&:receiver).map(&:name).tally
        public_body = body.take_while { !(_1.is_a?(Prism::CallNode) && %i[private protected].include?(_1.name)) }
        public_body.grep(Prism::DefNode).filter_map do |definition|
          next if definition.receiver || methods[definition.name] != 1 || existing.key?([owner, :instance, definition.name.to_s])
          fact = infer(owner, definition, known)
          fact&.merge(owner:, path: source, source_sha256: Digest::SHA256.hexdigest(files.fetch(source)))
        end
      end
    end

    # The signatures of the readers, after the signatures so far.
    def self.extension(text, rows)
      existing = DependencyComposition.methods(DependencyComposition.declarations(text))
      extension = +""
      if rows.any? { _1.fetch(:operation) == "present?" } && !existing.key?(["::Object", :instance, "present?"])
        extension << "class ::Object\n  def present?: () -> bool\nend\n"
      end
      rows.group_by { _1.fetch(:owner) }.each do |owner, methods|
        extension << "class #{owner}\n"
        methods.each { extension << "  def #{_1.fetch(:name)}: () -> #{_1.fetch(:result)}\n" }
        extension << "end\n"
      end
      extension
    end

    def self.nullable_shapes(type)
      case type
      when RBS::Types::Optional
        nullable_shapes(type.type) + ["nil"]
      when RBS::Types::Union
        type.types.flat_map { nullable_shapes(_1) }
      else
        [type.to_s]
      end
    end

    # The type of a chain of readers with no argument, or nil.
    def self.read_type(owner, node, known)
      return unless node.is_a?(Prism::CallNode) && !node.arguments && !node.block && !node.safe_navigation?
      if node.receiver && !node.receiver.is_a?(Prism::SelfNode)
        receiver = read_type(owner, node.receiver, known)
        return unless receiver.is_a?(RBS::Types::ClassInstance) && receiver.args.empty?
        owner = receiver.name.to_s
      end
      known[[owner, node.name]]
    end

    def self.call_result(owner, call, known)
      return unless call.is_a?(Prism::CallNode) && call.receiver && !call.block && !call.safe_navigation?
      receiver = read_type(owner, call.receiver, known)
      return unless receiver
      shapes = nullable_shapes(receiver).uniq
      result = case call.name
               when :present?
                 "bool" if call.arguments.nil? && (shapes - PRESENCE_TYPES).empty?
               when :split
                 arguments = call.arguments&.arguments
                 delimiter = arguments&.first
                 if arguments&.one? && delimiter.is_a?(Prism::StringNode) && !delimiter.unescaped.empty? &&
                     shapes.include?("::String") && (shapes - %w[::String nil]).empty?
                   "::Array[::String]"
                 end
               end
      { operation: call.name.to_s, receiver: shapes, result: } if result
    end

    # `x.nil? ? nil : [x - y, floor].max` written as an if, over integer readers.
    def self.guarded_difference(owner, branch, known)
      guard = branch.predicate
      return unless guard.is_a?(Prism::CallNode) && guard.name == :nil? && !guard.arguments && !guard.block && !guard.safe_navigation?
      nil_arm = branch.statements&.body
      return unless nil_arm&.one? && nil_arm.first.is_a?(Prism::NilNode) && branch.subsequent.is_a?(Prism::ElseNode)
      other = branch.subsequent.statements&.body
      return unless other&.one?
      maximum = other.first
      return unless maximum.is_a?(Prism::CallNode) && maximum.name == :max && !maximum.arguments &&
        !maximum.block && !maximum.safe_navigation? && maximum.receiver.is_a?(Prism::ArrayNode)
      elements = maximum.receiver.elements
      return unless elements.size == 2
      difference, floor = elements
      return unless floor.is_a?(Prism::IntegerNode) && difference.is_a?(Prism::CallNode) && difference.name == :- &&
        !difference.block && !difference.safe_navigation? && difference.arguments&.arguments&.one?
      left = difference.receiver
      return unless left && guard.receiver&.slice == left.slice
      operands = [left, difference.arguments.arguments.first].map { read_type(owner, _1, known) }
      return if operands.any?(&:nil?)
      shapes = operands.map { nullable_shapes(_1).uniq }
      return unless shapes.first.include?("nil") &&
        shapes.all? { _1.include?("::Integer") && (_1 - %w[::Integer nil]).empty? }
      { operation: "guarded_difference", operands: shapes, floor: floor.value, reread: left.slice, result: "::Integer?" }
    end

    def self.infer(owner, definition, known)
      return unless definition.parameters.nil? && definition.name.match?(/\A[a-z_]\w*[!?]?\z/)
      body = definition.body
      return unless body.is_a?(Prism::StatementsNode) && body.body.one?
      expression = body.body.first
      fact = if expression.is_a?(Prism::IfNode)
        guarded_difference(owner, expression, known)
      else
        call_result(owner, expression, known)
      end
      fact&.merge(name: definition.name.to_s, line: definition.location.start_line)
    end

    # One use a typed reader must take, and one with another result it must refuse.
    def self.examples(probe, report)
      report.fetch("readers").each do |row|
        owner, name, result = row.values_at("owner", "name", "result")
        probe.accepts "model.#{name}", model: owner, as: result
        probe.refuses "model.#{name}", model: owner, as: "::Integer"
      end
    end

    # The Lean model's names of the operations and of the written results.
    OPERATIONS = { "present?" => "presence", "split" => "split", "guarded_difference" => "guardedDifference" }.freeze
    SHAPES = { "() -> bool" => "boolean", "() -> ::Array[::String]" => "strings", "() -> ::Integer?" => "optionalInteger" }.freeze

    def self.certify(lean, report, signatures)
      report.fetch("readers").each do |row|
        owner, name, operation = row.values_at("owner", "name", "operation")
        # The operation is what the read of the model file found; the
        # result is what the written RBS declares. Lean compares them.
        written = signatures.overloads(owner, name)
        raise "The written RBS declares #{owner}##{name} #{written.size} times" unless written.one?
        shape = SHAPES.fetch(written.first) { raise "#{owner}##{name} is written as #{written.first}, which is no result of the model" }
        lean.decide "checkResult", lean.tuple(lean.tag(OPERATIONS.fetch(operation)), lean.tag(shape)), about: "#{owner}##{name}"
        next unless operation == "guarded_difference"
        floor = "(#{Integer(row.fetch('floor'))} : Int)"
        lean.state "∀ left right : Int, #{floor} ≤ floorDifference left right #{floor}",
          by: "fun left right => difference_respects_floor left right _", about: "#{owner}##{name} never goes under its floor"
      end
    end
  end
end
