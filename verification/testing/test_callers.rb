# frozen_string_literal: true

# Type-check the original tests and helper plus mutations inside the blocks.
# A well-typed assertion can still fail when it runs.
require_relative "../../lib/sigfactory/scarp_project"
require "tmpdir"
require "fileutils"

root = ARGV.fetch(0)
Dir.mktmpdir do |dir|
  Dir.mkdir("#{dir}/sig")
  %w[sig/readers.rbs app/constructors.rbs key_models.rbs test_scopes.rbs conversions.rbs concerns.rbs testing.rbs].each do |path|
    FileUtils.cp("#{root}/#{path}", "#{dir}/sig")
  end
  File.write("#{dir}/Steepfile", "target :shop do\n disable_collection\n signature 'sig'\n check 'test'\nend\n")
  Dir.mkdir("#{dir}/test")
  %w[models/order_test.rb test_helper.rb].each do |path|
    FileUtils.cp(File.expand_path("../../test/fixture/shop/test/#{path}", __dir__), "#{dir}/test")
  end
  File.write("#{dir}/sig/probe.rbs", <<~RBS)
    class OrderTest
      def result: () -> true
      def wrong: () -> false
      def subject: () -> Customer
    end
  RBS
  File.write("#{dir}/test/calls.rb", <<~RUBY)
    class OrderTest
      def result = assert_equal(1, 1.0)
      def wrong = assert_empty([])
      def subject = regular
      setup do
        subject.orders.create!(total: Money.new(12), placed_at: Time.current)
        regular(42)
      end
      test "assertions" do
        assert_empty ""
        assert_equal 1, 2
        assert_empty 1
        assert_equal 1
        assert_equal 1, 2, 3
        subject.orders.create!(total: Money.new("12"), placed_at: Time.current)
        Order.placed.where(customer_id: Order::Id[1]).count
      end
      test :wrong_name do
      end
      test "no block"
    end
  RUBY
  project = Sigfactory::Project.open(dir)
  raise unless project.checked_files.sort == %w[test/calls.rb test/order_test.rb test/test_helper.rb]
  errors = project.diagnostics(untyped: true).map { |d, _| [d.path, d.line, d.id] }.sort
  expected = [[3, "Ruby::MethodBodyTypeMismatch"], [7, "Ruby::ArgumentTypeMismatch"],
              [12, "Ruby::ArgumentTypeMismatch"], [13, "Ruby::InsufficientPositionalArguments"],
              [14, "Ruby::ArgumentTypeMismatch"], [15, "Ruby::ArgumentTypeMismatch"],
              [16, "Ruby::ArgumentTypeMismatch"], [18, "Ruby::ArgumentTypeMismatch"],
              [20, "Ruby::RequiredBlockMissing"]]
  raise errors.inspect unless errors == expected.map { |line, code| ["test/calls.rb", line, code] }
  puts "The type checker checked OrderTest and its helper and rejected nine invalid test uses."
end
