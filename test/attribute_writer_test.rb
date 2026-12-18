# frozen_string_literal: true

# Only a live application writer can identify its argument with its
# result. These checks make no claim about a later read of the field.
require "test_helper"
require "sigfactory/reflect"
require "hegel"

class AttributeWriterTest < Minitest::Test
  include Hegel::Syntax::Methods

  def setup
    super
    @previous = ENV["SIGFACTORY_ATTRIBUTE_WRITER"]
    ENV["SIGFACTORY_ATTRIBUTE_WRITER"] = "1"
  end

  def teardown
    ENV["SIGFACTORY_ATTRIBUTE_WRITER"] = @previous
    super
  end

  def test_replacing_the_body_withdraws_the_fact
    Hegel.test(test_cases: 20, seed: 1522) do |tc|
      field = tc.draw(sampled_from(%i[parcel note item]))
      mode = tc.draw(sampled_from(%i[attr_writer attr_accessor]))
      visibility = tc.draw(sampled_from(%i[private protected public]))
      klass = Class.new
      klass.send(mode, field)
      name = :"#{field}="
      klass.send(visibility, name)
      fetch = -> { read(rows(klass).find { _1[:name] == name.to_s }) }
      assert fetch.call.attribute_writer
      klass.define_method(name) { |_value| nil }
      refute fetch.call.attribute_writer
    end
  end

  def test_boot_distinguishes_an_override_from_an_independent_writer
    Shop.require!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      File.open(File.join(dir, "app/models/order.rb"), "a") do |file|
        file.puts <<~RUBY_APP

          class Order
            attr_writer :parcel, :tracking
          end

          class TrackedOrder < Order
            def tracking=(value)
              nil
            end
          end
        RUBY_APP
      end
      File.write(File.join(dir, "app/models/parcel_box.rb"), <<~APP)
        class ParcelBox
          def parcel=(value)
            false
          end
        end
      APP
      results = [nil, "1", nil].map do |flag|
        ENV["SIGFACTORY_ATTRIBUTE_WRITER"] = flag
        status, out, err = Shop.sigfactory(dir, "rbs")
        assert_equal 0, status, [out, err].join
        text = File.read(File.join(dir, "sig/sigfactory/order.rbs"))
        other = File.read(File.join(dir, "sig/sigfactory/parcel_box.rbs"))
        refute_includes other, "def parcel=: [Value]"
        assert_includes text, "def tracking=: (untyped)"
        expected = flag ? "[Value] (Value) ?{ (?) -> untyped } -> Value" : "(untyped)"
        assert_includes text, "def parcel=: #{expected}"
        text
      end
      assert_equal results.first, results.last
    end
  end

  def rows(klass)
    reader = Sigfactory::Reflect::Namespaces.allocate
    reader.instance_variable_set(:@real, {})
    reader.instance_variable_set(:@files, Set[File.realpath(__FILE__)])
    reader.send(:defined_methods, [klass])
  end

  def read(row)
    Sigfactory::Facts::Reader.new(JSON.parse(JSON.generate(row)), "method").defined_method
  end

  def signature(method)
    facts = Shop.facts.with(namespaces: Shop.facts.namespaces.map do |ns|
      ns.name == "Order" ? ns.with(defined_methods: ns.defined_methods + [method]) : ns
    end)
    Sigfactory::Signatures.of(facts, Shop.declarations, Shop.outlines).fetch("order.rbs")
  end

  def test_conflicting_implementations_with_the_same_shape
    writer = read(rows(Class.new { attr_writer :parcel }).first)
    other = writer.with(attribute_writer: false)
    owner = Shop.facts.namespace("Order").with(defined_methods: [writer])
    conflict = owner.with(defined_methods: [other])
    [owner, conflict].permutation.each do |parts|
      refute Sigfactory::Signatures.combine(parts).defined_methods.first.attribute_writer
    end
    child = owner.with(name: "ParcelOrder", superclass: "Order", defined_methods: [other])
    facts = Shop.facts.with(namespaces: [owner, child])
    refute Sigfactory::Signatures::Writer.new(facts, Shop.declarations, [], []).sole_writer?("Order", "parcel=")
    assert_raises(Sigfactory::Facts::Invalid) { read(writer.to_json_value.merge(attribute_writer: "yes")) }
  end

  def test_only_rubys_attribute_writer_gets_the_input_back
    klass = Class.new do
      attr_accessor :parcel
      alias other= parcel=
      attr_writer :replaced
      def replaced=(value)
        nil
      end
      def pair=((a, b))
        a
      end
      define_method(:wrapped=) { |v| nil }
      class << self
        attr_writer :item
      end
    end
    found = rows(klass)
    assert_equal ["parcel="], found.select { _1[:attribute_writer] }.map { _1[:name] }
    refute rows(Struct.new(:item)).any? { _1[:attribute_writer] }
    object = klass.new
    assert_nil object.public_send(:parcel=, nil)
    [false, 0, Object.new].each do |value|
      assert_same value, object.public_send(:parcel=, value)
    end
    writer = read(found.find { _1[:name] == "parcel=" })
    assert_equal writer, read(writer.to_json_value)
    line = signature(writer).lines.find { _1.include?("def parcel=:") }
    assert_includes line, "[Value] (Value) ?{ (?) -> untyped } -> Value"
    RBS::Parser.parse_signature("class Order\n#{line}end")
    old = read(writer.to_json_value.except(:attribute_writer))
    refute old.to_json_value.key?(:attribute_writer)
    refute_includes signature(old), "def parcel=: [Value]"
    ENV.delete("SIGFACTORY_ATTRIBUTE_WRITER")
    assert_equal signature(old), signature(writer)
  end
end
