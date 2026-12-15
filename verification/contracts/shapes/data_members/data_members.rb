# frozen_string_literal: true

# Give a literal Data class its readers and the methods in its block.
# The constants contract decides whether the name has a single binding.
# This rule does not infer values from calls to new.

require_relative "../../contract"
require_relative "../constants/constants"
require "readers/schema"
require_relative "../../../../lib/sigfactory"

module Contracts
  class DataMembers < Contract
    about "A method in a Data.define block reads the members of the new class."
    after "through_collections"
    observed_by "data_members_conformance"
    assumes "Ruby's Data and its define method are unchanged and no code reopens the new class"

    # The signature below is only for a method with no arguments.
    # A reader that the block redefines need not read a member at all.
    def self.shape(call)
      return unless call.is_a?(Prism::CallNode) && call.name == :define && !call.safe_navigation?
      return unless %w[Data ::Data].include?(call.receiver&.slice)
      block = call.block
      return unless block.is_a?(Prism::BlockNode) && !block.parameters && block.body.is_a?(Prism::StatementsNode)
      line = Sigfactory::Implements.do_line(block) or return
      args = call.arguments&.arguments
      return unless args && args.all?(Prism::SymbolNode)
      members = args.map(&:unescaped)
      defs = block.body.body
      return unless defs.all? { _1.is_a?(Prism::DefNode) && !_1.receiver && !_1.parameters }
      names = members + defs.map { _1.name.to_s }
      return unless names.uniq == names && names.all? { _1.match?(/\A[a-z][a-z0-9_]*\z/) }
      return if names.intersect?(%w[initialize method_missing respond_to_missing inherited method_added])

      [line, names, members]
    end

    # Data itself cannot be built. Its subclasses take the fields in
    # order or by name. Methods in the block add no constructor arguments.
    def self.constructors(members)
      positional = members.map { "untyped" }
      keywords = members.map { "#{_1}: untyped" }
      [positional, keywords].uniq.map { "(#{_1.join(', ')}) -> instance" }
    end

    def self.write(page)
      constants = page.wrote("constants") or return
      candidates = constants.fetch(:rows).select { _1[:reason] == "unsupported initializer" && _1[:initializer] == :call_node }
      return if candidates.empty?
      # A lexical Data can hide the built-in class. The constant audit
      # counts writes but class and module headers also bind a name.
      return unless candidates.any? { page.files.fetch(_1[:path]).include?("Data") }
      writes, unknown = Constants.changes(page.files)
      return if unknown || writes[:Data].positive?
      headers = page.files.values.flat_map do |text|
        names = []
        Prism.parse(text).value.breadth_first_search do |node|
          if node.is_a?(Prism::ClassNode) || node.is_a?(Prism::ModuleNode)
            names << node.constant_path.name
          end
          false
        end
        names
      end
      return if headers.include?(:Data)
      groups = Schema.model_nodes(page.files, true)
      rows = []
      candidates.each do |row|
        next if headers.include?(row[:name])
        owner = row.fetch(:owner)
        next unless groups[owner].one?
        path, node = groups[owner].first
        next unless node.body.is_a?(Prism::StatementsNode)
        stmt = node.body.body.grep(Prism::ConstantWriteNode).find { _1.name == row[:name] }
        next unless stmt && stmt.location.start_line == row[:line] && path == row[:path]
        line, names, members = shape(stmt.value)
        next unless names && page.takes_note?(path, line, after: stmt.value.block.opening_loc.end_column)

        name = "#{owner}::#{stmt.name}"
        old = "::#{name}: untyped\n"
        next unless page.text.lines.include?(old)
        page.rewrite { _1.sub(old, "") }
        forms = constructors(members).join("\n    | ")
        build = %w[new []].map { "  def self.#{_1}: #{forms}\n" }.join
        page.add("class ::#{name} < ::Data\n" + build + names.map { "  def #{_1}: () -> untyped\n" }.join + "end\n")
        page.annotate(path, line, "# @implements ::#{name}")
        rows << { name:, names:, members:, path:, line: }
      end
      page.note(rows:)
    end

    def self.examples(probe, report)
      report.fetch("rows").each do |row|
        owner = row.fetch("name")
        probe.accepts "item.#{row.fetch('names').first}", as: "untyped", item: "::#{owner}"
        probe.refuses "item.#{row.fetch('names').first}(nil)", as: "untyped", item: "::#{owner}", because: "Ruby::UnexpectedPositionalArgument"
      end
    end

    def self.certify(lean, report, signatures)
      notes = report.fetch("annotations", []).map { _1.values_at("path", "line", "note") }
      expected = report.fetch("rows").map do |row|
        name = row.fetch("name")
        readers = row.fetch("names").all? { signatures.overloads(name, _1.to_sym, kind: :instance) == ["() -> untyped"] }
        forms = constructors(row.fetch("members"))
        builds = %i[new []].all? { signatures.overloads(name, _1, kind: :singleton) == forms }
        lean.decide "dataClass", builds, readers, about: "#{name} constructors"
        lean.decide "dataClass", signatures.superclass(name) == "Data", readers, about: name
        [row.fetch("path"), row.fetch("line"), "# @implements ::#{name}"]
      end
      lean.decide "dataClass", notes == expected, notes.size == expected.size, about: "block owners"
    end
  end
end
