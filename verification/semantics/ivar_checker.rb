# frozen_string_literal: true

# Core Ruby instance-variable type checker matching verification/lean/CoreRuby.lean.
#
# Responsibility: given translated Core Ruby programs, decide whether each
# instance variable @x can be typed as the union of its write RHS types across
# the entire program (matching Program.writesTo in CoreRuby.lean) or must be
# left untyped due to havoc or unknown RHS types.
#
# Boundary: does not invoke Steep; literal types are inferred directly and
# non-literal RHS expressions are treated as unknown unless an external
# type oracle (representing Steep's hypothesis Γ) is supplied.

require_relative "translator"

module Sigfactory
  module Semantics
    IvarResult = Data.define(:klass, :name, :types, :havocs) do
      def untyped?
        types.nil?
      end
    end

    class IvarChecker
      def initialize(expr_oracle: nil)
        @expr_oracle = expr_oracle
      end

      # Check a single Ruby source string and return a Hash of
      # [klass, ivar_name] => IvarResult.
      def check_source(source)
        program = Translator.new.translate(source)
        check_program(program)
      end

      def check_program(program)
        # Program-wide writes, aligned with Program.writesTo in CoreRuby.lean:
        # writes in subclasses, modules, refine blocks, or top-level all count.
        all_writes = Hash.new { |h, k| h[k] = [] }
        program.classes.each do |klass|
          klass.methods.each { |m| collect_writes(m.body, all_writes) }
          klass.body_exprs.each { |e| collect_writes(e, all_writes) }
        end
        program.top_level.each { |e| collect_writes(e, all_writes) }

        results = {}
        program.classes.each do |klass|
          own_names = Hash.new { |h, k| h[k] = [] }
          klass.methods.each { |m| collect_writes(m.body, own_names) }
          klass.body_exprs.each { |e| collect_writes(e, own_names) }

          own_names.each_key do |ivar_name|
            rhss = all_writes[ivar_name]
            if !program.havocs.empty?
              results[[klass.name, ivar_name]] = IvarResult.new(
                klass: klass.name,
                name: ivar_name,
                types: nil,
                havocs: program.havocs
              )
            else
              tys = rhss.map { |rhs| infer_expr_ty(rhs) }
              if tys.any?(&:nil?)
                results[[klass.name, ivar_name]] = IvarResult.new(
                  klass: klass.name,
                  name: ivar_name,
                  types: nil,
                  havocs: []
                )
              else
                results[[klass.name, ivar_name]] = IvarResult.new(
                  klass: klass.name,
                  name: ivar_name,
                  types: tys.uniq.sort_by(&:to_s),
                  havocs: []
                )
              end
            end
          end
        end
        results
      end

      private

      def collect_writes(expr, out)
        case expr
        when IvarWrite
          out[expr.name] << expr.rhs
          collect_writes(expr.rhs, out)
        when Seq
          expr.exprs.each { |e| collect_writes(e, out) }
        when Branch
          collect_writes(expr.cond, out)
          collect_writes(expr.then_branch, out)
          collect_writes(expr.else_branch, out)
        when Loop
          collect_writes(expr.cond, out)
          collect_writes(expr.body, out)
        when Call
          collect_writes(expr.recv, out) if expr.recv
          expr.args.each { |a| collect_writes(a, out) }
          collect_writes(expr.blk, out) if expr.blk
        end
      end

      def infer_expr_ty(expr)
        return @expr_oracle.call(expr) if @expr_oracle

        case expr
        when Lit
          expr.ty == :unknown ? nil : expr.ty
        when Seq
          expr.exprs.empty? ? :nil : infer_expr_ty(expr.exprs.last)
        else
          nil
        end
      end
    end
  end
end
