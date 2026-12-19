# frozen_string_literal: true

# The contract of FactoryBot's strategy methods: `build`, `create`, and
# `build_stubbed`, with their `_list` and `_pair` forms, which a test
# calls with the name of a factory. The method runs the factory with the
# strategy, and each of the three strategies gives the object the
# factory's constructor made, after the callbacks ran. FactoryBot's own
# constructor calls `new` on the factory's build class, and Active
# Record's `new` gives a record of that class or of a subclass of it.
# FactoryBot's own to_create is `save!`, so the create strategy gives a
# saved record unless another to_create or a callback after the save
# runs. The booted app says, for each factory, which of these hold
# (Sigfactory::Reflect::FactoryStrategies), so a call that names the
# factory gets the record's type: saved, or as a record that may not be
# saved. Any other call keeps the untyped overload. README.md beside
# this file says what it stands on.
#
# Boundary: this file reads what the conformance saw on the shop, and
# writes no signature of its own: the gem ships the types. It loads no
# gem; strategies_conformance.rb loads the shop's FactoryBot.

require_relative "../../../contract"

module Contracts
  class Strategies < Contract
    about "FactoryBot's build, create, and build_stubbed with the name of a factory: a record of the factory's build class, " \
          "saved by create where the factory keeps FactoryBot's own constructor, to_create, and no callback after the save, for the call with traits only where no trait changes them."
    after "definitions"

    REGISTRAR = "FactoryBot::StrategySyntaxMethodRegistrar"
    stands_on "factory_bot",
      "lib/factory_bot/strategy_syntax_method_registrar.rb" => [
        "FactoryBot::StrategySyntaxMethodRegistrar#define_singular_strategy_method: FactoryRunner.new(name, strategy_name, traits_and_overrides).run(&block)",
        "FactoryBot::StrategySyntaxMethodRegistrar#define_list_strategy_method: send(strategy_name, name, *traits_and_overrides, &block_with_index)",
        "FactoryBot::StrategySyntaxMethodRegistrar#define_pair_strategy_method: Array.new(2) { send(strategy_name, name, *traits_and_overrides, &block) }",
        "FactoryBot::StrategySyntaxMethodRegistrar#define_syntax_method: define_method(name, &block)"
      ],
      "lib/factory_bot/factory_runner.rb" => [
        "FactoryBot::FactoryRunner#initialize: @overrides = traits_and_overrides.extract_options!",
        "FactoryBot::FactoryRunner#run: factory = FactoryBot::Internal.factory_by_name(@name)",
        "FactoryBot::FactoryRunner#run: factory = factory.with_traits(@traits)",
        "FactoryBot::FactoryRunner#run: factory.run(runner_strategy, @overrides, &block)"
      ],
      "lib/factory_bot/factory.rb" => [
        "FactoryBot::Factory#run: strategy = Strategy.lookup_strategy(build_strategy).new",
        "FactoryBot::Factory#run: attribute_assigner = AttributeAssigner.new(evaluator, build_class, &compiled_constructor)",
        "FactoryBot::Factory#run: evaluation = Evaluation.new(evaluator, attribute_assigner, compiled_to_create, observer)",
        "FactoryBot::Factory#run: instance = strategy.result(evaluation).tap(&block)",
        "FactoryBot::Factory#with_traits: factory_with_traits.append_traits traits",
        "FactoryBot::Factory#compiled_to_create: hierarchy_instance.to_create",
        "FactoryBot::Factory#compiled_constructor: hierarchy_instance.constructor"
      ],
      "lib/factory_bot/strategy.rb" => [
        "FactoryBot::Strategy.lookup_strategy: FactoryBot::Internal.strategy_by_name(name_or_object)"
      ],
      "lib/factory_bot/evaluation.rb" => [
        "FactoryBot::Evaluation#create: else @to_create[result_instance]"
      ],
      "lib/factory_bot/attribute_assigner.rb" => [
        "FactoryBot::AttributeAssigner#object: build_class_instance.tap do |instance|",
        "FactoryBot::AttributeAssigner#build_class_instance: @build_class_instance ||= method_tracking_evaluator.instance_exec(&@instance_builder)",
        "FactoryBot::AttributeAssigner#decorated_evaluator: Decorator::NewConstructor.new("
      ],
      "lib/factory_bot/decorator.rb" => [
        "FactoryBot::Decorator#method_missing: @component.send(...)"
      ],
      "lib/factory_bot/decorator/new_constructor.rb" => [
        "FactoryBot::Decorator::NewConstructor#initialize: @build_class = build_class"
      ],
      "lib/factory_bot/configuration.rb" => [
        "FactoryBot::Configuration#initialize: to_create(&:save!)",
        "FactoryBot::Configuration#initialize: initialize_with { new }"
      ],
      "lib/factory_bot/strategy/build.rb" => ["FactoryBot::Strategy::Build#result: evaluation.object.tap do |instance|"],
      "lib/factory_bot/strategy/create.rb" => [
        "FactoryBot::Strategy::Create#result: evaluation.object.tap do |instance|",
        "FactoryBot::Strategy::Create#result: evaluation.create(instance)"
      ],
      "lib/factory_bot/strategy/stub.rb" => ["FactoryBot::Strategy::Stub#result: evaluation.object.tap do |instance|"]
    # Active Record's new gives a record of the class, or of a subclass
    # of it that the inheritance column names.
    stands_on "activerecord",
      "lib/active_record/inheritance.rb" => [
        "ActiveRecord::Inheritance::ClassMethods#new: subclass.new(attributes, &block)",
        "ActiveRecord::Inheritance::ClassMethods#find_sti_class: unless subclass == self || descendants.include?(subclass)"
      ]

    at_run_time "the factories, their traits, constructors, to_create, callbacks, and build classes",
      free: "the booted app says which factory keeps FactoryBot's own constructor and to_create, and which trait changes them; a factory it cannot say this of stays untyped"
    at_run_time "FactoryBot::Internal.strategies", free: "a strategy is typed only where its name finds FactoryBot's own class"
    observed_by "strategies_conformance"
    assumes "the factories, traits, and strategies the booted app holds are the ones the tests run with: no test file calls FactoryBot.modify, FactoryBot.reload, or register_strategy, " \
            "or defines a factory outside the definition files"
    assumes "no class of the tests defines build, create, or build_stubbed ahead of FactoryBot::Syntax::Methods"

    METHODS = "FactoryBot::Syntax::Methods"
    BLOCK = "?{ (untyped) -> untyped }"
    SAVED = "::%{model}"
    UNSAVED = "(::%{model} & ::%{model}::_Unsaved)"
    RUN = ["FactoryBot::FactoryRunner#initialize", "FactoryBot::FactoryRunner#run", "FactoryBot::Factory#run", "FactoryBot::Factory#compiled_constructor",
           "FactoryBot::Strategy.lookup_strategy", "FactoryBot::AttributeAssigner#object", "FactoryBot::AttributeAssigner#build_class_instance",
           "FactoryBot::AttributeAssigner#decorated_evaluator", "FactoryBot::Decorator#method_missing", "FactoryBot::Decorator::NewConstructor#initialize",
           "FactoryBot::Configuration#initialize", "FactoryBot::Strategy::Build#result", "FactoryBot::Strategy::Create#result", "FactoryBot::Strategy::Stub#result",
           "ActiveRecord::Inheritance::ClassMethods#new", "ActiveRecord::Inheritance::ClassMethods#find_sti_class"].freeze
    SAVE = ["FactoryBot::Factory#compiled_to_create", "FactoryBot::Evaluation#create"].freeze
    TRAITS = ["FactoryBot::Factory#with_traits"].freeze

    # Each form: its suffix, the generator, the def line in it, the
    # shape, what comes between the name and the overrides, and how the
    # record is held.
    FORMS = [
      ["", "define_singular_strategy_method", "define_syntax_method(strategy_name) do |name, *traits_and_overrides, &block|",
       "(untyped name, *untyped traits_and_overrides)", "", ->(record) { record }],
      ["_list", "define_list_strategy_method", "define_syntax_method(\"\#{strategy_name}_list\") do |name, amount, *traits_and_overrides, &block|",
       "(untyped name, untyped amount, *untyped traits_and_overrides)", ", untyped amount", ->(record) { "::Array[#{record}]" }],
      ["_pair", "define_pair_strategy_method", "define_syntax_method(\"\#{strategy_name}_pair\") do |name, *traits_and_overrides, &block|",
       "(untyped name, *untyped traits_and_overrides)", "", ->(record) { "::Array[#{record}]" }]
    ].freeze
    # What a create of a factory with a callback after the save takes for
    # granted: the callback gets the saved record, and only an assignment
    # of nil that it does not save could make a column nil again.
    CALLED_BACK = "no after(:create) or after(:all) callback of a factory sets its record's key or a column the database holds NOT NULL to nil"
    # Each expansion: the record it gives, whether it is for a call with
    # traits, whether it stands on to_create, and what it alone assumes.
    KINDS = { "factory_saved" => [SAVED, false, true, []], "factory_saved_traited" => [SAVED, true, true, []],
              "factory_called_back" => [SAVED, false, true, [CALLED_BACK]], "factory_called_back_traited" => [SAVED, true, true, [CALLED_BACK]],
              "factory_unsaved" => [UNSAVED, false, false, []], "factory_unsaved_traited" => [UNSAVED, true, false, []] }.freeze

    FORMS.each do |suffix, generator, line, shape, between, held|
      KINDS.each do |expands, (record, traited, saves, assumes)|
        # A call with no traits passes the name and the overrides as
        # keywords; one with traits passes them between.
        lead = traited ? "*untyped, " : ""
        type = "(%{names}#{between}, #{lead}**untyped) #{BLOCK} -> #{held.(record)}"
        by = ["#{REGISTRAR}##{generator}", "#{REGISTRAR}#define_syntax_method", *RUN, *(SAVE if saves), *(TRAITS if traited)]
        by << "#{REGISTRAR}#define_singular_strategy_method" unless suffix.empty?
        gives "#{METHODS}#%{strategy}#{suffix}", type, by: by.uniq, generator: "#{REGISTRAR}##{generator}", expands:, defined_by: line, shape:, partial: true, assumes:
      end
    end

    # What the conformance must see in the shop alone: the class of what
    # each strategy gives for each kind of factory, whether create saved
    # it, and what the booted app says of each factory.
    SEEN = {
      "records" => {
        "build" => "SigfactoryCrate new", "build_stubbed" => "SigfactoryCrate stubbed", "create" => "SigfactoryCrate saved",
        "create_list" => "Array:2 saved", "create_pair" => "Array:2 saved",
        "skip_create" => "SigfactoryCrate new", "after_create" => "SigfactoryCrate destroyed", "traited" => "SigfactoryCrate new",
        "untraited_overrides" => "SigfactoryCrate destroyed", "unregistered_trait" => "KeyError", "initialize_with" => "String"
      },
      "told" => {
        "factory_saved" => ["create sigfactory_crate"],
        "factory_saved_traited" => [],
        "factory_called_back" => ["create sigfactory_late_crate"],
        "factory_called_back_traited" => ["create sigfactory_late_crate"],
        "factory_unsaved" => ["build sigfactory_crate", "build sigfactory_late_crate", "build sigfactory_lazy_crate",
                              "build_stubbed sigfactory_crate", "build_stubbed sigfactory_late_crate", "build_stubbed sigfactory_lazy_crate",
                              "create sigfactory_lazy_crate"],
        "factory_unsaved_traited" => ["build sigfactory_crate", "build sigfactory_late_crate", "build sigfactory_lazy_crate",
                                      "build_stubbed sigfactory_crate", "build_stubbed sigfactory_late_crate", "build_stubbed sigfactory_lazy_crate",
                                      "create sigfactory_crate", "create sigfactory_lazy_crate"]
      }
    }.freeze

    def self.write(page)
      page.observed(**SEEN.transform_keys(&:to_sym))
      page.note(factories: KINDS.keys.to_h { [_1, page.app_facts(_1).map { |value| "#{value.fetch("strategy")} #{value.fetch("names")}" }.sort] })
    end

    # The cases and the states as Lean names them.
    CASES = { "build" => ".build", "build_stubbed" => ".buildStubbed", "create" => ".create", "create_list" => ".createList",
              "create_pair" => ".createPair", "skip_create" => ".skipCreate", "after_create" => ".afterCreate", "traited" => ".traited",
              "untraited_overrides" => ".untraitedOverrides", "unregistered_trait" => ".unregisteredTrait", "initialize_with" => ".initializeWith" }.freeze
    STATES = { "new" => ".fresh", "stubbed" => ".stubbed", "saved" => ".saved", "destroyed" => ".destroyed" }.freeze

    # Lean decides what each call of the conformance gave against the
    # model of the run and the kind the contract writes for it. A record
    # of the model, or a list of two in one state, is that state; a
    # KeyError is a raise; anything else is a value that is no record.
    def self.certify(lean, report, _signatures)
      seen = report.fetch("observations").fetch("records").map do |name, told|
        held = told[/\A(?:SigfactoryCrate|Array:2) (\w+)\z/, 1]
        state = held ? STATES.fetch(held, ".notRecord") : told == "KeyError" ? ".raised" : ".notRecord"
        lean.tuple(CASES.fetch(name), state)
      end
      lean.decide "agrees", lean.list(seen), about: "Each strategy gave a record the kind of its factory allows: saved for create with FactoryBot's own to_create and no callback."
    end

    def self.examples(probe, _report)
      rbs = "class Crate\nend\nmodule FactoryBot\n  module Syntax\n    module Methods\n" \
            "      def create: (:crate | \"crate\", **untyped) #{BLOCK} -> ::Crate | (untyped name, *untyped traits_and_overrides) #{BLOCK} -> untyped\n" \
            "    end\n  end\nend\nclass Spec\n  include FactoryBot::Syntax::Methods\nend\n"
      probe.with(ruby: "", rbs:)
      probe.accepts "spec.create(:crate)", spec: "::Spec", as: "::Crate"
      probe.accepts "spec.create(:crate, size: 1)", spec: "::Spec", as: "::Crate"
      probe.accepts "spec.create(:other)", spec: "::Spec", as: "untyped"
      probe.accepts "spec.create(:crate, :big)", spec: "::Spec", as: "untyped"
      probe.refuses "spec.create(:crate).volume", spec: "::Spec", because: "Ruby::NoMethod"
    end
  end
end
