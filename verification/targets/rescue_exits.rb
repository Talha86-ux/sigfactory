# frozen_string_literal: true

# Recover direct calls at the exits of a rescued method in the ordinary
# check. The marker pass can break overload selection inside an argument.
# No answer from that pass is used here.
require "prism"
require "rbs"
require_relative "diagnostic_counts"

module OwnResults
  class RescueExits
    def initialize(app, document)
      @app = app
      @document = document
      @files = document.fetch("files").to_h { [_1.fetch("path"), _1] }
      @members = {}
    end

    # Keep the same exits for the check with the proposed signatures.
    def proof(path, body)
      file = @files[path]
      return unless file && file["status"] == "typed" && body.rescue_clause
      return if escapes?(body)
      return if body.ensure_clause

      # With else, the protected expression never supplies the result.
      arms = [body.else_clause || body]
      clause = body.rescue_clause
      while clause
        arms << clause
        clause = clause.subsequent
      end
      exits = arms.map { send_at(file, _1.statements&.body&.last) }
      return if exits.include?(nil)

      types = exits.map(&:last) - ["bot"]
      return if types.empty?

      [exits, OwnResults.union(types)]
    end

    def diagnostics
      DiagnosticCounts.of(@document)
    end

    private

    # An explicit return (including one in ensure) can replace the value
    # of a branch. The last expression of such a branch is not enough.
    def escapes?(node)
      case node
      when Prism::ReturnNode, Prism::RetryNode, Prism::RedoNode, Prism::BreakNode, Prism::NextNode
        true
      else
        node.compact_child_nodes.any? { escapes?(_1) }
      end
    end

    def send_at(file, node)
      return unless node.is_a?(Prism::CallNode) && !node.block && !node.safe_navigation? && !node.attribute_write?

      at = node.location
      calls = file.fetch("calls", []).select do |call|
        !call["built"] && call["method_name"] == node.name.to_s &&
          call.fetch("start").values_at("line", "column") == [at.start_line, at.start_character_column] &&
          call.fetch("end").values_at("line", "column") == [at.end_line, at.end_character_column]
      end
      return unless calls.one?

      call = calls.first
      return unless call["kind"] == "typed" && call["method_decls"]&.one?

      key = call["method_decls"].first
      result = call["return_type"]
      return [key, result] if key == "::Kernel#raise" && result == "bot"
      return unless OwnResults.writable?(result) && result.match?(/\A(?:true|false|nil|(?:::[A-Z]\w*)+)\z/)
      return unless fixed_result?(key, result)

      [key, result]
    end

    # A typed call can still have untyped arguments. Check every overload
    # of the generated declaration, including ones the checker passed over.
    def fixed_result?(key, result)
      line = (@methods ||= OwnResults.skeleton(@app).first)[key] or return false
      members = @members[line.file] ||= RBS::Parser.parse_signature(File.read(File.join(@app, line.file))).last
        .flat_map { _1.respond_to?(:members) ? _1.members : [] }.grep(RBS::AST::Members::MethodDefinition)
      member = members.find { _1.location.start_line == line.index + 1 }
      return false unless member && !member.overloading? && !member.overloads.empty?

      member.overloads.all? { _1.method_type.type.return_type.to_s == result }
    end
  end
end
