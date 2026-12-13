# frozen_string_literal: true

# Parse the constructor overloads and the reader independently of the emitter.
# The Lean goal compares the constructor's stored position with the type variable.
require "json"
require "rbs"
require "digest"

module ConstructorCertificates
  def self.signature_slot(entry, declaration)
    name = "::#{entry.fetch("owner")}"
    raise "Unexpected owner" unless declaration.name.to_s == name && declaration.type_params.map(&:to_s) == ["T"]
    constructor, initializer, reader = declaration.members
    raise "Unexpected members" unless declaration.members.size == 3 && constructor.kind == :singleton && constructor.name == :new
    raise "Changed attribute" unless reader.is_a?(RBS::AST::Members::AttrReader) && reader.kind == :instance &&
                                     reader.name.to_s == entry.fetch("reader") && reader.type.to_s == "T"

    signatures = constructor.overloads.map(&:method_type)
    arguments = signatures.first.type.required_positionals.map { _1.type.to_s }
    raise "Missing shared variable" unless arguments.count("A") == 1 && (arguments - %w[A top]).empty?
    keywords = entry.fetch("keywords").map { "?#{_1}: top" }
    expected = ["[A] (#{(arguments + keywords).join(', ')}) -> #{name}[A]"]
    if entry["default"]
      omitted = Array.new(entry.fetch("positionals").size - 1, "top") + keywords
      expected << "(#{omitted.join(', ')}) -> #{name}[::String]"
    end
    raise "Unexpected overloads" unless signatures.map(&:to_s) == expected
    inputs = arguments.map { |arg| arg == "A" ? (entry["default"] ? "?T" : "T") : arg }
    expected_init = "(#{(inputs + keywords).join(', ')}) -> void"
    raise "Changed initializer" unless initializer.name == :initialize && initializer.kind == :instance &&
                                       initializer.visibility == :private && initializer.overloads.map { _1.method_type.to_s } == [expected_init]
    [arguments.size, arguments.index("A")]
  end

  def self.render(entries, text)
    declarations = RBS::Parser.parse_signature(text).last
    raise "Unexpected declarations" unless declarations.size == entries.size && entries.any?

    lines = ["import Constructor", "open Sigfactory.Constructor", ""]
    entries.zip(declarations).each_with_index do |(entry, declaration), index|
      n = entry.fetch("positionals").size
      slot = entry.fetch("slot")
      raise "Invalid slot" unless slot.is_a?(Integer) && slot.between?(0, n - 1)
      arity, projected = signature_slot(entry, declaration)
      lines << "theorem stored_#{index} : Preserves ⟨#{n}, #{slot}⟩ ⟨#{arity}, #{projected}⟩ := verified _ _ (by decide)"
    end
    lines.join("\n") + "\n"
  end
end

if $PROGRAM_NAME == __FILE__
  dir = ARGV.fetch(0)
  entries = JSON.parse(File.read(File.join(dir, "constructors.json"))).fetch("verified")
  entries.each do |entry|
    path = File.expand_path("../../test/fixture/shop/#{entry.fetch("path")}", __dir__)
    abort "Changed constructor source" unless Digest::SHA256.file(path).hexdigest == entry.fetch("sha256")
  end
  proof = ConstructorCertificates.render(entries, File.read(File.join(dir, "constructors.rbs")))
  File.write(File.join(dir, "Stored.lean"), proof)
end
