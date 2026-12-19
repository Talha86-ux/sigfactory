# frozen_string_literal: true

# Total translator from Prism AST nodes to the Core Ruby representation
# modeled in verification/lean/CoreRuby.lean and CoreRubyPrecision.lean.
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
    Mixin = Data.define(:host, :kind, :target)
    ConstAlias = Data.define(:name, :target)
    AliasDef = Data.define(:owner, :new_name, :old_name)
    ClassDef = Data.define(:name, :superclass, :methods, :singleton_methods, :body_exprs)
    ModuleDef = Data.define(:name, :methods, :singleton_methods, :body_exprs)
    Program = Data.define(:classes, :modules, :mixins, :const_aliases, :aliases, :top_level, :havocs)

    class Translator
      # Short allowlist of Ruby core methods that are non-havoc under the stated
      # premise: no object allocation that skips `initialize`, no reflection or
      # metaprogramming on receiver/arguments, and no arbitrary code execution.
      # Any call whose name is neither defined in the program nor in this list
      # is mapped conservatively to Havoc.
      SAFE_CORE_METHODS = %i[
        new
        + - * / % ** +@ -@ == != === <=> < <= > >= & | ^ ~ << >> ! [] []=
        nil? empty? zero? positive? negative? is_a? kind_of? instance_of?
        respond_to? equal? eql? hash class frozen? freeze
        to_s to_str to_i to_int to_f to_r to_c to_sym to_a to_ary to_h to_hash inspect
        Integer Float String Array Hash
        length size count bytesize chars bytes
        abs round floor ceil clamp succ next pred even? odd? between?
        min max minmax sum first last fetch dig key? has_key? include? member?
        keys values merge compact flatten uniq reverse sort join split
        strip lstrip rstrip chomp chop downcase upcase capitalize
        start_with? end_with? match? sub gsub tr delete slice index rindex
        push pop shift unshift append concat clear replace dup clone
        each each_with_index each_with_object map collect select filter reject
        find detect any? all? none? one? reduce inject flat_map zip take drop
        group_by sort_by min_by max_by times upto downto step
        puts print p warn raise fail
        private protected public module_function attr_reader
      ].to_set.freeze

      MIXIN_CALLS = %i[include prepend extend].to_set.freeze

      # Prism::Node subclasses explicitly handled by translate_node.
      # Any Prism::Node subclass not listed here is mapped to Havoc.
      HANDLED_NODES = [
        Prism::ProgramNode,
        Prism::StatementsNode,
        Prism::ClassNode,
        Prism::ModuleNode,
        Prism::DefNode,
        Prism::AliasMethodNode,
        Prism::ConstantWriteNode,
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
        @modules = []
        @mixins = []
        @const_aliases = []
        @aliases = []
        @defined_methods = Set.new
        unless result.success?
          h = Havoc.new(reason: "parse_error", node_class: "Prism::ParseResult", line: 1)
          @havocs << h
          return Program.new(classes: [], modules: [], mixins: [], const_aliases: [], aliases: [], top_level: [h], havocs: @havocs)
        end

        collect_defined_methods(result.value)
        top = translate_node(result.value, [])
        Program.new(
          classes: @classes,
          modules: @modules,
          mixins: @mixins,
          const_aliases: @const_aliases,
          aliases: @aliases,
          top_level: [top],
          havocs: @havocs
        )
      end

      private

      def collect_defined_methods(node)
        return if node.nil?

        case node
        when Prism::DefNode
          @defined_methods << node.name
        when Prism::AliasMethodNode
          if (n = literal_sym_or_str(node.new_name))
            @defined_methods << n.to_sym
          end
        when Prism::CallNode
          if node.name == :alias_method && node.arguments && node.arguments.arguments.size == 2
            if (n = literal_sym_or_str(node.arguments.arguments[0]))
              @defined_methods << n.to_sym
            end
          elsif node.name == :attr_reader && node.arguments
            node.arguments.arguments.each do |arg|
              if (n = literal_sym_or_str(arg))
                @defined_methods << n.to_sym
              end
            end
          end
        end

        node.compact_child_nodes.each { |child| collect_defined_methods(child) }
      end

      def record_havoc(reason, node)
        h = Havoc.new(reason: reason, node_class: node.class.name, line: node.location.start_line)
        @havocs << h
        h
      end

      def constant_name(node)
        return node.slice.delete_prefix("::") if node.is_a?(Prism::ConstantReadNode) || node.is_a?(Prism::ConstantPathNode)

        nil
      end

      def literal_sym_or_str(node)
        return node.unescaped if node.is_a?(Prism::SymbolNode) || node.is_a?(Prism::StringNode)

        nil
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
          translate_module(node, nesting)
        when Prism::DefNode
          if node.receiver
            if node.receiver.is_a?(Prism::SelfNode) && !nesting.empty?
              # Singleton method on self inside a class/module body (Lemma 3).
              translate_node(node.body, nesting)
            else
              record_havoc("singleton_def:#{node.name}", node)
            end
          else
            translate_node(node.body, nesting)
          end
        when Prism::AliasMethodNode
          new_n = literal_sym_or_str(node.new_name)
          old_n = literal_sym_or_str(node.old_name)
          if new_n && old_n && !nesting.empty?
            @aliases << AliasDef.new(owner: nesting.join("::"), new_name: new_n, old_name: old_n)
            Lit.new(ty: :nil)
          else
            record_havoc("dynamic_alias", node)
          end
        when Prism::ConstantWriteNode
          rhs = translate_node(node.value, nesting)
          target = constant_name(node.value)
          if target
            full_name = (nesting + [node.name.to_s]).join("::")
            @const_aliases << ConstAlias.new(name: full_name, target: target)
          end
          rhs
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
             Prism::RestParameterNode, Prism::RequiredKeywordParameterNode,
             Prism::OptionalKeywordParameterNode, Prism::KeywordRestParameterNode,
             Prism::BlockParameterNode
          Lit.new(ty: :nil)
        else
          record_havoc("unhandled_node:#{node.class.name}", node)
        end
      end

      def translate_class(node, nesting)
        raw_path = node.constant_path.slice
        inner = raw_path.start_with?("::") ? [raw_path.delete_prefix("::")] : nesting + [raw_path]
        name = inner.join("::")
        superclass = node.superclass&.slice&.delete_prefix("::")
        methods = []
        singleton_methods = []
        body_exprs = []

        stmts = node.body.is_a?(Prism::StatementsNode) ? node.body.body : [node.body].compact
        stmts.each do |child|
          if child.is_a?(Prism::DefNode) && child.receiver.nil?
            methods << MethodDef.new(name: child.name.to_s, body: translate_node(child.body, inner))
          elsif child.is_a?(Prism::DefNode) && child.receiver.is_a?(Prism::SelfNode)
            singleton_methods << MethodDef.new(name: child.name.to_s, body: translate_node(child.body, inner))
          else
            body_exprs << translate_node(child, inner)
          end
        end

        @classes << ClassDef.new(
          name: name,
          superclass: superclass,
          methods: methods,
          singleton_methods: singleton_methods,
          body_exprs: body_exprs
        )
        Lit.new(ty: :nil)
      end

      def translate_module(node, nesting)
        raw_path = node.constant_path.slice
        inner = raw_path.start_with?("::") ? [raw_path.delete_prefix("::")] : nesting + [raw_path]
        name = inner.join("::")
        methods = []
        singleton_methods = []
        body_exprs = []

        stmts = node.body.is_a?(Prism::StatementsNode) ? node.body.body : [node.body].compact
        stmts.each do |child|
          if child.is_a?(Prism::DefNode) && child.receiver.nil?
            methods << MethodDef.new(name: child.name.to_s, body: translate_node(child.body, inner))
          elsif child.is_a?(Prism::DefNode) && child.receiver.is_a?(Prism::SelfNode)
            singleton_methods << MethodDef.new(name: child.name.to_s, body: translate_node(child.body, inner))
          else
            body_exprs << translate_node(child, inner)
          end
        end

        @modules << ModuleDef.new(
          name: name,
          methods: methods,
          singleton_methods: singleton_methods,
          body_exprs: body_exprs
        )
        Lit.new(ty: :nil)
      end

      def translate_call(node, nesting)
        # Lemma 2: literal include/prepend/extend with constant argument(s).
        if MIXIN_CALLS.include?(node.name)
          args = node.arguments ? node.arguments.arguments : []
          targets = args.map { |a| constant_name(a) }
          host = if (node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode)) && !nesting.empty?
                   nesting.join("::")
                 elsif node.name != :extend
                   constant_name(node.receiver)
                 end
          if host && !targets.empty? && targets.all?
            targets.each { |t| @mixins << Mixin.new(host: host, kind: node.name, target: t) }
            return Lit.new(ty: :nil)
          end
          return record_havoc("dynamic_call:#{node.name}", node)
        end

        # Lemma 5: literal alias_method with symbol/string names.
        if node.name == :alias_method
          args = node.arguments ? node.arguments.arguments : []
          if (node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode)) && !nesting.empty? && args.size == 2
            new_n = literal_sym_or_str(args[0])
            old_n = literal_sym_or_str(args[1])
            if new_n && old_n
              @aliases << AliasDef.new(owner: nesting.join("::"), new_name: new_n, old_name: old_n)
              return Lit.new(ty: :nil)
            end
          end
          return record_havoc("dynamic_call:alias_method", node)
        end

        unless @defined_methods.include?(node.name) || SAFE_CORE_METHODS.include?(node.name)
          return record_havoc("unlisted_call:#{node.name}", node)
        end

        recv = node.receiver ? translate_node(node.receiver, nesting) : nil
        args = node.arguments ? node.arguments.arguments.map { |a| translate_node(a, nesting) } : []
        blk = node.block ? translate_node(node.block, nesting) : nil
        Call.new(recv: recv, name: node.name.to_s, args: args, blk: blk)
      end
    end
  end
end
