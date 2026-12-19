# frozen_string_literal: true

# The contract of the readers a test gets for each fixture set:
# `users(:aki)` is the record of the fixture aki of the set users. No def
# holds a reader. `fixtures :all` puts the name of each set in the class
# attribute fixture_sets, and TestFixtures#method_missing answers a name
# that is a key of it. So the gem declares the readers in the skeleton of
# the class whose body runs `fixtures :all`, in a file that requires
# rails/test_help, which includes TestFixtures. README.md beside this file
# says what it stands on.
#
# Boundary: this file reads what the conformance saw on the shop and the
# fixture sets the application holds, as the gem reads them
# (pipeline/app_facts.rb), and writes signatures. It loads no gem of the
# application; fixture_readers_conformance.rb loads the shop's.

require_relative "../../../contract"

module Contracts
  class FixtureReaders < Contract
    about "The reader of each fixture set that `fixtures :all` names: with a fixture's name it gives that record of the set's model, with none or several names an Array of them."
    after "delegated_types"

    stands_on "activerecord",
      "lib/active_record/test_fixtures.rb" => [
        "ActiveRecord::TestFixtures#method_missing: if fixture_sets.key?(method.name)",
        "ActiveRecord::TestFixtures#method_missing: active_record_fixture(method, ...)",
        "ActiveRecord::TestFixtures#active_record_fixture: access_fixture(fs_name, *fixture_names)",
        "ActiveRecord::TestFixtures#access_fixture: force_reload = fixture_names.pop if fixture_names.last == true || fixture_names.last == :reload",
        "ActiveRecord::TestFixtures#access_fixture: return_single_record = fixture_names.size == 1",
        "ActiveRecord::TestFixtures#access_fixture: fixture_names = @loaded_fixtures[fs_name].fixtures.keys if fixture_names.empty?",
        "ActiveRecord::TestFixtures#access_fixture: return_single_record ? instances.first : instances",
        "ActiveRecord::TestFixtures::ClassMethods#fixtures: names.map! { |f| f[path.to_s.size..-5].delete_prefix(\"/\") }",
        "ActiveRecord::TestFixtures::ClassMethods#fixtures: setup_fixture_accessors(fixture_set_names)",
        "ActiveRecord::TestFixtures::ClassMethods#setup_fixture_accessors: fixture_sets[key] = fs_name"
      ],
      "lib/active_record/fixtures.rb" => [
        "ActiveRecord::Fixture#find: model_class.find_by!(pk_clauses)",
        "ActiveRecord::FixtureSet#read_fixture_files: self.model_class ||= default_fixture_model_class",
        "ActiveRecord::FixtureSet#default_fixture_model_class: klass if klass && klass < ActiveRecord::Base",
        "ActiveRecord::FixtureSet::<<self#default_fixture_model_name: fixture_set_name.singularize.camelize :"
      ]
    at_run_time "rails/test_help and fixture_paths", assumed: "requiring rails/test_help includes ActiveRecord::TestFixtures in ActiveSupport::TestCase " \
      "and starts its fixture_paths with test/fixtures, and no code of the app adds a path"
    at_run_time "@loaded_fixtures and the fixture files", assumed: "the fixtures a test reads are the ones the fixture files name, loaded from those files"
    at_run_time "fixture_class_names", free: "set_fixture_class can give a set another class; a call of it in the app's checked code leaves every reader untyped"
    observed_by "fixture_readers_conformance"
    assumes "no code of the app defines method_missing on a test class ahead of TestFixtures"

    BY = %w[
      ActiveRecord::TestFixtures#method_missing ActiveRecord::TestFixtures#active_record_fixture ActiveRecord::TestFixtures#access_fixture
      ActiveRecord::TestFixtures::ClassMethods#fixtures ActiveRecord::TestFixtures::ClassMethods#setup_fixture_accessors
      ActiveRecord::Fixture#find ActiveRecord::FixtureSet#read_fixture_files ActiveRecord::FixtureSet#default_fixture_model_class
      ActiveRecord::FixtureSet::<<self#default_fixture_model_name
    ].freeze
    OWNER = "ActiveSupport::TestCase"
    ALL = "fixtures :all"
    HELP = "rails/test_help"
    OVERRIDDEN_BY = %w[set_fixture_class fixture_paths= fixture_paths].freeze

    # A literal name of the set picks the record; a name in a variable
    # may be :reload, which picks every record, so it gets the last,
    # untyped overload. %{names} holds each fixture's name as a Symbol
    # and as a String.
    TYPE = "(:reload | true) -> ::Array[::%{model}] | () -> ::Array[::%{model}] | (%{names}, ?(:reload | true)) -> ::%{model} " \
      "| (%{names}, %{names}, *%{names}) -> ::Array[::%{model}] | (*untyped) -> untyped"

    answers "#{OWNER}#%{accessor}", TYPE, by: BY, answered_by: "ActiveRecord::TestFixtures#method_missing",
      enabled_by: ALL, required: HELP, expands: "fixture_sets", overridden_by: OVERRIDDEN_BY
    answers "#{OWNER}#%{accessor}", "(*untyped, **untyped) ?{ (untyped) -> untyped } -> untyped", by: BY, answered_by: "ActiveRecord::TestFixtures#method_missing",
      enabled_by: ALL, required: HELP, expands: "unsettled_fixture_sets", overridden_by: OVERRIDDEN_BY,
      untyped: "the text of its fixture file does not settle the names of its fixtures or its model, which sigfactory reads without running the file, so it stays untyped"

    # What the conformance must see in the shop alone: what the reader of
    # a set gives for one name, one name and :reload, two names, and none.
    SEEN = { "answers" => { "one" => "SigfactoryCrate", "reload" => "SigfactoryCrate", "two" => "Array:2", "none" => "Array:2", "reload_alone" => "Array:2" } }.freeze

    # The sets the booted application holds, as the gem reads them.
    def self.write(page)
      page.observed(**SEEN.transform_keys(&:to_sym))
      sets = page.app_facts("fixture_sets")
      page.note(sets: sets.map { _1.fetch("accessor") }.sort)
    end

    # FixtureReaders.lean holds what each call of the conformance's reader
    # gave to the model of access_fixture: one name gives the record, and
    # no name, :reload alone, or two names give an Array.
    def self.certify(lean, report, _signatures)
      answers = report.fetch("observations").fetch("answers")
      lean.decide "agrees", lean.list(SEEN.fetch("answers").keys.map { lean.string(answers.fetch(_1).to_s) }),
        about: "Each call of a fixture set's reader gave one record or an Array, as access_fixture does."
    end

    def self.examples(probe, _report)
      probe.with(ruby: "class FixtureCrate\nend\nclass FixtureTest\nend\n",
        rbs: "class FixtureCrate\nend\nclass FixtureTest\n  def crates: #{format(TYPE, model: "FixtureCrate", names: ':big | "big" | :small | "small"')}\nend\n")
      probe.accepts "test.crates(:big)", test: "::FixtureTest", as: "::FixtureCrate"
      probe.accepts "test.crates(\"small\", :reload)", test: "::FixtureTest", as: "::FixtureCrate"
      probe.accepts "test.crates(:big, :small)", test: "::FixtureTest", as: "::Array[::FixtureCrate]"
      probe.accepts "test.crates", test: "::FixtureTest", as: "::Array[::FixtureCrate]"
      probe.accepts "test.crates(:reload)", test: "::FixtureTest", as: "::Array[::FixtureCrate]"
      probe.refuses "test.crates(:reload)", test: "::FixtureTest", as: "::FixtureCrate"
      probe.refuses "test.crates(:big)", test: "::FixtureTest", as: "::Array[::FixtureCrate]"
    end
  end
end
