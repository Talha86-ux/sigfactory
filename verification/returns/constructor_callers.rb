# frozen_string_literal: true

# Type check the recovered app interfaces with the generated gem declarations.
# This isolated project never loads the fixture's handwritten signatures.
require "tmpdir"
require_relative "../../lib/sigfactory/scarp_project"

constructors, dependencies = ARGV
Dir.mktmpdir do |root|
  File.write("#{root}/Steepfile", <<~STEEP)
    target :shop do
      disable_collection
      signature "sig"
      check "calls.rb"
    end
  STEEP
  Dir.mkdir("#{root}/sig")
  File.write("#{root}/sig/shop.rbs", File.read(constructors))
  File.write("#{root}/sig/gems.rbs", File.read(dependencies))
  File.write("#{root}/sig/calls.rbs", <<~RBS)
    class FactoryCalls
      def amount: [A] (A) -> A
      def identifier: [A] (A) -> A
      def explicit: [A] (A) -> A
      def default: () -> String
      def missing: () -> nil
      def combined: () -> String
      def wrong_amount: () -> Integer
      def wrong_id: () -> String
      def wrong_default: () -> Integer
      def wrong_nil: () -> String
    end
  RBS
  File.write("#{root}/calls.rb", <<~RUBY)
    class FactoryCalls
      def amount(x) = Money.new(x).cents
      def identifier(x) = TypedId.new(x).value
      def explicit(x) = ShippingQuote.new(:parcel, x, express: true).carrier
      def default = ShippingQuote.new(:parcel).carrier
      def missing = ShippingQuote.new(:parcel, nil).carrier
      def combined = TypedId.new(Mail::Multibyte.clean(Rack.release)).value.upcase
      def wrong_amount = Money.new("text").cents
      def wrong_id = TypedId.new(1).value
      def wrong_default = ShippingQuote.new(:parcel, express: true).carrier
      def wrong_nil = ShippingQuote.new(:parcel, nil).carrier
    end
    Money.new
    TypedId.new(1, 2)
    ShippingQuote.new(:parcel, unknown: true)
  RUBY
  project = Sigfactory::Project.open(root)
  raise unless project.checked_files == ["calls.rb"]
  expected = (8..11).map { ["calls.rb", _1, "Ruby::MethodBodyTypeMismatch"] }
  expected.concat([[13, "Ruby::InsufficientPositionalArguments"], [14, "Ruby::UnexpectedPositionalArgument"],
                   [15, "Ruby::UnresolvedOverloading"]].map { |line, id| ["calls.rb", line, id] })
  results = project.diagnostics(untyped: true).map { |d, _| [d.path, d.line, d.id] }
  raise results.inspect unless results.sort == expected.sort

  puts "The type checker accepted six constructor reads and rejected all seven invalid calls or result uses."
end
