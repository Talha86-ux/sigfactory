# frozen_string_literal: true

# The contract of a has_many collection that a module extends: with
# `extend: SomeModule`, where the module's methods each return one
# literal, and with a block of one method that sums a money column over
# one value of an enum. The association's reader gives the collection
# with the module, and the module declares the methods. README.md beside
# this file says what it stands on.
#
# It runs before the schema render: it types the association's reader
# (`gives`), and the render writes it. What the relation of such a
# collection keeps is the contract extended_collections, at a place
# after the model queries wrote their interfaces.
#
# Boundary: this file reads the application's model files and the scan's
# rows. It loads no gem; association_extensions_conformance.rb extends
# collections on the bundle's own Active Record.

require "digest"
require "prism"
require "rbs"
require_relative "../../../contract"
require_relative "../../../../models/portable_schema"
require_relative "../../../../models/portable_enum"
require_relative "../../../../queries/portable_model_queries"
require_relative "../../../shapes/constants/portable_constants"

module Contracts
  class AssociationExtensions < Contract
    about "A has_many collection that a module extends, by `extend:` or by a block, gives the collection with the module, and the module has the methods its body defines with the types they return."
    # The block reads the codec of a money column, which the money stage
    # gives, so it comes after the column stages.
    after "postgres_timestamps"

    stands_on "activerecord",
      "lib/active_record/associations/builder/collection_association.rb" => [
        "def self.define_extensions(model, name, &block)", "extension = Module.new(&block)",
        "model.const_set(extension_module_name, extension)"
      ],
      "lib/active_record/reflection.rb" => [["Array(options[:extend])", "@extensions = options[:extend] ? Array(options[:extend]) : FROZEN_EMPTY_ARRAY"]],
      "lib/active_record/associations/association_scope.rb" => [["scope.extending! reflection.extensions", "scope.extending!(extensions) unless extensions.empty?"]],
      "lib/active_record/associations/collection_proxy.rb" => ["extend(*extensions) if extensions.any?"]
    at_run_time "the extensions of the association's reflection",
      guarded: "the contract reads a module that one file of the application defines once, and a block whose one method the class body writes, so the module that extends the collection is the one it read"
    # It extends a collection with a module and with a block on tables of
    # its own, and lists the methods a relation answers.
    observed_by "association_extensions_conformance"
    assumes "No other code redefines the extension's methods or extends the collection again",
      "The application's money type sums to itself, and to 0 on a relation that holds no row (the money stage)"

    # What the conformance must have seen: the module answers on the
    # collection, after where, after where.not, and after the steps that
    # follow, and not on an unrelated query or on the loaded Array.
    EXTENSION = { "proxy" => "Shelf parcels", "filtered" => "Shelf parcels", "negated" => "Shelf parcels",
      "chained" => "Shelf parcels", "independent" => false, "array" => false }.freeze
    # The block's module is the one the association names, and its sum
    # is decoded by the column's type on rows, an empty collection, and
    # the plain 0 on `none`.
    BLOCK = { "owner" => true, "proxy" => ["Cents", 19], "filtered" => ["Cents", 19],
      "empty" => ["Cents", 0], "none" => 0, "independent" => false }.freeze

    LEFT = "unsupported options"
    NAME = /\A[a-z][a-z_0-9]*\z/

    def self.write(page)
      models = page.models
      candidates = models.flat_map do |model|
        model.associations.select { _1.kind == :has_many && _1.left == LEFT }.map { [model, _1] }
      end
      return page.note(named: [], blocks: []) if candidates.empty?
      reserved = page.observed(extension: EXTENSION, block_extension: BLOCK).fetch("reserved_relation_methods")
      extensions = modules(page.files, reserved)
      named = candidates.filter_map { |model, association| named(model, association, extensions) }
      blocks = candidates.filter_map { |model, association| block(model, association, models, reserved) }
      page.note(named:, blocks:)
      rows = named + blocks
      page.add(signatures(rows)) unless rows.empty?
    end

    # The module that `extend:` names on a has_many with no block.
    def self.extension_name(call)
      return unless call.name == :has_many && !call.receiver && !call.block
      options = (call.arguments&.arguments || []).last
      return unless options.is_a?(Prism::KeywordHashNode)
      entry = options.elements.find { _1.is_a?(Prism::AssocNode) && _1.key.slice == "extend:" }
      entry.value.slice if entry&.value.is_a?(Prism::ConstantReadNode)
    end

    # The methods of a module whose every method takes nothing and returns
    # one literal, none of them a method of a relation.
    def self.module_contract(node, reserved)
      statements = node.body&.body || []
      return if statements.empty?
      methods = statements.map do |method|
        return unless method.is_a?(Prism::DefNode) && !method.receiver && !method.parameters
        name = method.name.to_s
        return unless name.match?(/\A[a-z_]\w*[!?]?\z/) && !reserved.include?(name)
        body = method.body
        return unless body.is_a?(Prism::StatementsNode) && body.body.one?
        type = PortableConstants.scalar(body.body.first) or return
        { name:, type:, line: method.location.start_line }
      end
      methods if methods.uniq { _1.fetch(:name) }.size == methods.size
    end

    # The modules the application defines once, at the top of a file of
    # its models or its lib, with the methods each gives.
    def self.modules(files, reserved)
      definitions = files.select { |path, _| path.start_with?("app/models/", "lib/") }.flat_map do |path, source|
        PortableSchema.parse(source).grep(Prism::ModuleNode).filter_map do |node|
          name = node.constant_path.slice
          [name, path, node] if name.match?(/\A[A-Z]\w*\z/)
        end
      end
      definitions.group_by(&:first).filter_map do |name, rows|
        next unless rows.one?
        _, path, node = rows.first
        methods = module_contract(node, reserved)
        [name, { path:, sha256: Digest::SHA256.hexdigest(files.fetch(path)), methods: }] if methods
      end.to_h
    end

    # A has_many with `extend:` and a module from `modules`.
    def self.named(model, association, extensions)
      call = association.call or return
      arguments = call.arguments.arguments.drop(1)
      scope = arguments.first if arguments.first.is_a?(Prism::LambdaNode)
      return if scope && !PortableModelQueries.order_columns(scope)
      module_name = extension_name(call)
      implementation = extensions[module_name] or return
      scanned = association.allowing(extension: module_name)
      return unless scanned[:type] && association.name.match?(NAME)
      collection = "::#{model.name}::_#{stem(association.name)}"
      association.gives("(#{collection} & ::#{module_name})", **scanned.except(:type), extension: module_name)
      { owner: model.name, association: association.name, module: module_name, interface: collection,
        target: scanned.fetch(:target), line: association[:line], **implementation }
    end

    # A has_many whose block defines one method that sums a money column
    # of the target over one value of one of its enums.
    def self.block(model, association, models, reserved)
      name = association.name
      return unless name.match?(/\A[a-z][a-z0-9]*(?:_[a-z][a-z0-9]*)*\z/)
      line = association[:line]
      return unless model.source.lines.fetch(line - 1).rstrip.match?(/\A\s*has_many :#{name} do\z/)
      call = association.call
      return unless call && call.arguments&.arguments&.one?
      method = method_contract(call.block, reserved) or return
      scanned = association.allowing(block_extension: true)
      return unless scanned[:type]
      target = models.find { _1.name == scanned[:target] }
      return unless target.columns.any? { _1.name == method[:column] && _1[:codec] == :money }
      enums = PortableEnum.contracts(target.klass, target.row)
      return unless enums.any? { _1[:name] == method[:field] && _1[:mapping].key?(method[:value]) }
      constant = "#{stem(name)}AssociationExtension"
      return if model.source.match?(/\b#{constant}\b/)
      module_name = "#{model.name}::#{constant}"
      interface = "::#{model.name}::_#{stem(name)}"
      association.gives("(#{interface} & ::#{module_name})", **scanned.except(:type), block_extension: module_name)
      { owner: model.name, association: name, module: module_name, interface:, target: scanned.fetch(:target),
        line:, path: model.path, sha256: Digest::SHA256.hexdigest(model.source), methods: [method], block: true }
    end

    # The one method of a block: `where(enum: "value").sum(:column)`.
    def self.method_contract(block, reserved)
      return unless block.is_a?(Prism::BlockNode) && !block.parameters && block.body&.body&.one?
      method = block.body.body.first
      return unless method.is_a?(Prism::DefNode) && !method.receiver && !method.parameters && method.body&.body&.one?
      name = method.name.to_s
      return unless name.match?(/\A[a-z_]\w*[!?]?\z/) && !reserved.include?(name)
      result = aggregate(method.body.body.first) or return
      result.merge(name:, type: "(::Money | 0)", line: method.location.start_line)
    end

    def self.aggregate(call)
      return unless call.is_a?(Prism::CallNode) && call.name == :sum && !call.block
      arguments = call.arguments&.arguments
      return unless arguments&.one? && arguments.first.is_a?(Prism::SymbolNode)
      column = PortableSchema.literal(arguments.first) or return
      filter = call.receiver
      return unless filter.is_a?(Prism::CallNode) && filter.name == :where && !filter.receiver && !filter.block
      filters = filter.arguments&.arguments
      return unless filters&.one? && filters.first.is_a?(Prism::KeywordHashNode) && filters.first.elements.one?
      entry = filters.first.elements.first
      return unless entry.is_a?(Prism::AssocNode) && entry.key.is_a?(Prism::SymbolNode) && entry.value.is_a?(Prism::StringNode)
      field = PortableSchema.literal(entry.key) or return
      { column:, field:, value: entry.value.unescaped }
    end

    def self.stem(name) = name.split("_").map(&:capitalize).join

    # The module of each row, once, with its methods, and the collection
    # interface of each row, which includes the target's rows. A block's
    # module runs on that collection.
    def self.signatures(rows)
      modules = rows.uniq { _1.fetch(:module) }.map do |row|
        methods = row.fetch(:methods).map { "  def #{_1.fetch(:name)}: () -> #{_1.fetch(:type)}\n" }.join
        self_type = " : #{row.fetch(:interface)}" if row[:block]
        "module ::#{row.fetch(:module)}#{self_type}\n#{methods}end\n"
      end
      interfaces = rows.map { "interface #{_1.fetch(:interface)}\n  include ::#{_1.fetch(:target)}::_Rows\nend\n" }
      (modules + interfaces).join
    end

    # The reader gives the collection with the module, and the module's
    # methods return their types; a wrong type is refused.
    def self.examples(probe, report)
      (report.fetch("named") + report.fetch("blocks")).each do |row|
        owner, association, mod = row.values_at("owner", "association", "module")
        method = row.fetch("methods").first
        name, type = method.values_at("name", "type")
        probe.accepts "owner.#{association}.#{name}", owner: "::#{owner}", as: type
        probe.refuses "owner.#{association}.#{name}", owner: "::#{owner}", as: type == "::Integer" ? "::String" : "::Integer"
        probe.accepts "extended.#{name}", extended: "::#{mod}", as: type
      end
    end

    # The reader of each row gives the collection with the module, and
    # the module declares each method with its type.
    def self.certify(lean, report, signatures)
      raise "Changed extension conformance" unless report.dig("observations", "extension") == EXTENSION
      raise "Changed association block conformance" unless report.dig("observations", "block_extension") == BLOCK
      (report.fetch("named") + report.fetch("blocks")).each do |row|
        owner, association, mod, collection = row.values_at("owner", "association", "module", "interface")
        reader = signatures.returns("::#{owner}", association.to_sym, kind: :instance) or raise "#{owner}##{association} is not declared once"
        methods = row.fetch("methods").map { lean.tuple(lean.word(_1.fetch("name")), lean.string(RBS::Parser.parse_type(_1.fetch("type")).to_s)) }
        declared = row.fetch("methods").map do |method|
          type = signatures.returns("::#{mod}", method.fetch("name").to_sym, kind: :instance) or raise "#{mod}##{method.fetch('name')} is not declared once"
          lean.tuple(lean.word(method.fetch("name")), lean.string(type))
        end
        parsed = RBS::Parser.parse_type(reader)
        members = (parsed.is_a?(RBS::Types::Intersection) ? parsed.types : [parsed]).map { lean.string(_1.to_s) }
        lean.decide "written", lean.word(collection), lean.word("::#{mod}"), lean.list(members), lean.list(methods), lean.list(declared),
          about: "#{owner}##{association}"
      end
    end
  end
end
