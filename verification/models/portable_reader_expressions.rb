# frozen_string_literal: true

# Infer normal results of simple expressions over previously typed readers.
require_relative "../web/portable_parameters"

module PortableReaderExpressions
  # The conformance reads present? on the values a reader returns.
  OBSERVED_BY = %w[reader_expression_conformance].freeze

  MARKERS = { "activesupport" => { "lib/active_support/core_ext/object/blank.rb" => [
    "def present?", "!blank?", "alias_method :blank?, :empty?"
  ] } }.freeze
  PRESENCE_TYPES = %w[::String ::Integer ::Time ::ActiveSupport::TimeWithZone nil].freeze
  CHECKS = %w[dispatch nil_absent blank_absent string_present time_present zoned_present integer_present
    split_array split_empty split_nil difference_absent difference_value difference_floor
    difference_negative_floor difference_missing_operand difference_reread].freeze

  def self.plan(lock, cache)
    sources = PortableParameters.sources(lock, cache, files: MARKERS)
    return { unresolved: "missing archived Active Support presence sources" } unless sources
    { lock: Digest::SHA256.hexdigest(lock), sources: }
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

  def self.render(signature, files, models, path, lock, cache)
    return [signature, { unresolved: "no reader expression conformance" }] unless File.file?(path)
    conformance = JSON.parse(File.binread(path))
    return [signature, conformance.transform_keys(&:to_sym)] if conformance["unresolved"]
    expected = JSON.parse(JSON.generate(plan(lock, cache)))
    raise "Different reader expression sources" unless conformance.slice("lock", "sources") == expected
    raise "Different reader expression observations" unless conformance.fetch("checks") == CHECKS.to_h { [_1, true] }
    declarations = DependencyComposition.declarations(signature)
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
    rows = models.flat_map do |model|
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
    return [signature, { observations: conformance, readers: [] }] if rows.empty?
    extension = +""
    if rows.any? { _1.fetch(:operation) == "present?" } && !existing.key?(["::Object", :instance, "present?"])
      extension << "class ::Object\n  def present?: () -> bool\nend\n"
    end
    rows.group_by { _1.fetch(:owner) }.each do |owner, methods|
      extension << "class #{owner}\n"
      methods.each { extension << "  def #{_1.fetch(:name)}: () -> #{_1.fetch(:result)}\n" }
      extension << "end\n"
    end
    [signature + extension, { observations: conformance, readers: rows, probes: probe(signature + extension, rows),
      certificate: certificate(extension, rows) }]
  end

  def self.probe(signature, rows)
    ruby = ["class ReaderExpressionProbe"]
    rbs = ruby.dup
    expected = []
    rows.each_with_index do |row, index|
      owner, name, result = row.values_at(:owner, :name, :result)
      ruby << "  def normal_#{index}(model) = model.#{name}" << "  def invalid_#{index}(model) = model.#{name}"
      rbs << "  def normal_#{index}: (#{owner}) -> #{result}" << "  def invalid_#{index}: (#{owner}) -> ::Integer"
      expected << [ruby.size, "Ruby::MethodBodyTypeMismatch"]
    end
    diagnostics = Portable.measure({ "app/reader_expression_probe.rb" => (ruby << "end").join("\n") },
      signature + (rbs << "end\n").join("\n")).fetch(:diagnostics)
    raise "Unexpected reader expression diagnostics #{diagnostics}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: rows.size, rejected: expected.size }
  end

  def self.certificate(extension, rows)
    methods = DependencyComposition.methods(DependencyComposition.declarations(extension))
    claims = rows.map do |row|
      owner, name, operation = row.values_at(:owner, :name, :operation)
      type = methods.fetch([owner, :instance, name]).first.last.first.first
      result = { "() -> bool" => "boolean", "() -> ::Array[::String]" => "strings",
        "() -> ::Integer?" => "optionalInteger" }.fetch(type)
      kind = { "present?" => "presence", "split" => "split", "guarded_difference" => "guardedDifference" }.fetch(operation)
      "(.#{kind}, .#{result})"
    end
    floors = rows.filter_map do |row|
      next unless row.fetch(:operation) == "guarded_difference"
      floor = "(#{row.fetch(:floor)} : Int)"
      "example (left right : Int) : #{floor} ≤ floorDifference left right #{floor} := difference_respects_floor _ _ _"
    end
    <<~LEAN
      import ReaderExpression
      open Sigfactory.ReaderExpression
      example : [#{claims.join(', ')}].all checkResult = true := by decide
      example : splitResult .nilValue = none := by decide
      example : presence .nilValue = false := by decide
      example : guardedDifference (some 4) (some 4) (some 6) 0 = .returned (some 0) := by decide
      example : guardedDifference none none none 0 = .returned none := by decide
      example : guardedDifference (some 4) none (some 2) 0 = .noReceiver := by decide
      example : guardedDifference (some 4) (some 4) none 0 = .invalidOperand := by decide
      #{floors.join("\n")}
    LEAN
  end
end
