# frozen_string_literal: true

# The contract of readers set by parallel assignment: a plain class of the
# application whose constructor takes one array, assigns its instance
# variables at once from a private helper that returns a tuple, and reads
# them back through readers. README.md beside this file says what it
# stands on.
#
# Boundary: this file reads the application's checked files and the
# signatures written so far, and writes signatures. It loads no gem of the
# application; objects_conformance.rb runs the assignment on CRuby.

require "rbs"
require "prism"
require_relative "../../contract"
require_relative "../../../models/portable_schema"
require_relative "../../../values/portable_constants"
require_relative "../../../values/portable_objects"

module Contracts
  class Objects < Contract
    about "A plain class whose constructor sets its instance variables at once from a private helper's tuple: the constructor takes an array, and each reader gives its slot's type."
    # Where the chain built these classes: after the constants, before the
    # tallies and the numeric stages, which read the rows.
    after "constants"

    # It runs parallel assignment on CRuby with the tuples the model prints.
    observed_by "objects_conformance"
    assumes "Ruby's parallel assignment and method dispatch work as CRuby's do",
      "no code outside the class sets the instance variables that its readers read"

    def self.write(page)
      rows, added = rows(page.files, page.text)
      # The stages after this one read the rows, an empty list too.
      page.note(rows:)
      page.add(added) unless rows.empty?
    end

    # Each class the contract types, with what it read, and the signatures
    # of those classes.
    def self.rows(files, signature)
      sites = array_inputs(files)
      return [[], ""] if sites.empty?
      core = RBS::Environment.from_loader(RBS::EnvironmentLoader.new)
      existing = RBS::Parser.parse_signature(signature).last.filter_map { _1.name.to_s if _1.respond_to?(:name) }
      app_classes = PortableSchema.model_nodes(files)
      rows = []
      added = +""
      sites.each do |name, witnesses|
        owner = name.to_s
        namespace = "::#{owner}"
        next if existing.include?(namespace) ||
                [core.class_decls, core.constant_decls].any? { |bucket| bucket.key?(RBS::TypeName.parse(namespace)) }
        next unless app_classes[owner].one?
        path, klass = app_classes[owner].first
        next unless path.start_with?("app/", "lib/")
        types = witnesses.map { _1[:element] }.uniq
        next unless types.one?
        fact = extract(klass) or next
        input = "::Array[#{types.first}]"
        fact = fact.merge(owner:, path:, input:, witnesses:)
        rows << fact
        added << "class #{namespace}\n"
        fact[:slots].each { |slot, type| added << "  #{slot}: #{type}\n" }
        added << "  def initialize: (#{input}) -> void\n"
        fact[:readers].each do |reader, slot|
          added << "  def #{reader}: () -> #{fact[:slots].fetch(slot)}\n"
        end
        added << "  private\n  def #{fact[:helper]}: (#{input}) -> [#{fact[:slots].values.join(', ')}]\nend\n"
      end
      [rows, added]
    end

    # The calls `Owner.new([...])` with one array of one scalar type, by owner.
    def self.array_inputs(files)
      sites = Hash.new { |h, k| h[k] = [] }
      files.each do |path, source|
        Prism.parse(source).value.breadth_first_search do |node|
          if node.is_a?(Prism::CallNode) && node.name == :new && node.receiver.is_a?(Prism::ConstantReadNode)
            args = node.arguments&.arguments
            array = args.first if args&.one?
            if array.is_a?(Prism::ArrayNode) && !array.elements.empty?
              elements = array.elements.map { PortableConstants.scalar(_1) }.uniq
              if elements.one? && elements.first
                sites[node.receiver.name] << { path:, line: node.location.start_line, element: elements.first }
              end
            end
          end
          false
        end
      end
      sites
    end

    def self.element_type(node, arrays)
      case node
      when Prism::InterpolatedStringNode then "::String"
      when Prism::IfNode
        left = node.statements
        right = node.subsequent
        return unless left&.body&.one? && right.is_a?(Prism::ElseNode) && right.statements&.body&.one?
        first = element_type(left.body.first, arrays)
        first if first == element_type(right.statements.body.first, arrays)
      when Prism::CallNode
        receiver = node.receiver
        return unless node.name == :join && !node.block && !node.safe_navigation? &&
                      receiver.is_a?(Prism::LocalVariableReadNode) && receiver.depth.zero?
        initialized = arrays[receiver.name]
        "::String" if initialized && initialized < receiver.location.start_offset
      else
        PortableConstants.scalar(node)
      end
    end

    def self.tuple(node, arrays)
      return unless node.is_a?(Prism::ArrayNode)
      values = node.elements.map { element_type(_1, arrays) }
      values if !values.empty? && values.none?(&:nil?)
    end

    # The tuple types of each normal exit of the helper, or nil when one
    # exit is not a tuple of known types or two exits differ.
    def self.exit_types(helper)
      return unless helper.body.is_a?(Prism::StatementsNode)
      writes = Hash.new(0)
      helper.body.breadth_first_search do |node|
        if node.type.to_s.match?(/\Alocal_variable_.*(?:write|target)_node\z/)
          writes[node.name] += 1
        end
        false
      end
      arrays = helper.body.body.grep(Prism::LocalVariableWriteNode).filter_map do |write|
        [write.name, write.location.end_offset] if writes[write.name] == 1 && write.value.is_a?(Prism::ArrayNode)
      end.to_h
      tail = tuple(helper.body.body.last, arrays) or return
      exits = [{ line: helper.body.body.last.location.start_line, types: tail }]
      unknown = helper.body.breadth_first_search do |node|
        case node
        when Prism::ReturnNode
          args = node.arguments&.arguments
          types = tuple(args.first, arrays) if args&.one?
          exits << { line: node.location.start_line, types: }
          types != tail
        else
          %i[ensure_node rescue_node def_node lambda_node].include?(node.type)
        end
      end
      exits unless unknown
    end

    # What the class gives: its helper, its slots with their types, its
    # readers, and the exits of the helper; nil for any other shape.
    def self.extract(klass)
      return unless klass.superclass.nil? && klass.body.is_a?(Prism::StatementsNode)
      definitions = {}
      readers = {}
      public_scope = true
      klass.body.body.each do |node|
        case node
        when Prism::DefNode
          return if node.receiver || definitions.key?(node.name)
          definitions[node.name] = [node, public_scope]
        when Prism::CallNode
          return if node.receiver || node.block
          if node.name == :private && !node.arguments
            public_scope = false
          elsif node.name == :attr_reader && public_scope
            args = node.arguments&.arguments
            return unless args && args.all? { _1.is_a?(Prism::SymbolNode) && PortableSchema::IDENT.match?(_1.unescaped) }
            args.each { |arg| readers[arg.unescaped] = "@#{arg.unescaped}" }
          else
            return
          end
        else
          return
        end
      end
      constructor, = definitions[:initialize]
      return unless constructor && (input = PortableObjects.parameter(constructor))
      return unless constructor.body.is_a?(Prism::StatementsNode) && constructor.body.body.one?
      assign = constructor.body.body.first
      return unless assign.is_a?(Prism::MultiWriteNode) && !assign.rest && assign.rights.empty?
      return unless assign.lefts.all? { _1.is_a?(Prism::InstanceVariableTargetNode) }
      slots = assign.lefts.map { _1.name.to_s }
      return unless slots.uniq == slots
      call = assign.value
      return unless call.is_a?(Prism::CallNode) && !call.receiver && !call.block
      args = call.arguments&.arguments
      return unless args&.one? && args.first.is_a?(Prism::LocalVariableReadNode) && args.first.name == input
      helper, visible = definitions[call.name]
      return unless helper && !visible && PortableObjects.parameter(helper) && call.name != :initialize
      exits = exit_types(helper) or return
      types = exits.first[:types]
      return unless types.size == slots.size

      conflict = klass.breadth_first_search do |node|
        if node.type.to_s.start_with?("instance_variable_") && !node.is_a?(Prism::InstanceVariableReadNode)
          !assign.lefts.include?(node) && slots.include?(node.name.to_s)
        else
          node.is_a?(Prism::CallNode) && %i[instance_variable_set remove_instance_variable].include?(node.name)
        end
      end
      return if conflict

      definitions.each do |name, (method, visible_method)|
        return if readers.key?(name.to_s)
        next unless visible_method && !method.parameters && method.body.is_a?(Prism::StatementsNode) && method.body.body.one?
        read = method.body.body.first
        readers[name.to_s] = read.name.to_s if read.is_a?(Prism::InstanceVariableReadNode)
      end
      return if readers.empty? || readers.values.any? { !slots.include?(_1) }
      { helper: call.name.to_s, slots: slots.zip(types).to_h, readers:, exits:, line: assign.location.start_line }
    end

    # Each reader of a built object gives its slot's type, and the
    # constructor refuses a value that is no array.
    def self.examples(probe, report)
      report.fetch("rows").each do |row|
        owner, input, slots = row.values_at("owner", "input", "slots")
        row.fetch("readers").each do |name, slot|
          probe.accepts "::#{owner}.new(input).#{name}", input:, as: slots.fetch(slot)
        end
        probe.refuses "::#{owner}.new(nil)", because: "Ruby::ArgumentTypeMismatch"
      end
    end

    # The model's tags of the types a slot can hold.
    TAGS = { "::String" => "string", "::Integer" => "integer", "bool" => "bool", "nil" => "nil",
             "::Float" => "float", "::Regexp" => "regexp", "::Symbol" => "symbol" }.freeze

    def self.tag(type) = TAGS.fetch(type) { raise "#{type} is no type of the model" }

    def self.certify(lean, report, signatures)
      report.fetch("rows").each do |row|
        owner, helper = row.values_at("owner", "helper")
        # The tuple the written RBS declares the helper returns.
        returned = signatures.returns(owner, helper)
        raise "The written RBS declares no single return of #{owner}##{helper}" unless returned
        written = returned.delete_prefix("[").delete_suffix("]").split(",").map(&:strip)
        slots = row.fetch("slots").keys
        row.fetch("readers").each do |name, slot|
          declared = signatures.returns(owner, name) or raise "The written RBS declares no single return of #{owner}##{name}"
          # The exits are what the read of the helper found; the helper's
          # tuple and the reader's type are what the RBS declares. Lean
          # takes the reader's slot of each exit, padded with nil as Ruby
          # pads it, and compares.
          row.fetch("exits").each do |exit|
            lean.decide "checkReader", lean.tags(exit.fetch("types").map { tag(_1) }), lean.tags(written.map { tag(_1) }),
              slots.index(slot), lean.tag(tag(declared)), about: "#{owner}##{name} on the exit at line #{exit.fetch('line')}"
          end
        end
      end
    end
  end
end
