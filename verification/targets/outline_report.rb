# frozen_string_literal: true

# Compare what Outline sees in a gem's source with its signatures.
# Only the explanation of a miss uses the source index. Neither reader
# loads the gem, and no signature can add a name to the source side.
require "json"
require "rbs"
require_relative "../../lib/sigfactory/outline"

class OutlineReport
  Members = RBS::AST::Members
  Types = RBS::Types
  Declarations = RBS::AST::Declarations

  def initialize
    @found = {}
    @hand = {}
    @reasons = {}
    @records = {}
    @types = { results: Hash.new(0), parameters: Hash.new(0) }
  end

  def read(root)
    Dir.glob("lib/**/*.rb", base: root).each do |path|
      source = File.read(File.join(root, path))
      Sigfactory::Outline.of(source).each do |owner|
        @found[owner.name] = [owner.kind]
        owner.defined_methods.each do |method|
          key = owner.name + (method.singleton ? "." : "#") + method.name
          @found[key] = [self.class.shape(method.parameters.map { [_1.kind, _1.name] })]
        end
      end
      index(Prism.parse(source).value)
    end
    Dir.glob(["sig/generated/**/*.rbs", "sig/*.rbs"], base: root).each do |path|
      declarations(RBS::Parser.parse_signature(File.read(File.join(root, path))).last)
    end
    report
  end

  # Positional names are documentation. Keyword names are part of a call,
  # but the order in which callers give them is free.
  def self.shape(params)
    keys, rest = params.partition { |kind, _| %w[key keyreq].include?(kind) }
    rest.map(&:first) + keys.sort.map { |kind, name| "#{kind}:#{name}" }
  end

  def self.category(type)
    case type
    when Types::Bases::Any then "untyped"
    when Types::Optional then "nil union"
    when Types::Union
      type.types.any? { _1.is_a?(Types::Bases::Nil) } ? "nil union" : "other"
    when Types::ClassInstance then type.args.empty? ? "class" : "container"
    when Types::Tuple, Types::Record then "container"
    when Types::Proc then "block"
    else "other"
    end
  end

  private

  def qualified(owner, name)
    return name.delete_prefix("::") if name.start_with?("::")
    [owner, name].compact.join("::")
  end

  # Keep the owner on each reason: another class can define the same name.
  def index(node, owner = nil, singleton: false, block: false)
    case node
    when Prism::ClassNode, Prism::ModuleNode
      name = qualified(owner, node.constant_path.slice)
      index(node.body, name) if node.body
      return
    when Prism::ConstantWriteNode, Prism::ConstantPathWriteNode
      call = node.value
      if call.is_a?(Prism::CallNode)
        kind = "#{call.receiver&.slice}.#{call.name}".delete_prefix("::")
        if %w[Data.define Struct.new].include?(kind)
          name = qualified(owner, node.is_a?(Prism::ConstantWriteNode) ? node.name.to_s : node.target.slice)
          @records[name] = kind
          %w[.new .members #members].each { @records[name + _1] = kind }
          call.arguments&.arguments&.grep(Prism::SymbolNode)&.each do |field|
            key = "#{name}##{field.unescaped}"
            @records[key] = kind
            @records["#{key}="] = kind if kind == "Struct.new"
          end
          index(call.block, name) if call.block
          return
        end
      end
    when Prism::SingletonClassNode
      singleton = true
    when Prism::BlockNode
      block = true
    when Prism::DefNode
      reason = singleton ? "class << self" : "def in a block"
      @reasons["#{owner}#{singleton || node.receiver ? "." : "#"}#{node.name}"] = reason if singleton || block
    when Prism::CallNode
      if %i[attr attr_reader attr_writer attr_accessor define_method define_singleton_method alias_method].include?(node.name)
        side = singleton || node.name == :define_singleton_method ? "." : "#"
        args = node.arguments&.arguments || []
        args = args.take(1) unless node.name.to_s.start_with?("attr")
        args.each do |arg|
          next unless arg.is_a?(Prism::SymbolNode) || arg.is_a?(Prism::StringNode)
          key = "#{owner}#{side}#{arg.unescaped}"
          case node.name
          when :alias_method then @reasons[key] = "alias"
          when :define_method, :define_singleton_method then @reasons[key] = "define_method"
          else
            @reasons[key] = "attr_*" unless node.name == :attr_writer
            @reasons["#{key}="] = "attr_*" if %i[attr_writer attr_accessor].include?(node.name)
          end
        end
      end
    when Prism::AliasMethodNode
      @reasons["#{owner}#{singleton ? "." : "#"}#{node.new_name.unescaped}"] = "alias" if node.new_name.is_a?(Prism::SymbolNode)
    end
    node.compact_child_nodes.each { index(_1, owner, singleton:, block:) }
  end

  def declarations(nodes, owner = nil)
    nodes.each do |node|
      case node
      when Declarations::Class, Declarations::Module
        name = qualified(owner, node.name.to_s)
        @hand[name] = [node.is_a?(Declarations::Class) ? "class" : "module"]
        declarations(node.members, name)
      when Members::MethodDefinition
        shapes = node.overloads.map { signature(_1.method_type) }
        (@hand["#{owner}##{node.name}"] ||= []).concat(shapes) if node.instance?
        (@hand["#{owner}.#{node.name}"] ||= []).concat(shapes) if node.singleton?
      when Members::Attribute
        key = "#{owner}#{node.kind == :singleton ? "." : "#"}#{node.name}"
        type = self.class.category(node.type)
        unless node.is_a?(Members::AttrWriter)
          @hand[key] = [[]]
          @types[:results][type] += 1
        end
        unless node.is_a?(Members::AttrReader)
          @hand["#{key}="] = [["req"]]
          @types[:results][type] += 1
          @types[:parameters][type] += 1
        end
      when Members::Alias
        prefix = "#{owner}#{node.singleton? ? "." : "#"}"
        @hand[prefix + node.new_name.to_s] = @hand.fetch(prefix + node.old_name.to_s, [])
      end
    end
  end

  def signature(method)
    fn = method.type
    @types[:results][self.class.category(fn.return_type)] += 1
    return ["unknown"] unless fn.is_a?(Types::Function)

    fn.each_param { @types[:parameters][self.class.category(_1.type)] += 1 }
    params = [["req"]] * fn.required_positionals.size + [["opt"]] * fn.optional_positionals.size
    params << ["rest"] if fn.rest_positionals
    params.concat([["req"]] * fn.trailing_positionals.size)
    fn.required_keywords.each_key { params << ["keyreq", _1] }
    fn.optional_keywords.each_key { params << ["key", _1] }
    params << ["keyrest"] if fn.rest_keywords
    if method.block
      @types[:parameters]["block"] += 1
      params << ["block"]
    end
    self.class.shape(params)
  end

  def report
    rows = (@found.keys | @hand.keys).sort.map do |name|
      found = @found[name]
      hand = @hand[name]
      status = if !hand then "extra"
               elsif !found then "missed"
               elsif (found & hand).empty? then "different"
               else "same"
               end
      owner = name.split(/[.#]/).first
      reason = @reasons[name] || @records[name] || "other" if status == "missed"
      { name:, kind: name == owner ? "namespace" : "method", status:, found:, hand:, reason: }.compact
    end
    { totals: rows.group_by { _1[:kind] }.transform_values { |group| group.map { _1[:status] }.tally },
      misses: rows.filter_map { _1[:reason] }.tally, types: @types, rows: }
  end
end

puts JSON.pretty_generate(OutlineReport.new.read(ARGV.fetch(0))) if $PROGRAM_NAME == __FILE__
