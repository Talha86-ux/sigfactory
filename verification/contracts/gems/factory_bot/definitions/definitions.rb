# frozen_string_literal: true

# The contract of FactoryBot's definition files. `FactoryBot.define` runs
# its block on a DSL object, `factory` and `trait` run theirs on a
# definition proxy, and the proxy answers every name it does not define in
# method_missing: with no argument or a nil one it declares an attribute,
# with a hash that names `factory:` an association, and with anything else
# it raises NoMethodError. An attribute's block runs later, on the
# evaluator of the factory being built, and a callback's block on a syntax
# runner. So the gem ships the self of each block in the type of the
# method that takes it, and declares on the proxy each name a definition
# file calls with no receiver. README.md beside this file says what it
# stands on.
#
# Boundary: this file reads what the conformance saw on the shop and the
# names the application's definition files call, as the gem reads them,
# and writes no signature of its own: the gem ships the types. It loads
# no gem; definitions_conformance.rb loads the shop's FactoryBot.

require_relative "../../../contract"

module Contracts
  class Definitions < Contract
    about "FactoryBot's definition files: the self of the blocks of define, factory, trait, transient, initialize_with, and the callbacks, " \
          "and each name the definition proxy answers in method_missing, which declares an attribute or an association and refuses any other argument."
    after "fixture_readers"

    stands_on "factory_bot",
      "lib/factory_bot/syntax/default.rb" => [
        "FactoryBot::Syntax::Default#define: DSL.run(block)",
        "FactoryBot::Syntax::Default::DSL.run: new.instance_eval(&block)",
        "FactoryBot::Syntax::Default::DSL#factory: proxy = FactoryBot::DefinitionProxy.new(factory.definition)",
        "FactoryBot::Syntax::Default::DSL#factory: proxy.instance_eval(&block) if block",
        "FactoryBot::Syntax::Default::DSL#factory: factory(child_name, child_options.merge(parent: parent_factory), &child_block)",
        "FactoryBot::Syntax::Default::DSL#trait: Internal.register_trait(Trait.new(name, &block))"
      ],
      "lib/factory_bot/trait.rb" => [
        "FactoryBot::Trait#initialize: proxy = FactoryBot::DefinitionProxy.new(@definition)",
        "FactoryBot::Trait#initialize: proxy.instance_eval(&@block)"
      ],
      "lib/factory_bot/definition_proxy.rb" => [
        "FactoryBot::DefinitionProxy#method_missing: __declare_attribute__(name, block)",
        "FactoryBot::DefinitionProxy#method_missing: association(name, association_options, &block)",
        "FactoryBot::DefinitionProxy#method_missing: raise NoMethodError.new(<<~MSG)",
        "FactoryBot::DefinitionProxy#__declare_attribute__: add_attribute(name, &block)",
        "FactoryBot::DefinitionProxy#__valid_association_options?: options.respond_to?(:has_key?) && options.has_key?(:factory)",
        "FactoryBot::DefinitionProxy#add_attribute: declaration = Declaration::Dynamic.new(name, @transient, block)",
        "FactoryBot::DefinitionProxy#association: raise AssociationDefinitionError.new(",
        "FactoryBot::DefinitionProxy#transient: proxy = DefinitionProxy.new(@definition, true)",
        "FactoryBot::DefinitionProxy#transient: proxy.instance_eval(&block)",
        "FactoryBot::DefinitionProxy#factory: child_factories << [name, options, block]",
        "FactoryBot::DefinitionProxy#trait: @definition.define_trait(Trait.new(name, uri_paths: @definition.uri_manager.to_a, &block))",
        "FactoryBot::DefinitionProxy#initialize_with: @definition.define_constructor(&block)"
      ],
      "lib/factory_bot/definition.rb" => [
        "FactoryBot::Definition#define_constructor: @constructor = block",
        "FactoryBot::Definition#before: callback(*names.map { |name| \"before_\#{name}\" }, &block)",
        "FactoryBot::Definition#after: callback(*names.map { |name| \"after_\#{name}\" }, &block)",
        "FactoryBot::Definition#callback: add_callback(Callback.new(name, block))"
      ],
      "lib/factory_bot/callback.rb" => [
        "FactoryBot::Callback#run: when 1, -1, -2 then syntax_runner.instance_exec(instance, &block)",
        "FactoryBot::Callback#run: when 2 then syntax_runner.instance_exec(instance, evaluator, &block)",
        "FactoryBot::Callback#run: else syntax_runner.instance_exec(&block)",
        "FactoryBot::Callback#syntax_runner: @syntax_runner ||= SyntaxRunner.new"
      ],
      "lib/factory_bot/attribute/dynamic.rb" => [
        "FactoryBot::Attribute::Dynamic#to_proc: when 1, -1, -2 then instance_exec(self, &block)",
        "FactoryBot::Attribute::Dynamic#to_proc: else instance_exec(&block)"
      ],
      "lib/factory_bot/evaluator.rb" => [
        "FactoryBot::Evaluator.define_attribute: @cached_attributes[name] = instance_exec(&block)"
      ],
      "lib/factory_bot/evaluator_class_definer.rb" => [
        "FactoryBot::EvaluatorClassDefiner#initialize: evaluator_class.define_attribute(attribute.name, &attribute.to_proc)",
        "FactoryBot::EvaluatorClassDefiner#evaluator_class: @evaluator_class ||= Class.new(@parent_class).tap do |klass|"
      ],
      "lib/factory_bot/attribute_assigner.rb" => [
        "FactoryBot::AttributeAssigner#build_class_instance: @build_class_instance ||= method_tracking_evaluator.instance_exec(&@instance_builder)",
        "FactoryBot::AttributeAssigner#method_tracking_evaluator: @method_tracking_evaluator ||= Decorator::AttributeHash.new("
      ]
    # The method a `delegate` line becomes is written by these two.
    stands_on "activesupport",
      "lib/active_support/core_ext/module/delegation.rb" => ["def delegate(*methods, to: nil, prefix: nil, allow_nil: nil, private: nil)"],
      "lib/active_support/delegation.rb" => ["ActiveSupport::Delegation::<<self#generate: owner.module_eval(method_def.join(\";\"), file, line)"]

    at_run_time "FactoryBot.definition_file_paths", free: "the paths choose which files define factories; the gem reads the names of the files under the same paths, " \
      "and a name it declares on the proxy is one the proxy answers wherever it is called"
    at_run_time "the parent and the traits of a factory", free: "they choose which blocks run for a build, and every attribute block runs on an evaluator, every callback on a syntax runner"
    observed_by "definitions_conformance"
    assumes "no code of the app defines a method on FactoryBot::DefinitionProxy, FactoryBot::Syntax::Default::DSL, or FactoryBot::Evaluator; " \
            "a name the booted app defines on the proxy is left out, and the gem withholds a type where the app holds another def"

    PROXY = "::FactoryBot::DefinitionProxy"
    DSL = "::FactoryBot::Syntax::Default::DSL"
    # instance_eval passes the object as the block's argument too.
    ON_PROXY = "{ (#{PROXY}) [self: #{PROXY}] -> untyped }".freeze
    # An attribute's block runs with instance_exec on the evaluator, which
    # it gets as its argument when it takes one.
    ON_EVALUATOR = "{ (untyped) [self: ::FactoryBot::Evaluator] -> untyped }"
    # The type of each name the proxy answers in method_missing: an
    # attribute, with no argument or a nil one, and a block or none; an
    # association, with a hash, and no block, which association refuses.
    # A hash that does not name factory: raises, and only the hash's keys
    # say so, which a type cannot: such a call is not refused.
    ATTRIBUTE = "(?nil, *untyped) ?#{ON_EVALUATOR} -> untyped | (::Hash[untyped, untyped], *untyped) -> untyped".freeze
    DELEGATE = ["Module#delegate", "ActiveSupport::Delegation::<<self#generate"].freeze
    SHAPE = "(*untyped, **untyped)"
    TRAIT = "FactoryBot::Trait#initialize"

    gives "FactoryBot::Syntax::Default#define", "() { (#{DSL}) [self: #{DSL}] -> untyped } -> untyped",
      by: ["FactoryBot::Syntax::Default#define", "FactoryBot::Syntax::Default::DSL.run"]
    gives "FactoryBot::Syntax::Default::DSL#factory", "(untyped name, ?untyped options) ?#{ON_PROXY} -> untyped",
      by: ["FactoryBot::Syntax::Default::DSL#factory"]
    gives "FactoryBot::Syntax::Default::DSL#trait", "(untyped name) ?#{ON_PROXY} -> untyped",
      by: ["FactoryBot::Syntax::Default::DSL#trait", TRAIT]
    # A child factory's block runs when DSL#factory reads child_factories.
    gives "FactoryBot::DefinitionProxy#factory", "(untyped name, ?untyped options) ?#{ON_PROXY} -> untyped",
      by: ["FactoryBot::DefinitionProxy#factory", "FactoryBot::Syntax::Default::DSL#factory"]
    gives "FactoryBot::DefinitionProxy#trait", "(untyped name) ?#{ON_PROXY} -> untyped",
      by: ["FactoryBot::DefinitionProxy#trait", TRAIT]
    gives "FactoryBot::DefinitionProxy#transient", "() #{ON_PROXY} -> untyped",
      by: ["FactoryBot::DefinitionProxy#transient"]
    gives "FactoryBot::DefinitionProxy#initialize_with", "() ?{ () [self: ::FactoryBot::Decorator::AttributeHash] -> untyped } -> untyped",
      by: ["FactoryBot::DefinitionProxy#initialize_with", "FactoryBot::Definition#define_constructor", "FactoryBot::AttributeAssigner#build_class_instance",
           "FactoryBot::AttributeAssigner#method_tracking_evaluator"]
    %w[before after callback].each do |name|
      by = [*DELEGATE, *("FactoryBot::Definition##{name}" unless name == "callback"), "FactoryBot::Definition#callback", "FactoryBot::Callback#run", "FactoryBot::Callback#syntax_runner"]
      gives "FactoryBot::DefinitionProxy##{name}", "(*untyped) ?{ (untyped, untyped) [self: ::FactoryBot::SyntaxRunner] -> untyped } -> untyped",
        defined_by: "delegate :before, :after, :callback, to: :@definition", shape: SHAPE, by:
    end
    answers "FactoryBot::DefinitionProxy#%{accessor}", ATTRIBUTE,
      by: ["FactoryBot::DefinitionProxy#method_missing", "FactoryBot::DefinitionProxy#__declare_attribute__", "FactoryBot::DefinitionProxy#__valid_association_options?",
           "FactoryBot::DefinitionProxy#add_attribute", "FactoryBot::DefinitionProxy#association", "FactoryBot::Attribute::Dynamic#to_proc",
           "FactoryBot::Evaluator.define_attribute", "FactoryBot::EvaluatorClassDefiner#initialize", "FactoryBot::EvaluatorClassDefiner#evaluator_class"],
      answered_by: "FactoryBot::DefinitionProxy#method_missing", expands: "factory_attributes"

    # What the conformance must see in the shop alone: the class of self
    # in each block, and what the proxy does with each kind of argument.
    SEEN = {
      "selves" => {
        "define" => "FactoryBot::Syntax::Default::DSL", "factory" => "FactoryBot::DefinitionProxy", "trait" => "FactoryBot::DefinitionProxy",
        "child" => "FactoryBot::DefinitionProxy", "transient" => "FactoryBot::DefinitionProxy", "dsl_trait" => "FactoryBot::DefinitionProxy",
        "attribute" => "FactoryBot::Evaluator", "initialize_with" => "FactoryBot::Decorator::AttributeHash", "after" => "FactoryBot::SyntaxRunner"
      },
      "arguments" => { "none" => "declared", "nil" => "declared", "factory" => "declared", "string" => "NoMethodError", "hash" => "NoMethodError" }
    }.freeze

    def self.write(page)
      page.observed(**SEEN.transform_keys(&:to_sym))
      names = page.app_facts("factory_attributes")
      page.note(attributes: names.map { _1.fetch("accessor") }.sort)
    end

    # The blocks, classes, arguments, and outcomes as Lean names them.
    BLOCKS = { "define" => ".define", "factory" => ".factory", "trait" => ".trait", "child" => ".child", "transient" => ".transient",
               "dsl_trait" => ".dslTrait", "attribute" => ".attribute", "initialize_with" => ".initializeWith", "after" => ".after" }.freeze
    CLASSES = { "FactoryBot::Syntax::Default::DSL" => ".dsl", "FactoryBot::DefinitionProxy" => ".proxy", "FactoryBot::Evaluator" => ".evaluator",
                "FactoryBot::Decorator::AttributeHash" => ".attributeHash", "FactoryBot::SyntaxRunner" => ".syntaxRunner" }.freeze
    ARGUMENTS = { "none" => ".none", "nil" => ".nil", "factory" => "(.hash true)", "hash" => "(.hash false)", "string" => ".other" }.freeze
    OUTCOMES = { "declared" => ".declared", "NoMethodError" => ".noMethod" }.freeze

    # Lean decides the self the conformance saw in each block and what
    # each first argument did, against the model of the marker lines.
    def self.certify(lean, report, _signatures)
      seen = report.fetch("observations")
      selves = seen.fetch("selves").map { |block, cls| lean.tuple(BLOCKS.fetch(block, ".other"), CLASSES.fetch(cls, ".other")) }
      arguments = seen.fetch("arguments").map { |arg, outcome| lean.tuple(ARGUMENTS.fetch(arg), OUTCOMES.fetch(outcome, ".associationError")) }
      lean.decide "agrees", lean.list(selves), lean.list(arguments),
        about: "Each block ran on the class the marker lines run it on, and each first argument did what method_missing does with it."
    end

    def self.examples(probe, _report)
      probe.with(ruby: "", rbs: "module FactoryBot\n  class Evaluator\n  end\n  class DefinitionProxy\n    def caption: #{ATTRIBUTE}\n  end\nend\n")
      probe.accepts "proxy.caption { 1 }", proxy: PROXY, as: "untyped"
      probe.accepts "proxy.caption(nil)", proxy: PROXY, as: "untyped"
      probe.accepts "proxy.caption(factory: :sigfactory)", proxy: PROXY, as: "untyped"
      probe.refuses "proxy.caption(\"text\")", proxy: PROXY, because: "Ruby::UnresolvedOverloading"
    end
  end
end
