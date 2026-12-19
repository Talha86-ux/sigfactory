# frozen_string_literal: true

# Total translator from Prism AST nodes to the Core Ruby representation
# modeled in verification/lean/CoreRuby.lean.
#
# Responsibility: map every Prism::Node subclass either to a Core Ruby term
# or conservatively to Havoc, and report all unhandled node classes and all
# havoc sites encountered during translation.
#
# Boundary: does not run Steep, does not load or execute target Ruby code,
# and does not modify lib/.

require "prism"
require "set"

module Sigfactory
  module Semantics
    Lit = Data.define(:ty)
    IvarRead = Data.define(:name)
    IvarWrite = Data.define(:name, :rhs)
    Seq = Data.define(:exprs)
    Branch = Data.define(:cond, :then_branch, :else_branch)
    Loop = Data.define(:cond, :body)
    Call = Data.define(:recv, :name, :args, :blk)
    Havoc = Data.define(:reason, :node_class, :line)
    MethodDef = Data.define(:name, :body)
    ClassDef = Data.define(:name, :superclass, :methods, :body_exprs)
    Program = Data.define(:classes, :top_level, :havocs)

    class Translator
      # Dynamic and metaprogramming method names that can mutate instance
      # variables, method tables, constants, or object layout without a
      # static Prism::InstanceVariableWriteNode.
      DYNAMIC_CALLS = %i[
        send __send__ public_send
        instance_variable_set remove_instance_variable
        eval instance_eval instance_exec class_eval class_exec module_eval module_exec
        define_method define_singleton_method alias_method undef_method remove_method
        include extend prepend refine using import_methods
        const_set remove_const
        attr attr_writer attr_accessor
        method public_method instance_method public_instance_method singleton_method
        to_proc bind bind_call binding
        allocate singleton_class
        class_variable_set
        load require_relative
      ].to_set.freeze

      # Prism::Node subclasses explicitly handled by translate_node.
      # Any Prism::Node subclass not listed here is mapped to Havoc.
      HANDLED_NODES = [
        Prism::ProgramNode,
        Prism::StatementsNode,
        Prism::ClassNode,
        Prism::ModuleNode,
        Prism::DefNode,
        Prism::BlockNode,
        Prism::BlockParametersNode,
        Prism::ParametersNode,
        Prism::RequiredParameterNode,
        Prism::OptionalParameterNode,
        Prism::RestParameterNode,
        Prism::RequiredKeywordParameterNode,
        Prism::OptionalKeywordParameterNode,
        Prism::KeywordRestParameterNode,
        Prism::BlockParameterNode,
        Prism::ArgumentsNode,
        Prism::KeywordHashNode,
        Prism::AssocNode,
        Prism::InstanceVariableReadNode,
        Prism::InstanceVariableWriteNode,
        Prism::InstanceVariableOrWriteNode,
        Prism::InstanceVariableAndWriteNode,
        Prism::InstanceVariableOperatorWriteNode,
        Prism::LocalVariableReadNode,
        Prism::LocalVariableWriteNode,
        Prism::LocalVariableOrWriteNode,
        Prism::LocalVariableAndWriteNode,
        Prism::LocalVariableOperatorWriteNode,
        Prism::ConstantReadNode,
        Prism::ConstantPathNode,
        Prism::SelfNode,
        Prism::IntegerNode,
        Prism::FloatNode,
        Prism::StringNode,
        Prism::InterpolatedStringNode,
        Prism::EmbeddedStatementsNode,
        Prism::SymbolNode,
        Prism::TrueNode,
        Prism::FalseNode,
        Prism::NilNode,
        Prism::ArrayNode,
        Prism::HashNode,
        Prism::RangeNode,
        Prism::RegularExpressionNode,
        Prism::IfNode,
        Prism::UnlessNode,
        Prism::ElseNode,
        Prism::CaseNode,
        Prism::WhenNode,
        Prism::WhileNode,
        Prism::UntilNode,
        Prism::AndNode,
        Prism::OrNode,
        Prism::ParenthesesNode,
        Prism::BeginNode,
        Prism::RescueNode,
        Prism::EnsureNode,
        Prism::RescueModifierNode,
        Prism::ReturnNode,
        Prism::BreakNode,
        Prism::NextNode,
        Prism::CallNode,
        Prism::SuperNode,
        Prism::ForwardingSuperNode,
        Prism::YieldNode
      ].to_set.freeze

      def self.all_prism_node_classes
        Prism.constants
             .map { |c| Prism.const_get(c) }
             .select { |v| v.is_a?(Class) && v < Prism::Node }
             .sort_by(&:name)
      end

      def self.unhandled_node_classes
        all_prism_node_classes.reject { |klass| HANDLED_NODES.include?(klass) }
      end

      def translate(source)
        result = Prism.parse(source)
        @havocs = []
        @classes = []
        unless result.success?
          h = Havoc.new(reason: "parse_error", node_class: "Prism::ParseResult", line: 1)
          @havocs << h
          return Program.new(classes: [], top_level: [h], havocs: @havocs)
        end

        top = translate_node(result.value, [])
        Program.new(classes: @classes, top_level: [top], havocs: @havocs)
      end

      private

      def record_havoc(reason, node)
        h = Havoc.new(reason: reason, node_class: node.class.name, line: node.location.start_line)
        @havocs << h
        h
      end

      def translate_node(node, nesting)
        return Lit.new(ty: :nil) if node.nil?

        case node
        when Prism::ProgramNode
          translate_node(node.statements, nesting)
        when Prism::StatementsNode
          Seq.new(exprs: node.body.map { |child| translate_node(child, nesting) })
        when Prism::ClassNode
          translate_class(node, nesting)
        when Prism::ModuleNode
          inner = nesting + [node.constant_path.slice]
          translate_node(node.body, inner)
        when Prism::DefNode
          if node.receiver
            # Singleton method definition can alter class-level behavior.
            record_havoc("singleton_def:#{node.name}", node)
          else
            translate_node(node.body, nesting)
          end
        when Prism::InstanceVariableReadNode
          IvarRead.new(name: node.name.to_s)
        when Prism::InstanceVariableWriteNode
          IvarWrite.new(name: node.name.to_s, rhs: translate_node(node.value, nesting))
        when Prism::InstanceVariableOrWriteNode, Prism::InstanceVariableAndWriteNode, Prism::InstanceVariableOperatorWriteNode
          IvarWrite.new(name: node.name.to_s, rhs: translate_node(node.value, nesting))
        when Prism::IntegerNode
          Lit.new(ty: :int)
        when Prism::FloatNode
          Lit.new(ty: :float)
        when Prism::StringNode, Prism::InterpolatedStringNode
          Lit.new(ty: :str)
        when Prism::SymbolNode
          Lit.new(ty: :sym)
        when Prism::TrueNode, Prism::FalseNode
          Lit.new(ty: :bool)
        when Prism::NilNode
          Lit.new(ty: :nil)
        when Prism::ArrayNode
          Seq.new(exprs: node.elements.map { |e| translate_node(e, nesting) } + [Lit.new(ty: :array)])
        when Prism::HashNode, Prism::KeywordHashNode
          Seq.new(exprs: node.elements.map { |e| translate_node(e, nesting) } + [Lit.new(ty: :hash)])
        when Prism::AssocNode
          Seq.new(exprs: [translate_node(node.key, nesting), translate_node(node.value, nesting)])
        when Prism::RangeNode
          Seq.new(exprs: [translate_node(node.left, nesting), translate_node(node.right, nesting), Lit.new(ty: :range)])
        when Prism::RegularExpressionNode
          Lit.new(ty: :regexp)
        when Prism::LocalVariableReadNode, Prism::ConstantReadNode, Prism::ConstantPathNode, Prism::SelfNode
          Lit.new(ty: :unknown)
        when Prism::LocalVariableWriteNode, Prism::LocalVariableOrWriteNode,
             Prism::LocalVariableAndWriteNode, Prism::LocalVariableOperatorWriteNode
          translate_node(node.value, nesting)
        when Prism::EmbeddedStatementsNode
          translate_node(node.statements, nesting)
        when Prism::ParenthesesNode
          translate_node(node.body, nesting)
        when Prism::IfNode, Prism::UnlessNode
          Branch.new(
            cond: translate_node(node.predicate, nesting),
            then_branch: translate_node(node.statements, nesting),
            else_branch: translate_node(node.respond_to?(:subsequent) ? node.subsequent : node.else_clause, nesting)
          )
        when Prism::ElseNode
          translate_node(node.statements, nesting)
        when Prism::CaseNode
          exprs = [translate_node(node.predicate, nesting)]
          node.conditions.each { |c| exprs << translate_node(c, nesting) }
          exprs << translate_node(node.else_clause, nesting) if node.else_clause
          Seq.new(exprs: exprs)
        when Prism::WhenNode
          exprs = node.conditions.map { |c| translate_node(c, nesting) }
          exprs << translate_node(node.statements, nesting)
          Seq.new(exprs: exprs)
        when Prism::WhileNode, Prism::UntilNode
          Loop.new(
            cond: translate_node(node.predicate, nesting),
            body: translate_node(node.statements, nesting)
          )
        when Prism::AndNode, Prism::OrNode
          Seq.new(exprs: [translate_node(node.left, nesting), translate_node(node.right, nesting)])
        when Prism::BeginNode
          exprs = [translate_node(node.statements, nesting)]
          exprs << translate_node(node.rescue_clause, nesting) if node.rescue_clause
          exprs << translate_node(node.else_clause, nesting) if node.else_clause
          exprs << translate_node(node.ensure_clause, nesting) if node.ensure_clause
          Seq.new(exprs: exprs)
        when Prism::RescueNode
          exprs = [translate_node(node.statements, nesting)]
          exprs << translate_node(node.subsequent, nesting) if node.subsequent
          Seq.new(exprs: exprs)
        when Prism::EnsureNode
          translate_node(node.statements, nesting)
        when Prism::RescueModifierNode
          Branch.new(
            cond: Lit.new(ty: :bool),
            then_branch: translate_node(node.expression, nesting),
            else_branch: translate_node(node.rescue_expression, nesting)
          )
        when Prism::ReturnNode, Prism::BreakNode, Prism::NextNode
          translate_node(node.arguments, nesting)
        when Prism::ArgumentsNode
          Seq.new(exprs: node.arguments.map { |a| translate_node(a, nesting) })
        when Prism::BlockNode
          translate_node(node.body, nesting)
        when Prism::CallNode
          translate_call(node, nesting)
        when Prism::SuperNode, Prism::ForwardingSuperNode, Prism::YieldNode
          args = node.respond_to?(:arguments) && node.arguments ? node.arguments.arguments.map { |a| translate_node(a, nesting) } : []
          blk = node.respond_to?(:block) && node.block ? translate_node(node.block, nesting) : nil
          Call.new(recv: nil, name: node.class.name.split("::").last, args: args, blk: blk)
        when Prism::ParametersNode, Prism::BlockParametersNode,
             Prism::RequiredParameterNode, Prism::OptionalParameterNode,
             Prism::RequiredKeywordParameterNode, Prism::OptionalKeywordParameterNode,
             Prism::OptionalKeywordParameterNode, Prism::KeywordRestParameterNode,
             Prism::BlockParameterNode
          Lit.new(ty: :nil)
        else
          # Conservative fallback for any Prism::Node not in HANDLED_NODES.
          record_havoc("unhandled_node:#{node.class.name}", node)
        end
      end

      def translate_class(node, nesting)
        name = (nesting + [node.constant_path.slice]).join("::")
        superclass = node.superclass&.slice
        methods = []
        body_exprs = []

        stmts = node.body.is_a?(Prism::StatementsNode) ? node.body.body : [node.body].compact
        stmts.each do |child|
          if child.is_a?(Prism::DefNode) && child.receiver.nil?
            methods << MethodDef.new(name: child.name.to_s, body: translate_node(child.body, nesting + [node.constant_path.slice]))
          else
            body_exprs << translate_node(child, nesting + [node.constant_path.slice])
          end
        end

        @classes << ClassDef.new(name: name, superclass: superclass, methods: methods, body_exprs: body_exprs)
        Seq.new(exprs: body_exprs)
      end

      def translate_call(node, nesting)
        if DYNAMIC_CALLS.include?(node.name)
          return record_havoc("dynamic_call:#{node.name}", node)
        end

        recv = node.receiver ? translate_node(node.receiver, nesting) : nil
        args = node.arguments ? node.arguments.arguments.map { |a| translate_node(a, nesting) } : []
        blk = node.block ? translate_node(node.block, nesting) : nil
        Call.new(recv: recv, name: node.name.to_s, args: args, blk: blk)
      end
    end
  end
end
