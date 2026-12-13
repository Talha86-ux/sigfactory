# frozen_string_literal: true

require_relative "constructor_certificates"

module DependencyStorageCertificates
  def self.multi_slots(row, declaration)
    members = declaration.members
    constructor, initializer, *readers = members
    raise "Unexpected constructor" unless constructor.kind == :singleton && constructor.name == :new &&
      constructor.overloads.one? && initializer.kind == :instance && initializer.name == :initialize &&
      initializer.visibility == :private && initializer.overloads.one?
    result = constructor.overloads.first.method_type
    function = result.type
    owner = "::#{row.fetch('owner')}"
    arity = row.fetch("positionals").size
    parameters = declaration.type_params.map(&:to_s)
    variables = result.type_params.map(&:to_s)
    return_type = function.return_type
    raise "Missing shared class variables" unless return_type.is_a?(RBS::Types::ClassInstance) &&
      return_type.name.to_s == owner && return_type.args.map(&:to_s) == variables &&
      parameters.size == variables.size
    arguments = function.required_positionals.map { _1.type.to_s }
    expected_keywords = row.fetch("keywords").to_h { [_1.to_sym, "top"] }
    closed = !result.block && function.optional_positionals.empty? && function.trailing_positionals.empty? &&
             function.required_keywords.empty? && !function.rest_positionals && !function.rest_keywords
    raise "Unexpected entry parameters" unless closed && arguments.size == arity && (arguments - variables - ["top"]).empty? &&
      variables.all? { |variable| arguments.count(variable) == 1 } &&
      function.optional_keywords.transform_values { _1.type.to_s } == expected_keywords
    substitution = variables.zip(parameters).to_h
    expected_init = (arguments.map { substitution.fetch(_1, _1) } + row.fetch("keywords").map { "?#{_1}: top" }).join(", ")
    raise "Unexpected initializer type" unless initializer.overloads.first.method_type.to_s == "(#{expected_init}) -> void"
    raise "Missing readers" unless readers.size == row.fetch("readers").size

    readers.zip(row.fetch("readers")).map do |reader, contact|
      raise "Unexpected reader" unless reader.kind == :instance && reader.name.to_s == contact.fetch("reader")
      if contact["direct"]
        raise "Unexpected reader overloads" unless reader.is_a?(RBS::AST::Members::MethodDefinition) && reader.overloads.one?
        method_type = reader.overloads.first.method_type
        type_name = method_type.type.return_type.to_s
        raise "Unexpected reader type" unless method_type.to_s == "() -> #{type_name}"
      else
        raise "Unexpected reader kind" unless reader.is_a?(RBS::AST::Members::AttrReader)
        type_name = reader.type.to_s
      end
      variable = variables.fetch(parameters.index(type_name))
      [arity, contact.fetch("slot"), arguments.index(variable)]
    end
  end

  def self.render(entries, text)
    declarations = RBS::Parser.parse_signature(text).last.grep(RBS::AST::Declarations::Class)
    raise "Missing class declarations" unless declarations.size == entries.size
    lines = ["import Constructor", "open Sigfactory.Constructor"]
    entries.zip(declarations).each do |row, declaration|
      raise "Missing identity evidence" unless row.fetch("identity_checks").positive?
      raise "Unexpected owner" unless declaration.name.to_s == "::#{row.fetch('owner')}"
      slots = if row["readers"]
                multi_slots(row, declaration)
              else
                arity, projected = ConstructorCertificates.signature_slot(row, declaration)
                [[arity, row.fetch("slot"), projected]]
              end
      slots.each do |arity, observed, declared|
        lines << "theorem stored_#{lines.size} : Preserves ⟨#{arity}, #{observed}⟩ ⟨#{arity}, #{declared}⟩ := verified _ _ (by decide)"
      end
    end
    lines.join("\n") + "\n"
  end
end

if $PROGRAM_NAME == __FILE__
  dir = ARGV.fetch(0)
  entries = JSON.parse(File.read(File.join(dir, "dependency_storage.json"))).fetch("verified")
  text = File.read(File.join(dir, "dependency_storage.rbs"))
  proof = DependencyStorageCertificates.render(entries, text)
  File.write(File.join(dir, "DependencyStored.lean"), proof)
end
