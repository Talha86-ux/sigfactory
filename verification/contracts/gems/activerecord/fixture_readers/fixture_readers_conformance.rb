# frozen_string_literal: true

# Reads the fixtures of one set of its own through the reader the test
# class gets, in the shop alone: with one name, one name and :reload, two
# names, none, and :reload alone. The fixture file goes in a folder it
# makes and removes, and the rows in a table of its own in memory.

require "tmpdir"
require_relative "../../../conformance"

Contracts::Conformance.run("fixture_readers", database: :memory, plan: :required) do |check|
  require "active_support/test_case"
  require "active_record/fixtures"
  check.table(:sigfactory_crates) { |t| t.string :label }
  Object.const_set(:SigfactoryCrate, Class.new(ActiveRecord::Base) { self.table_name = "sigfactory_crates" })
  Dir.mktmpdir do |folder|
    File.write(File.join(folder, "sigfactory_crates.yml"), "big:\n  label: big\nsmall:\n  label: small\n")
    test = Class.new(ActiveSupport::TestCase) do
      include ActiveRecord::TestFixtures

      def self.name = "SigfactoryFixtureTest"
      self.fixture_paths = [folder]
      self.use_transactional_tests = false
      fixtures :all

      def reads = nil
    end
    check.holds("fixtures :all names the set by its file") { test.fixture_sets == { "sigfactory_crates" => "sigfactory_crates" } }
    check.holds("no def holds the reader") { !test.method_defined?(:sigfactory_crates) && !test.private_method_defined?(:sigfactory_crates) }
    running = test.new("reads")
    running.before_setup
    begin
      shape = ->(value) { value.is_a?(Array) ? "Array:#{value.size}" : value.class.name }
      answers = check.observing do
        {
          "one" => shape.(running.sigfactory_crates(:big)),
          "reload" => shape.(running.sigfactory_crates("small", :reload)),
          "two" => shape.(running.sigfactory_crates(:big, :small)),
          "none" => shape.(running.sigfactory_crates),
          "reload_alone" => shape.(running.sigfactory_crates(:reload))
        }
      end
      check.saw(answers:)
    ensure
      running.after_teardown
    end
  end
end
