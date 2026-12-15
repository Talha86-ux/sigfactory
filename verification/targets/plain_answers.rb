# frozen_string_literal: true

# Holds what the rounds of types from bodies decided on a plain gem (its
# `.sigfactory/results.json`) to the types the gem's authors wrote by hand,
# which are the answer key. Per method result, per instance variable, and
# per parameter, a decision is the same type, a wider one, untyped, or
# another type. Another type is a finding: either sigfactory or the hand
# is wrong, so every such line is printed in full.
# "Wider" is read from the members of the two unions, not from a subtype
# check: a type holds the hand's when it has every member the hand's has.
# A type wider by subtyping alone, such as Numeric for Integer, is printed
# as different, which costs a line to read and never hides one.
# It also counts the fields of the records the gem defines with literal
# members (Struct.new, Data.define), and how many of them every call of
# `new` in the gem fills, which sizes a rule that reads them from the calls.
#   ruby verification/targets/plain_answers.rb <results.json> <project root> <hand signature folder>...
require "json"
require "prism"
require "rbs"

module PlainAnswers
  KINDS = %w[methods variables parameters].freeze

  # The members of a type's union, with optionals and nested unions
  # flattened, `instance` read as the owner, and every name made absolute,
  # since a name the hand's folders do not declare, such as a library's
  # class, stays relative after the environment resolves the rest.
  def self.members(text, owner)
    walk = lambda do |type|
      case type
      when RBS::Types::Union then type.types.flat_map(&walk)
      when RBS::Types::Optional then [*walk.call(type.type), RBS::Types::Bases::Nil.new(location: nil)]
      when RBS::Types::Bases::Instance then [RBS::Parser.parse_type(owner)]
      else [type]
      end
    end
    walk.call(RBS::Parser.parse_type(text).map_type_name { _1.absolute! }).uniq(&:to_s)
  end

  # Whether one type holds another as written: the same text, untyped, or
  # the same class or tuple whose arguments each hold the other's.
  def self.holds?(mine, theirs)
    return true if mine.is_a?(RBS::Types::Bases::Any) || mine.to_s == theirs.to_s
    return theirs.types.any? { holds?(mine, _1) } if theirs.is_a?(RBS::Types::Intersection)

    case [mine, theirs]
    in [RBS::Types::ClassInstance, RBS::Types::Literal] if mine.args.empty?
      LITERALS.fetch(mine.name.to_s, []).any? { theirs.literal.is_a?(_1) }
    in [RBS::Types::Bases::Bool, RBS::Types::Literal]
      [true, false].include?(theirs.literal)
    in [RBS::Types::ClassInstance, RBS::Types::ClassInstance] if mine.name == theirs.name && mine.args.size == theirs.args.size
      mine.args.zip(theirs.args).all? { |left, right| union_holds?(left, right) }
    in [RBS::Types::Tuple, RBS::Types::Tuple] if mine.types.size == theirs.types.size
      mine.types.zip(theirs.types).all? { |left, right| union_holds?(left, right) }
    in [RBS::Types::ClassInstance, RBS::Types::Tuple] if mine.name.to_s == "::Array" && mine.args.size == 1
      theirs.types.all? { union_holds?(mine.args.first, _1) }
    else
      false
    end
  end

  # The class that holds each kind of literal RBS can write.
  LITERALS = { "::Symbol" => [Symbol], "::String" => [String], "::Integer" => [Integer] }.freeze

  # Whether a type names an alias, such as `Prism::node`, whose expansion
  # lives in a library's signatures that the key's folders may not hold.
  # Such a line cannot be judged here, so it is counted apart.
  def self.alias?(type)
    found = false
    walk = lambda do |node|
      found ||= node.is_a?(RBS::Types::Alias)
      node.each_type(&walk) if node.respond_to?(:each_type)
    end
    walk.call(type)
    found
  end

  def self.union_holds?(mine, theirs)
    left = flat(mine)
    flat(theirs).all? { |member| left.any? { holds?(_1, member) } }
  end

  def self.flat(type)
    case type
    when RBS::Types::Union then type.types.flat_map { flat(_1) }
    when RBS::Types::Optional then [*flat(type.type), RBS::Types::Bases::Nil.new(location: nil)]
    else [type]
    end
  end

  # The hand's types, keyed as the results key them: each method's result
  # (the union of its overloads' results), each instance variable, and each
  # named parameter of each method.
  def self.hand(folders)
    loader = RBS::EnvironmentLoader.new
    folders.each { loader.add(path: Pathname(_1)) }
    env = RBS::Environment.from_loader(loader).resolve_type_names
    key = { "methods" => {}, "variables" => {}, "parameters" => {} }
    env.class_decls.each do |name, entry|
      next if entry.each_decl.none? { |decl| folders.any? { decl.location&.buffer&.name.to_s.start_with?(File.expand_path(_1)) } }

      owner = name.to_s
      entry.each_decl.each do |decl|
        decl.members.each { member(key, owner, _1) }
      end
    end
    key
  end

  def self.member(key, owner, member)
    case member
    when RBS::AST::Members::MethodDefinition
      singleton = member.kind != :instance
      types = member.overloads.map(&:method_type)
      key["methods"][method_name(owner, member.name, singleton)] = types.map { _1.type.return_type.to_s }.uniq.join(" | ")
      return if singleton

      types.each do |type|
        fn = type.type
        next unless fn.is_a?(RBS::Types::Function)

        params = [*fn.required_positionals, *fn.optional_positionals, *fn.trailing_positionals].filter_map { [_1.name.to_s, _1.type.to_s] if _1.name }
        params += [*fn.required_keywords, *fn.optional_keywords].map { |name, param| [name.to_s, param.type.to_s] }
        params.each do |name, text|
          slot = "#{owner}##{member.name}(#{name})"
          key["parameters"][slot] = [key["parameters"][slot], text].compact.uniq.join(" | ")
        end
      end
    when RBS::AST::Members::InstanceVariable
      key["variables"]["#{owner} #{member.name}"] = member.type.to_s
    when RBS::AST::Members::AttrReader, RBS::AST::Members::AttrAccessor
      key["methods"][method_name(owner, member.name, member.kind != :instance)] = member.type.to_s
      variable = member.ivar_name.nil? ? :"@#{member.name}" : member.ivar_name
      key["variables"]["#{owner} #{variable}"] = member.type.to_s if variable && member.kind == :instance
    end
  end

  def self.method_name(owner, name, singleton) = "#{owner}#{singleton ? '.' : '#'}#{name}"

  NAMES = {
    "methods" => ->(row) { method_name(row.fetch("owner"), row.fetch("name"), row.fetch("singleton")) },
    "variables" => ->(row) { "#{row.fetch('owner')} #{row.fetch('name')}" },
    "parameters" => ->(row) { "#{row.fetch('owner')}##{row.fetch('method')}(#{row.fetch('parameter')})" }
  }.freeze

  # One decision against the key: :same, :wider, :untyped, :narrower (the
  # hand's type holds sigfactory's), :alias (an alias this cannot expand),
  # :different,
  # :void (the hand says nothing of the value), :hand_untyped, or :no_key.
  def self.verdict(mine, theirs, owner)
    return :no_key if theirs.nil?
    return :void if theirs == "void"
    return :untyped if mine.nil?
    return :hand_untyped if theirs == "untyped"

    left = members(mine, owner)
    right = members(theirs, owner)
    return :same if left.map(&:to_s).sort == right.map(&:to_s).sort
    return :wider if right.all? { |member| left.any? { holds?(_1, member) } }
    return :narrower if left.all? { |member| right.any? { holds?(_1, member) } }
    return :alias if (left + right).any? { alias?(_1) }

    :different
  end

  # A reason with its code and its places taken out, so the reasons of one
  # rule count together.
  def self.reason(text)
    text.to_s.gsub(/`[^`]*`/, "`…`").gsub(/\(the def at [^)]*\)/, "(the def at …)").gsub(/\b[\w\/.]+\.rb:\d+/, "…")
  end

  def self.compare(results, key)
    KINDS.to_h do |kind|
      rows = results.fetch(kind).map do |row|
        name = NAMES.fetch(kind).call(row)
        [name, verdict(row["type"], key.fetch(kind)[name], row.fetch("owner")), row["type"], key.fetch(kind)[name], row["reason"]]
      end
      [kind, rows]
    end
  end

  VERDICTS = %i[same wider untyped narrower alias different hand_untyped void no_key].freeze

  # The fields of each record the texts define with literal members, and
  # how many of them the calls of its `new` fill: a field counts when there
  # is a call and every call passes it, by place or by keyword.
  def self.records(texts)
    records = {}
    calls = Hash.new { |hash, name| hash[name] = [] }
    texts.each do |text|
      queue = [[Prism.parse(text).value, []]]
      while (node, nesting = queue.shift)
        case node
        when Prism::ConstantWriteNode
          fields = fields_of(node.value)
          records[[*nesting, node.name.to_s].join("::")] = fields if fields
        when Prism::ClassNode
          fields = fields_of(node.superclass)
          records[[*nesting, node.constant_path.slice].join("::")] = fields if fields
        when Prism::CallNode
          calls[node.receiver.slice.split("::").last] << node if node.name == :new && (node.receiver.is_a?(Prism::ConstantReadNode) || node.receiver.is_a?(Prism::ConstantPathNode))
        end
        inner = node.is_a?(Prism::ClassNode) || node.is_a?(Prism::ModuleNode) ? [*nesting, node.constant_path.slice] : nesting
        node.compact_child_nodes.each { queue << [_1, inner] }
      end
    end
    records.to_h do |name, fields|
      made = calls[name.split("::").last].select { _1.name == :new }
      [name, { "fields" => fields.size, "called" => made.size, "filled" => fields.each_with_index.count { |field, index| made.any? && made.all? { fills?(_1, field, index) } } }]
    end
  end

  def self.fields_of(node)
    return unless node.is_a?(Prism::CallNode) && node.receiver.is_a?(Prism::ConstantReadNode)
    return unless (node.receiver.name == :Struct && node.name == :new) || (node.receiver.name == :Data && node.name == :define)

    arguments = node.arguments&.arguments || []
    names = arguments.take_while { _1.is_a?(Prism::SymbolNode) }
    names.map(&:unescaped) unless names.empty?
  end

  def self.fills?(call, field, index)
    arguments = call.arguments&.arguments || []
    return false if arguments.any? { _1.is_a?(Prism::SplatNode) || (_1.is_a?(Prism::KeywordHashNode) && _1.elements.any?(Prism::AssocSplatNode)) }

    keywords = arguments.grep(Prism::KeywordHashNode).flat_map(&:elements).filter_map { _1.key.unescaped if _1.key.is_a?(Prism::SymbolNode) }
    return keywords.include?(field) unless keywords.empty?

    arguments.size > index
  end

  def self.report(compared, records, out = $stdout)
    compared.each do |kind, rows|
      counts = VERDICTS.to_h { |verdict| [verdict, rows.count { _1[1] == verdict }] }
      out.puts "#{kind}: #{rows.size} decided; #{VERDICTS.map { "#{_1} #{counts[_1]}" }.join(', ')}"
      rows.select { %i[narrower different].include?(_1[1]) }.sort.each { out.puts "  #{_1[1]} #{_1[0]}: sigfactory #{_1[2]} / hand #{_1[3]}" }
      rows.select { _1[1] == :hand_untyped }.sort.each { out.puts "  hand untyped #{_1[0]}: sigfactory #{_1[2]}" }
    end
    reasons = compared.values.flatten(1).select { _1[1] == :untyped }.map { reason(_1[4]) }.tally.sort_by { [-_2, _1] }
    out.puts "untyped reasons (#{reasons.sum { _2 }}):"
    reasons.first(10).each { out.puts "  #{_2} #{_1}" }
    fields = records.values
    out.puts "records: #{records.size}, fields #{fields.sum { _1['fields'] }}, " \
             "with a call of new #{fields.select { _1['called'].positive? }.sum { _1['fields'] }}, " \
             "filled by every call #{fields.sum { _1['filled'] }}"
  end

  def self.main(results_path, root, *folders)
    results = JSON.parse(File.read(results_path))
    texts = Dir.glob(File.join(root, "lib", "**", "*.rb")).sort.map { File.read(_1, encoding: "UTF-8") }
    report(compare(results, hand(folders)), records(texts))
  end
end

PlainAnswers.main(*ARGV) if $PROGRAM_NAME == __FILE__
