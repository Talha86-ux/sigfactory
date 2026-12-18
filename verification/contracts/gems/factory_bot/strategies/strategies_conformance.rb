# frozen_string_literal: true

# Defines factories of its own in the shop for a model of its own, on a
# table of its own in memory, and runs each strategy on them: it notes
# the class of what each gives and whether create saved it, and what the
# booted app says of each factory, as sigfactory's Reflect reads it. Its
# factories, its model, and its table go when it ends.

require_relative "../../../conformance"

Contracts::Conformance.run("strategies", database: :memory, plan: :required) do |check|
  require "factory_bot"
  require File.expand_path("../../../../../lib/sigfactory/reflect", __dir__)
  check.table(:sigfactory_crates) do |t|
    t.string :label, null: false
    t.string :type
  end
  crate = Class.new(ActiveRecord::Base) { self.table_name = "sigfactory_crates" }
  Object.const_set(:SigfactoryCrate, crate)
  held = lambda do |record|
    if record.new_record? then "new"
    elsif record.destroyed? then "destroyed"
    elsif record.class.exists?(record.id) then "saved"
    else "stubbed"
    end
  end
  told = ->(record) { record.is_a?(Array) ? "Array:#{record.size} #{record.map(&held).uniq.join(",")}" : "#{record.class.name} #{held.(record)}" }
  begin
    FactoryBot.define do
      factory :sigfactory_crate, class: "SigfactoryCrate", aliases: [:sigfactory_crate_alias] do
        label { "box" }
        trait :lazy do
          skip_create
        end
      end
      factory :sigfactory_lazy_crate, class: "SigfactoryCrate" do
        label { "box" }
        skip_create
      end
      factory :sigfactory_late_crate, class: "SigfactoryCrate" do
        label { "box" }
        after(:create) { |record| record.destroy }
      end
      factory :sigfactory_made_crate, class: "SigfactoryCrate" do
        initialize_with { "made" }
      end
    end
    records = check.observing do
      bot = Object.new.extend(FactoryBot::Syntax::Methods)
      {
        "build" => told.(bot.build(:sigfactory_crate)), "build_stubbed" => told.(bot.build_stubbed(:sigfactory_crate)),
        "create" => told.(bot.create(:sigfactory_crate_alias)), "create_list" => told.(bot.create_list(:sigfactory_crate, 2)),
        "create_pair" => told.(bot.create_pair(:sigfactory_crate)),
        "skip_create" => told.(bot.create(:sigfactory_lazy_crate)), "after_create" => told.(bot.create(:sigfactory_late_crate)),
        "traited" => told.(bot.create(:sigfactory_crate, :lazy)),
        # A factory with no trait to name: the form with traits passes only
        # overrides, as a Hash, and gives what the call without them gives;
        # a trait it cannot name raises before anything is built.
        "untraited_overrides" => told.(bot.create(:sigfactory_late_crate, { label: "tin" })),
        "unregistered_trait" => begin
          bot.create(:sigfactory_late_crate, :missing).class.name
        rescue KeyError => e
          e.class.name
        end,
        "initialize_with" => bot.build(:sigfactory_made_crate).class.name
      }
    end
    # The values name each factory by all of its names; one is enough here.
    said = Sigfactory::Reflect::FactoryStrategies.values
    told_kinds = %w[factory_saved factory_saved_traited factory_called_back factory_called_back_traited factory_unsaved factory_unsaved_traited].to_h do |kind|
      mine = said[kind].select { _1.fetch("model") == "SigfactoryCrate" }
      [kind, mine.map { "#{_1.fetch("strategy")} #{_1.fetch("names")[/\w+/]}" }.sort]
    end
    check.holds("the alias is told with the name") { said["factory_saved"].any? { _1.fetch("names").include?(":sigfactory_crate_alias") } }
    check.saw(records:, told: told_kinds)
  ensure
    FactoryBot::Internal.factories.clear
    FactoryBot::Internal.traits.clear
    Object.send(:remove_const, :SigfactoryCrate)
  end
end
