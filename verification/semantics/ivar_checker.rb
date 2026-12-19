# frozen_string_literal: true

# Core Ruby instance-variable type checker matching verification/lean/CoreRuby.lean
# and verification/lean/CoreRubyPrecision.lean.
#
# Responsibility: given translated Core Ruby programs, decide whether each
# instance variable @x can be typed as the union of its reachable write RHS
# types (using receiver reachability from lib/sigfactory/receivers.rb) or must
# be left untyped due to havoc, unresolved class aliases, or unknown RHS types.
#
# Boundary: does not invoke Steep; literal types are inferred directly and
# non-literal RHS expressions are treated as unknown unless an external
# type oracle (representing Steep's hypothesis Γ) is supplied.

require_relative "translator"
require_relative "../../lib/sigfactory/receivers"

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

      def check_source(source)
        program = Translator.new.translate(source)
        check_program(program)
      end

      def check_program(program)
        defined_names = (program.classes.map(&:name) + program.modules.map(&:name)).to_set

        # Lemma 4: a constant alias (Box = Crate) is only sound when its target
        # resolves to a known class/module; otherwise treat as havoc.
        extra_havocs = []
        alias_map = Hash.new { |h, k| h[k] = [] }
        program.const_aliases.each do |ca|
          if defined_names.include?(ca.target)
            alias_map[ca.name] << ca.target
            alias_map[ca.target] << ca.name
          else
            extra_havocs << Havoc.new(reason: "unresolved_const_alias:#{ca.name}=#{ca.target}", node_class: "Prism::ConstantWriteNode", line: 0)
          end
        end

        all_havocs = program.havocs + extra_havocs

        # Build receiver hierarchy (Lemma 1 & Lemma 2).
        parents = {}
        program.classes.each do |cls|
          sup = cls.superclass
          parents[cls.name] = (sup.nil? || sup == "Object" || sup == "BasicObject") ? nil : sup
        end
        modules = program.modules.map(&:name).to_set
        mixins = Hash.new { |h, k| h[k] = [] }
        program.mixins.each do |m|
          next if m.kind == :extend # extend adds singleton methods, not instance methods

          mixins[m.host] << m.target
        end
        hierarchy = Sigfactory::Receivers.hierarchy(
          parents: parents,
          modules: modules,
          mixins: mixins,
          closed: parents.keys.to_set,
          open: Set.new
        )

        # Collect instance-method writes per owner (class or module).
        # Singleton methods (def self.x) write on the class object, not instances (Lemma 3).
        writes_by_owner = Hash.new { |h, k| h[k] = Hash.new { |h2, k2| h2[k2] = [] } }
        program.classes.each do |cls|
          cls.methods.each { |m| collect_writes(m.body, writes_by_owner[cls.name]) }
          cls.body_exprs.each { |e| collect_writes(e, writes_by_owner[cls.name]) }
        end
        program.modules.each do |mod|
          mod.methods.each { |m| collect_writes(m.body, writes_by_owner[mod.name]) }
          mod.body_exprs.each { |e| collect_writes(e, writes_by_owner[mod.name]) }
        end

        top_writes = Hash.new { |h, k| h[k] = [] }
        program.top_level.each { |e| collect_writes(e, top_writes) }

        results = {}
        program.classes.each do |cls|
          own_names = writes_by_owner[cls.name].keys
          own_names.each do |ivar_name|
            if !all_havocs.empty?
              results[[cls.name, ivar_name]] = IvarResult.new(
                klass: cls.name,
                name: ivar_name,
                types: nil,
                havocs: all_havocs
              )
              next
            end

            rhss = []
            # Collect writes from every owner that can reach cls.name (Lemma 1).
            writes_by_owner.each do |writer, ivar_map|
              next unless ivar_map.key?(ivar_name)

              if reaches?(hierarchy, alias_map, cls.name, writer)
                rhss.concat(ivar_map[ivar_name])
              end
            end
            rhss.concat(top_writes[ivar_name])

            tys = rhss.map { |rhs| infer_expr_ty(rhs) }
            if tys.any?(&:nil?)
              results[[cls.name, ivar_name]] = IvarResult.new(
                klass: cls.name,
                name: ivar_name,
                types: nil,
                havocs: []
              )
            else
              results[[cls.name, ivar_name]] = IvarResult.new(
                klass: cls.name,
                name: ivar_name,
                types: tys.uniq.sort_by(&:to_s),
                havocs: []
              )
            end
          end
        end
        results
      end

      private

      # Whether writes in `writer` can execute on an instance of `reader`
      # under the closed-program hierarchy + resolved constant aliases.
      def reaches?(hierarchy, alias_map, reader, writer)
        return true if writer == reader
        return true if alias_map[reader].include?(writer)

        if hierarchy.modules.include?(writer)
          # Unused modules (no hosts in the program) cannot reach `reader`.
          hosts = hierarchy.hosts.fetch(writer, [])
          return false if hosts.empty?

          return hosts.any? { |h| reaches?(hierarchy, alias_map, reader, h) }
        end

        Sigfactory::Receivers.shared?(hierarchy, reader, writer)
      end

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
