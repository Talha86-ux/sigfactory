# frozen_string_literal: true

# Defines factories of its own in the shop and builds one: it notes the
# class of self in each block FactoryBot runs, and what the definition
# proxy does with a name and each kind of argument. Its class is a plain
# Ruby class, so nothing is written to a database, and its factories go
# when it ends.

require_relative "../../../conformance"

Contracts::Conformance.run("definitions", plan: :required) do |check|
  require "factory_bot"
  selves = {}
  note = ->(key, object) { selves[key] = Module.instance_method(:name).bind_call(Kernel.instance_method(:class).bind_call(object).ancestors.find { Module.instance_method(:name).bind_call(_1) }) }
  thing = Class.new do
    attr_accessor :label, :size

    def self.name = "SigfactoryThing"
  end
  Object.const_set(:SigfactoryThing, thing)
  begin
    check.holds("the proxy defines no attribute") { !FactoryBot::DefinitionProxy.method_defined?(:label) && !FactoryBot::DefinitionProxy.private_method_defined?(:label) }
    FactoryBot.define do
      note.("define", self)
      factory :sigfactory_thing, class: "SigfactoryThing" do
        note.("factory", self)
        label { note.("attribute", self) && "box" }
        transient do
          note.("transient", self)
          size { 1 }
        end
        trait :big do
          note.("trait", self)
        end
        initialize_with { note.("initialize_with", self) && SigfactoryThing.new }
        after(:build) { |_thing, _evaluator| note.("after", self) }
        factory :sigfactory_child do
          note.("child", self)
        end
      end
      trait :sigfactory_shared do
        note.("dsl_trait", self)
      end
    end
    check.holds("the attribute is the one declared") { FactoryBot.build(:sigfactory_thing).label == "box" }
    FactoryBot.build(:sigfactory_child)
    arguments = check.observing do
      ["none", "nil", "factory", "string", "hash"].to_h do |key|
        given = { "none" => [], "nil" => [nil], "factory" => [{ factory: :sigfactory_thing }], "string" => ["text"], "hash" => [{ strategy: :build }] }.fetch(key)
        outcome = begin
          FactoryBot.define { factory(:"sigfactory_#{key}", class: "SigfactoryThing") { label(*given) } }
          "declared"
        rescue NoMethodError
          "NoMethodError"
        end
        [key, outcome]
      end
    end
    check.saw(selves: selves.sort.to_h, arguments:)
  ensure
    FactoryBot::Internal.factories.clear
    FactoryBot::Internal.traits.clear
    Object.send(:remove_const, :SigfactoryThing)
  end
end
