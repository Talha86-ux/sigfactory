# frozen_string_literal: true

# Recheck the conversions at callers. A non-integer payload must survive
# an in-memory cast, even if the database decoder always produces integers.
require_relative "../../lib/sigfactory/scarp_project"
require "tmpdir"
require "fileutils"

output = ARGV.fetch(0)
Dir.mktmpdir do |dir|
  Dir.mkdir("#{dir}/sig")
  %w[sig/readers.rbs app/constructors.rbs app/models.rbs scoped.rbs conversions.rbs].each do |path|
    FileUtils.cp("#{output}/#{path}", "#{dir}/sig")
  end
  File.write("#{dir}/Steepfile", <<~STEEP)
    target :shop do
      disable_collection
      signature "sig"
      check "calls.rb"
    end
  STEEP
  File.write("#{dir}/sig/check.rbs", <<~RBS)
    class Conversions
      def cast_value: [A] (Money[A]) -> A
      def write: [A] (Money[A]) -> A
      def read: (String) -> Integer
      def absent: () -> nil
      def amount: (Integer) -> Integer
      def wrong_cast: () -> Integer
      def wrong_write: () -> Integer
      def wrong_read: () -> String
      def wrong_sum: (Coupon) -> Money[Integer]
      def wrong_nil: () -> Integer
    end
  RBS
  File.write("#{dir}/calls.rb", <<~RUBY)
    class Conversions
      def cast_value(m) = Money::Type.new.cast(m).cents
      def write(m) = Money::Type.new.serialize(m)
      def read(x) = Money::Type.new.deserialize(x).cents
      def absent = Money::Type.new.deserialize(nil)
      def amount(i) = Money::Type.new.cast(i).cents
      def wrong_cast = Money::Type.new.cast(Money.new("17")).cents
      def wrong_write = Money::Type.new.serialize(Money.new("17"))
      def wrong_read = Money::Type.new.deserialize("17").cents
      def wrong_sum(c) = c.orders.paid_total
      def wrong_nil = Money::Type.new.deserialize(nil)
    end
  RUBY
  project = Sigfactory::Project.open(dir)
  raise unless project.checked_files == ["calls.rb"]
  errors = project.diagnostics(untyped: true).map { |d, _| [d.line, d.id] }.sort
  raise errors.inspect unless errors == (7..11).map { [_1, "Ruby::MethodBodyTypeMismatch"] }
  puts "The type checker accepted five conversions and rejected five wrong return contracts."
end
