# frozen_string_literal: true

require_relative "../models/portable_schema"

module PortableConstants
  def self.scalar(node)
    case node
    when Prism::IntegerNode then "::Integer"
    when Prism::FloatNode then "::Float"
    when Prism::RegularExpressionNode then "::Regexp"
    when Prism::TrueNode, Prism::FalseNode then "bool"
    when Prism::NilNode then "nil"
    when Prism::StringNode then "::String"
    when Prism::SymbolNode then "::Symbol"
    end
  end

  def self.frozen_container(node)
    return unless node.is_a?(Prism::CallNode) && node.name == :freeze &&
                  node.arguments.nil? && node.block.nil? && !node.safe_navigation?
    case value = node.receiver
    when Prism::ArrayNode
      element_types = value.elements.map { scalar(_1) }.uniq
      "::Array[#{element_types.first}]" if element_types.one? && element_types.first
    when Prism::HashNode
      return unless value.elements.all? { _1.is_a?(Prism::AssocNode) }
      keys = value.elements.map { scalar(_1.key) }.uniq
      values = value.elements.map { scalar(_1.value) }.uniq
      "::Hash[#{keys.first}, #{values.first}]" if keys.one? && values.one? && keys.first && values.first
    end
  end

  # Names alone can overestimate collisions between unrelated namespaces.
  # This avoids trying to resolve indirect writes through class aliases.
  def self.changes(files)
    names = Hash.new(0)
    unknown = false
    files.each_value do |source|
      Prism.parse(source).value.breadth_first_search do |node|
        if node.type.to_s.match?(/\Aconstant(_path)?_.*(?:write|target)_node\z/)
          target = node.respond_to?(:target) ? node.target : node
          names[target.name] += 1 if target.respond_to?(:name)
        elsif node.is_a?(Prism::CallNode)
          args = node.arguments&.arguments || []
          method = node.name
          if %i[send __send__ public_send].include?(method) && args.first.is_a?(Prism::SymbolNode)
            method = args.first.unescaped.to_sym
            args = args.drop(1)
          end
          if %i[const_set remove_const autoload private_constant].include?(method)
            operands = method == :private_constant ? args : args.take(1)
            operands.each do |arg|
              if arg.is_a?(Prism::SymbolNode) || arg.is_a?(Prism::StringNode)
                names[arg.unescaped.to_sym] += 1
              else
                unknown = true
              end
            end
          end
        end
        false
      end
    end
    [names, unknown]
  end

  def self.render(files, models, text)
    names, unknown = changes(files)
    groups = PortableSchema.model_nodes(files, true)
    rows = []
    models.each do |model|
      owner = model.fetch(:owner)
      next unless groups[owner].one?
      path, node = groups[owner].first
      next unless node.body.is_a?(Prism::StatementsNode)
      node.body.body.grep(Prism::ConstantWriteNode).each do |stmt|
        name = stmt.name
        next unless name.match?(/\A[A-Z][A-Za-z0-9_]*\z/)
        value = stmt.value
        type = scalar(value) || frozen_container(value)
        reason = if unknown || names[name] != 1
                   "possible reassignment or visibility change"
                 elsif !type
                   "unsupported initializer"
                 end
        row = { owner:, name:, path:, line: stmt.location.start_line, type: reason ? nil : type,
                initializer: value.type, reason: }
        rows << row
        # A value no rule types, such as `10.minutes`, still names a
        # constant others read; it is declared untyped.
        text += "::#{owner}::#{name}: #{reason ? 'untyped' : type}\n" unless reason && reason != "unsupported initializer"
      end
    end
    [text, { rows:, assumptions: ["ordinary literal and freeze behavior", "no dynamic namespace writes or monkey patches",
      "container contents have nominal element types, without fixed lengths or values"] }]
  end

  def self.probe(signature, report)
    rows = report[:rows].select { _1[:type] }
    return 0 if rows.empty?
    body = ["class ConstantProbe"]
    rbs = ["class ::ConstantProbe"]
    failures = []
    rows.each_with_index do |row, i|
      name = "::#{row[:owner]}::#{row[:name]}"
      rbs << "  def read_#{i}: () -> #{row[:type]}"
      body << "  def read_#{i} = #{name}"
      rbs << "  def changed_#{i}: () -> #{row[:type]}"
      body << "  def changed_#{i} = #{name}__MISSING"
      failures << [body.size, "Ruby::UnknownConstant"]
    end
    diagnostics = Portable.measure({ "app/constant_probe.rb" => (body << "end").join("\n") },
                                   signature + (rbs << "end").join("\n"))[:diagnostics]
    actual = diagnostics.map { _1.values_at(:line, :id) }.sort
    raise "Constant diagnostics: #{actual - failures}, missing #{failures - actual}" unless actual == failures
    rows.size
  end
end
