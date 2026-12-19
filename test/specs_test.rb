# frozen_string_literal: true

require_relative "test_helper"
require "sigfactory/implements"

# The example groups of an RSpec file. RSpec makes a class for each
# `describe` or `context` block, a subclass of the group around it, and
# runs the block on it; an example's, a hook's, and a `let`'s block runs on
# an instance of it. Outline gives each group a class of its own, with the
# defs and the memoized helpers of its block, and Implements says on the
# block's line that the block is that class's.
class SpecsTest < Minitest::Test
  PATH = "spec/models/order_spec.rb"

  SPEC = <<~RUBY
    RSpec.describe Order do
      let(:price) { 3 }
      subject(:order) { Order.new }
      # A constant written here is the place's, not the group's.

      def doubled(number) = number * 2

      it("reads a let on one line") { price.succ }

      it "reads a let and a def" do
        expect(doubled(price)).to eq(6)
      end

      describe "nested" do
        let!(:total) { price + 1 }

        it "reads the lets of both groups" do
          expect(total + price).to eq(7)
        end
      end

      context("on one line") { let(:hidden) { 1 } }
    end
  RUBY

  def group(line) = Sigfactory::Specs.name(PATH, line)

  def test_a_directory_and_a_word_keep_separate_groups
    paths = %w[spec/models/gift/order_spec.rb spec/models/gift_order_spec.rb]
    names = paths.map { |path| Sigfactory::Outline.of(SPEC, path: path).last.name }
    assert_equal 2, names.uniq.size
    assert_equal paths.map { Sigfactory::Specs.name(_1, 14) }, names
  end

  # A group gets a class named by the file and its line, a subclass of the
  # group around it or of RSpec's. Its lets and defs are its methods. A
  # constant in its block is the place's, not the group's, and a group
  # whose block opens where no note can go gets no class.
  def test_each_group_is_a_class_with_its_lets_and_defs
    found = Sigfactory::Outline.of(SPEC, path: PATH).to_h { [_1.name, _1] }
    assert_equal ["Sigfactory", "Sigfactory::Specs", group(1), group(14)], found.keys
    assert_equal "::RSpec::Core::ExampleGroup", found.fetch(group(1)).superclass&.path
    assert_equal "::#{group(1)}", found.fetch(group(14)).superclass&.path
    assert_equal %w[doubled order price subject], found.fetch(group(1)).defined_methods.map(&:name)
    assert_equal %w[total], found.fetch(group(14)).defined_methods.map(&:name)
    assert_empty Sigfactory::Outline.of("describe Order do\n  LIMIT = 3\nend\n", path: PATH).flat_map(&:constants)
    assert_empty Sigfactory::Outline.of(SPEC).select { _1.name.start_with?("Sigfactory") }
  end

  def test_the_block_of_each_group_with_a_class_is_noted_as_that_class
    text = Sigfactory::Implements.annotate(SPEC, ->(_) { true }, ->(_) {}, ->(_) {}, PATH)
    assert_equal "RSpec.describe Order do # @implements ::#{group(1)}\n", text.lines[0]
    assert_equal "  describe \"nested\" do # @implements ::#{group(14)}\n", text.lines[13]
    assert_equal SPEC.lines.size, text.lines.size
    assert_equal 2, text.scan("@implements").size
  end

  # The shop has no RSpec in its bundle, so its own signatures stand in for
  # the two names the groups need. Every call of a let, a def, and the
  # matchers passes, on one line or in a `do` block, in the group and in
  # the nested one; the one missing name is still refused.
  def test_the_checker_reads_the_groups_on_the_shop
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      File.write(File.join(dir, "Steepfile"), File.read(File.join(dir, "Steepfile")).sub(/^(  check .*)$/) { "#{$1}, \"spec\"" })
      FileUtils.mkdir_p(File.join(dir, "spec/models"))
      File.write(File.join(dir, PATH), SPEC.sub("eq(7)", "eq(7)\n      no_such_helper"))
      File.write(File.join(dir, "sig/rspec.rbs"), <<~RBS)
        module RSpec
          def self.describe: (*untyped) ?{ () -> untyped } -> untyped
          module Core
            class ExampleGroup
              def expect: (untyped) -> untyped
              def eq: (untyped) -> untyped
            end
          end
        end
      RBS
      _, out, err = Shop.sigfactory(dir, "check", "--no-baseline")
      lines = out.lines.grep(%r{\Aspec/})
      assert_equal 1, lines.size, [out, err].join("\n---\n")
      assert_match(/\Aspec\/models\/order_spec\.rb:19:.*no_such_helper/, lines.first)
    end
  end

  # A module that `config.include` names alone, in `RSpec.configure`,
  # reaches every group: a helper of it passes in an example. One chosen
  # by metadata reaches none, and a call of its helper is still refused.
  def test_a_configured_module_reaches_every_group
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      File.write(File.join(dir, "Steepfile"), File.read(File.join(dir, "Steepfile")).sub(/^(  check .*)$/) { "#{$1}, \"spec\"" })
      FileUtils.mkdir_p(File.join(dir, "spec/models"))
      FileUtils.mkdir_p(File.join(dir, "spec/support"))
      File.write(File.join(dir, "spec/support/helpers.rb"), <<~RUBY)
        module OrderHelpers
          def placed_order = Order.new
        end

        module FeatureHelpers
          def sign_in_as(name) = name
        end

        RSpec.configure do |config|
          config.include OrderHelpers
          config.include FeatureHelpers, type: :feature
        end
      RUBY
      File.write(File.join(dir, PATH), <<~RUBY)
        RSpec.describe Order do
          it "reads a configured helper" do
            placed_order
          end

          describe "nested" do
            it "reads it in a nested group" do
              placed_order
              sign_in_as("ann")
            end
          end
        end
      RUBY
      File.write(File.join(dir, "sig/rspec.rbs"), <<~RBS)
        module RSpec
          def self.describe: (*untyped) ?{ () -> untyped } -> untyped
          def self.configure: () { (untyped) -> untyped } -> untyped
          module Core
            class ExampleGroup
            end
          end
        end
      RBS
      _, out, err = Shop.sigfactory(dir, "check", "--no-baseline")
      lines = out.lines.grep(%r{\Aspec/})
      assert_equal 1, lines.size, [out, err].join("\n---\n")
      assert_match(/\Aspec\/models\/order_spec\.rb:9:.*sign_in_as/, lines.first)
    end
  end

  # `config.include X, type: :request` reads the module where a group's
  # call gives that type as a literal symbol, and in the groups in it,
  # whose classes are subclasses of it. A group with another type, or no
  # type in its call, does not reach it, and nor does a module chosen by
  # more metadata than the type.
  def test_a_module_chosen_by_type_reaches_the_groups_of_that_type
    program = Prism.parse(<<~RUBY).value
      RSpec.configure do |config|
        config.include Shop::Helpers
        config.include Shop::Sessions, type: :request
        config.include Shop::Browsers, type: :feature, js: true
        config.include Shop::Others, type: "request"
      end
    RUBY
    assert_equal [Sigfactory::Specs::Included.new(path: "Shop::Helpers", type: nil), Sigfactory::Specs::Included.new(path: "Shop::Sessions", type: "request")],
                 Sigfactory::Specs.included(program)
    groups = Sigfactory::Specs.groups(Prism.parse(<<~RUBY).value, PATH)
      describe "orders", type: :request do
        describe "nested" do
        end
      end

      RSpec.describe Order, :type => :model do
      end

      describe "plain" do
      end
    RUBY
    assert_equal [["request", 1], [nil, 2], ["model", 6], [nil, 9]], groups.map { [_1.type, _1.line] }

    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      File.write(File.join(dir, "Steepfile"), File.read(File.join(dir, "Steepfile")).sub(/^(  check .*)$/) { "#{$1}, \"spec\"" })
      FileUtils.mkdir_p(File.join(dir, "spec/models"))
      FileUtils.mkdir_p(File.join(dir, "spec/support"))
      File.write(File.join(dir, "spec/support/helpers.rb"), <<~RUBY)
        module SessionHelpers
          def sign_in_as(name) = name
        end

        RSpec.configure do |config|
          config.include SessionHelpers, type: :request
        end
      RUBY
      File.write(File.join(dir, PATH), <<~RUBY)
        RSpec.describe Order, type: :request do
          it "reads the helper of its type" do
            sign_in_as("ann")
          end

          describe "nested" do
            it("reads it in a nested group") { sign_in_as("bo") }
          end
        end

        RSpec.describe Order, type: :model do
          it("does not read it") { sign_in_as("cy") }
        end
      RUBY
      File.write(File.join(dir, "sig/rspec.rbs"), <<~RBS)
        module RSpec
          def self.describe: (*untyped) ?{ () -> untyped } -> untyped
          def self.configure: () { (untyped) -> untyped } -> untyped
          module Core
            class ExampleGroup
            end
          end
        end
      RBS
      _, out, err = Shop.sigfactory(dir, "check", "--no-baseline")
      lines = out.lines.grep(%r{\Aspec/})
      assert_equal 1, lines.size, [out, err].join("\n---\n")
      assert_match(/\Aspec\/models\/order_spec\.rb:12:.*sign_in_as/, lines.first)

      # Derived metadata can change a group's type, so the module is then
      # read nowhere.
      File.write(File.join(dir, "spec/support/derived.rb"), <<~RUBY)
        RSpec.configure do |config|
          config.define_derived_metadata(file_path: %r{/spec/models/}) { |metadata| metadata[:type] = :model }
        end
      RUBY
      _, out, err = Shop.sigfactory(dir, "check", "--no-baseline")
      lines = out.lines.grep(%r{\Aspec/models/})
      assert_equal [3, 7, 12], lines.map { _1[/:(\d+):/, 1].to_i }, [out, err].join("\n---\n")
    end
  end
  # The names of RSpec's dynamic matchers a text calls with no receiver.
  def test_the_matchers_are_the_be_and_have_names_called_bare
    text = "expect(order).to be_paid\nexpect(order).to have_parts(2)\nexpect(order.be_kind).to be_an_order\nbe_\nhave = 1\n"
    assert_equal %w[be_an_order be_paid have_parts], Sigfactory::Outline.matchers(text)
    assert_empty Sigfactory::Outline.matchers("expect(order).to eq(1)\n")
  end

  # A name is kept where no method holds it and some method holds the
  # predicate it calls: <x>? or <x>s? for be_, has_<x>? for have_.
  def test_a_matcher_is_kept_where_its_predicate_is_known
    known = %w[paid? items? has_parts? be_ready ready?].method(:include?).to_proc
    names = %w[be_paid be_an_item have_parts be_ready be_shiped have_none eq]
    assert_equal %w[be_an_item be_paid have_parts], Sigfactory::Specs.predicate_matchers(names, known).map { _1.fetch("accessor") }
  end
  # Each memoized helper's method returns what its block gives, where the
  # block is read as the method: one that leaves early, calls super, reads
  # a local of the group's body, or writes a local again in a block is not,
  # and neither is Capybara's given or a helper a later def replaces.
  def test_each_memoized_helper_with_the_reason_its_block_is_not_read
    text = <<~RUBY
      RSpec.describe Order do
        limit = 3
        let(:price) { 3 }
        subject(:order) { Order.new }
        let(:early) { return 1 }
        let(:called) { super() }
        let(:outer) { limit }
        let(:again) do
          last = nil
          [1].each { |n| last = n }
          last
        end
        let(:inner) { [1].map { |n| n + 1 } }
        given(:capybara) { 1 }
        let(:replaced) { 1 }
        def replaced = 2
      end
    RUBY
    found = Sigfactory::Outline.lets(text, path: PATH).map { |owner, name, line, why| [owner == "::#{group(1)}", name, line, why] }
    assert_equal [
      [true, "price", 3, nil], [true, "subject", 4, nil], [true, "order", 4, nil],
      [true, "early", 5, "the block leaves early at line 5"], [true, "called", 6, "the block calls super or yields at line 6"],
      [true, "outer", 7, "the block reads or writes `limit` of the group's body at line 7"],
      [true, "again", 8, "the block writes `last` again where the checker does not follow"],
      [true, "inner", 13, nil], [true, "capybara", 14, "given is no memoized helper of rspec-core"]
    ], found
  end
  # A let's block calls the example's other methods, which a group inside
  # it may answer first, so what may define a name there that the text
  # does not settle leaves the lets of every group around it unread.
  def test_memoized_helpers_of_a_group_that_something_may_open
    text = <<~RUBY
      RSpec.describe Order do
        let(:x) { 1 }
        let(:y) { x }
        include Helpers
        context "shared" do
          let(:z) { 1 }
          include_context "strings"
        end
        context "mixed" do
          let(:w) { 1 }
          include Strings
        end
        context "tagged", :js do
          let(:v) { 1 }
        end
      end
      RSpec.describe Customer do
        let(:x) { 1 }
        prepend Strings
        it { send(:x) }
      end
      RSpec.describe Shop do
        let(:x) { 1 }
        it_behaves_like "named" do
          let(:x) { "b" }
        end
        before { self.class.send(name) }
      end
      RSpec.describe Line do
        let(:x) { 1 }
        extend Helpers
        before { send(:x) }
        it { expect([x]).to include(1) }
        context "plain" do
          let(:u) { 1 }
        end
      end
    RUBY
    found = Sigfactory::Outline.lets(text, path: PATH).map { |_, name, line, why| [name, line, why] }
    dynamic = "the file calls `extend` at line 31, which may add a let or change a method of a group"
    assert_equal([["x", 2], ["y", 3], ["z", 6], ["w", 10], ["v", 14], ["x", 18], ["x", 23], ["x", 30], ["u", 35]].map { _1 + [dynamic] }, found)

    # Who else may add a let: a module extended in a group's arguments, or
    # a let called on the class from an example.
    {
      "RSpec.describe Order do\n  let(:x) { 1 }\n  describe \"in\", extend(Lets) do\n  end\nend\n" => "`extend` at line 3",
      "RSpec.describe Order do\n  let(:x) { 1 }\n  it { self.class.let(:x) { 2 } }\nend\n" => "a `let` that is not a statement of a group's body at line 3",
      "RSpec.describe Order do\n  let(:x) { 1 }\n  it { send(name, :x) }\nend\n" => "`send` at line 3",
      "RSpec.describe Order do\n  let(:x) { 1 }\n  it { self.class.method(:let).call(:x) { 2 } }\nend\n" => "`method` at line 3"
    }.each do |source, call|
      reasons = Sigfactory::Outline.lets(source, path: PATH).map { _1[3] }
      assert_equal ["the file calls #{call}, which may add a let or change a method of a group"], reasons, source
    end

    # What reaches the memo a let reads, or hands the example to other
    # code that may stub it.
    {
      "RSpec.describe Order do\n  let(:x) { 1 }\n  before { __memoized.fetch_or_store(:x) { 2 } }\nend\n" =>
        "the file calls `__memoized` at line 3, which reaches the memoized values",
      "RSpec.describe Order do\n  let(:x) { 1 }\n  before { @__memoized = nil }\nend\n" =>
        "the file reads or writes @__memoized at line 3, which may hold a memoized value",
      "RSpec.describe Order do\n  let(:x) { 1 }\n  before { allow(self).to receive(:x) }\nend\n" =>
        "the file hands the example to `to` at line 3, which may change what it answers"
    }.each do |source, reason|
      assert_equal [reason], Sigfactory::Outline.lets(source, path: PATH).map { _1[3] }, source
    end

    unread = ->(call, line) { "`#{call}`, which sigfactory does not read in a group, at line #{line} may define a name of the example again" }
    loops = <<~RUBY
      RSpec.describe Order do
        let(:x) { 1 }
        before(:each) { x }
        around { |example| example.run }
        describe "later"
        %w[a b].each do |name|
          it { expect([x]).to include(1) }
        end
        it { subject.send(:total) }
      end
      RSpec.describe Customer do
        let(:x) { 1 }
        before(:all) { 1 }
      end
      RSpec.describe Shop do
        let(:x) { 1 }
        context "tagged", :js do
          let(:y) { 1 }
        end
      end
    RUBY
    found = Sigfactory::Outline.lets(loops, path: PATH).map { |_, name, line, why| [name, line, why] }
    tagged = "a group inside it takes metadata at line 17, which may mix modules into that group"
    assert_equal [["x", 2, nil], ["x", 12, unread.("before", 13)], ["x", 16, tagged], ["y", 18, nil]], found
    # A hook of the configuration runs in every example of every file.
    helper = "spec/spec_helper.rb"
    {
      "RSpec.configure do |config|\n  config.before { __memoized.fetch_or_store(:x) { 2 } }\nend\n" =>
        "#{helper} calls __memoized at line 2, which reaches the memoized values",
      "RSpec.configure do |config|\n  config.before { allow(self).to receive(:x) }\nend\n" =>
        "#{helper} holds the example as a value at line 2, which any code may then change",
      # The example reaches a stub through a value as well (J22, J23).
      "RSpec.configure do |config|\n  config.before { me = self; allow(me).to receive(:x) }\nend\n" =>
        "#{helper} holds the example as a value at line 2, which any code may then change",
      "RSpec.configure do |config|\n  config.before { allow(itself).to receive(:x) }\nend\n" =>
        "#{helper} holds the example as a value at line 2, which any code may then change",
      "RSpec.configure do |config|\n  config.before { allow(send(:itself)).to receive(:x) }\nend\n" =>
        "#{helper} holds the example as a value at line 2, which any code may then change",
      "RSpec.configure do |config|\n  config.before { method(:x).receiver.then { allow(_1).to receive(:x) } }\nend\n" =>
        "#{helper} holds the example as a value at line 2, which any code may then change",
      "describe Item do\n  let(:me) { self }\nend\n" =>
        "#{helper} holds the example as a value at line 2, which any code may then change",
      "RSpec.configure do |config|\n  config.before { instance_variable_set(name, nil) }\nend\n" =>
        "#{helper} calls instance_variable_set at line 2, which reaches the memoized values"
    }.each do |source, reason|
      assert_equal reason, Sigfactory::Outline.adds_lets(source, path: helper), source
    end
    assert_nil Sigfactory::Outline.adds_lets("RSpec.configure do |config|\n  config.after { Cache.instance_variable_set(:@value, nil) }\nend\n", path: helper)
    # self as the receiver of a call reads the example and hands it nowhere.
    assert_nil Sigfactory::Outline.adds_lets("RSpec.configure do |config|\n  config.before { self.class.name; send(:reset) }\nend\n", path: helper)
    refute Sigfactory::Outline.prepends_to_groups?("RSpec.configure { |config| config.include Helpers }")
    assert Sigfactory::Outline.prepends_to_groups?("RSpec.configure { |config| config.prepend Helpers }")
  end
end
