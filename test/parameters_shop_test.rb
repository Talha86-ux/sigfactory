# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# With types from bodies on, the rounds also type the parameters of the
# app's own private methods and initialize from every call that reaches
# them, and leave a parameter untyped, with the reason, where a call may
# reach the method without the checker saying so. The classes here are
# invented; the shop boots with them. The test passes with each checker.
class ParametersShopTest < Minitest::Test
  TALLY = <<~RUBY
    class Tally
      def initialize(base, step = 1)
        @base = base
        @step = step
      end

      def total = scaled(@base, 2)

      def maybe = scaled(nil, 3)

      def counted = counted_by(1)

      def loose(value) = padded(value)

      def bare = defaulted

      private

      def scaled(value, by) = by

      def counted_by(count) = count

      def padded(value) = value

      def defaulted(width = 2) = width

      def unused(value) = value
    end
  RUBY

  STARTER = <<~RUBY
    class TallyStart
      def self.first = Tally.new(3, 2)

      def self.second = Tally.new(4, 5)
    end
  RUBY

  HOPPER = <<~RUBY
    class Hopper
      HOOKS = [:hooked].freeze

      def go(name) = send(name)

      def a = hop(1)

      def b = hooked(1)

      private

      def hop(value) = value

      def hooked(value) = value
    end
  RUBY

  FAULT = <<~RUBY
    class Fault < StandardError
      def initialize(detail)
        super(detail.to_s)
      end
    end
  RUBY

SIGNATURES = <<~RBS
  class Tally
    def initialize: (untyped base, ?untyped step) -> void
    def total: () -> untyped
    def maybe: () -> untyped
    def counted: () -> untyped
    def loose: (untyped value) -> untyped
    def bare: () -> untyped
    private def scaled: (untyped value, untyped by) -> untyped
    private def counted_by: (untyped count) -> untyped
    private def padded: (untyped value) -> untyped
    private def defaulted: (?untyped width) -> untyped
    private def unused: (untyped value) -> untyped
  end

  class TallyStart
    def self.first: () -> untyped
    def self.second: () -> untyped
  end
RBS

  def line_of(text, name) = text.lines.find { _1.match?(/\A\s*(private )?def #{Regexp.escape(name)}: /) }.to_s.strip

  def test_the_rounds_type_parameters_from_every_call
    Shop.require!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      Probe.write(dir, "app/models/tally.rb", TALLY)
      Probe.write(dir, "app/models/tally_start.rb", STARTER)
      Probe.write(dir, "app/models/hopper.rb", HOPPER)
      Probe.write(dir, "app/models/fault.rb", FAULT)
      File.write(File.join(dir, Sigfactory::Init::CONFIG), "\nSigfactory.types_from_bodies = true\n", mode: "a")

      status, out, err = Shop.sigfactory(dir, "rbs")
      assert_equal 0, status, err
      # initialize's base settles in the first round, @base in the second,
      # and scaled's value in the third; the fourth changes nothing.
      assert_includes out, "and 6 parameters from their calls, in 4 rounds"

      tally = File.read(File.join(dir, "sig/sigfactory/tally.rbs"))
      assert_equal "def initialize: (::Integer base, ?::Integer step) ?{ (?) -> untyped } -> void", line_of(tally, "initialize")
      assert_equal "private def scaled: (::Integer | nil value, ::Integer by) ?{ (?) -> untyped } -> ::Integer", line_of(tally, "scaled")
      assert_equal "private def counted_by: (::Integer count) ?{ (?) -> untyped } -> ::Integer", line_of(tally, "counted_by")
      %w[padded defaulted unused].each { assert_match(/\(\??untyped \w+\)/, line_of(tally, _1)) }
      assert_includes tally, "  @base: ::Integer\n"
      hopper = File.read(File.join(dir, "sig/sigfactory/hopper.rbs"))
      %w[hop hooked].each { assert_match(/\(untyped value\)/, line_of(hopper, _1)) }
      assert_match(/\(untyped detail\)/, line_of(File.read(File.join(dir, "sig/sigfactory/fault.rbs")), "initialize"))

      kept = JSON.parse(File.read(File.join(dir, Sigfactory::Workspace::RESULTS))).fetch("parameters")
      assert_includes kept, { "owner" => "::Tally", "method" => "counted_by", "parameter" => "count", "type" => "::Integer", "reason" => nil }

      status, out, err = Shop.sigfactory(dir, "untyped")
      assert_equal 0, status, err
      left = "so sigfactory leaves its parameters untyped"
      [
        "Fault parameter detail of method initialize: Fault inherits from StandardError, whose code may build it, #{left}",
        "Hopper parameter value of method hooked: :hooked at app/models/hopper.rb:2 names it, and something may call it by that name, #{left}",
        "Hopper parameter value of method hop: a call at app/models/hopper.rb:4 names the method it calls at run time, #{left}",
        "Tally parameter width of method defaulted: the call at app/models/tally.rb:15 leaves it to its default, so sigfactory leaves it untyped",
        "Tally parameter value of method padded: the value passed at app/models/tally.rb:13 is untyped, so sigfactory leaves it untyped",
        "Tally parameter value of method unused: no call the checker read reaches it, #{left}"
      ].each { assert_includes out, _1 }
    end
  end

  # Steep and scarp answer the same calls: what each reached and the type
  # of each argument.
  def test_steep_and_scarp_answer_the_same_calls
    skip "scarp is not available" unless Sigfactory::ScarpProject.executable?

    Dir.mktmpdir do |dir|
      Shop.copy(dir)
      File.write(File.join(dir, "app/models/tally.rb"), TALLY)
      File.write(File.join(dir, "app/models/tally_start.rb"), STARTER)
      File.write(File.join(dir, "sig/tally.rbs"), SIGNATURES)
      libraries = Shop.facts.libraries&.loaded || []
      steep = Sigfactory::Project.new(dir).tap { _1.reading(libraries) }.calls(["app/models/tally.rb", "app/models/tally_start.rb"])
      scarp = Sigfactory::ScarpProject.new(dir).tap { _1.reading(libraries) }.calls(["app/models/tally.rb", "app/models/tally_start.rb"])
      assert_equal steep, scarp
      assert_includes steep, Sigfactory::Parameters::Call.new(
        path: "app/models/tally_start.rb", line: 2, name: "new", kind: "typed", receiver: "const", receiver_type: "singleton(::Tally)",
        reached: ["::Tally.new"], arguments: [["int", "::Integer"], ["int", "::Integer"]], keywords: {}, spread: nil
      )
      assert_includes steep, Sigfactory::Parameters::Call.new(
        path: "app/models/tally.rb", line: 9, name: "scaled", kind: "typed", receiver: nil, receiver_type: nil,
        reached: ["::Tally#scaled"], arguments: [["nil", "nil"], ["int", "::Integer"]], keywords: {}, spread: nil
      )
    end
  end
end
