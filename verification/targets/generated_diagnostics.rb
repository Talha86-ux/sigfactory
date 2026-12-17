# frozen_string_literal: true

# Compare check lines after adding an inferred signature. Only the file
# written by write_own can move a method without changing its source.
require "rbs"

module OwnResults
  module GeneratedDiagnostics
    FILE = "sig/own_results/results.rbs"

    module_function

    def same?(app, before, trial, after)
      left = counts(app, before)
      left && left == counts(trial, after)
    rescue RBS::ParsingError, Errno::ENOENT
      false
    end

    # Keep repeated errors. A missing or ambiguous declaration cannot
    # explain a change of line number.
    def counts(root, rows)
      methods = nil
      rows.map do |row|
        next row unless row["path"] == FILE

        methods ||= positions(File.join(root, FILE))
        location = methods[row["line"]] or return false
        row.merge("line" => location)
      end.tally
    end

    def positions(path)
      text = File.read(path)
      lines = text.lines
      owners = RBS::Parser.parse_signature(text).last
      names = owners.filter_map { _1.name.to_s if _1.respond_to?(:name) }.tally
      positions = {}
      owners.each do |owner|
        next unless owner.is_a?(RBS::AST::Declarations::Class) || owner.is_a?(RBS::AST::Declarations::Module)
        next unless names[owner.name.to_s] == 1

        methods = owner.members.grep(RBS::AST::Members::MethodDefinition)
        methods.group_by { [_1.kind, _1.name] }.each do |key, entries|
          next unless entries.one?

          span = entries.first.location
          signature = lines[(span.start_line - 1)...span.end_line].join
          (span.start_line..span.end_line).each do |line|
            positions[line] = [owner.class.name, owner.name.to_s, key, signature, line - span.start_line]
          end
        end
      end
      positions
    end
  end
end
