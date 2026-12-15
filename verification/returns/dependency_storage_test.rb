# frozen_string_literal: true

require "minitest/autorun"
require_relative "dependency_storage"
require_relative "dependency_storage_certificates"
require_relative "../pipeline/chain"

class DependencyStorageTest < Minitest::Test
  SOURCE = <<~RUBY
    module Freight
      class Label
        attr_reader :code
        def initialize(locale, code)
          @locale = locale
          @code = code
        end
      end
    end
  RUBY

  def find(source)
    DependencyStorage.find(Prism.parse(source).value, "lib/freight/label.rb", source)
  end

  def test_lexical_storage_and_qualified_reopening
    candidates, counts = find(SOURCE + "\nclass ::Freight::Label\nend\n")
    first = candidates.fetch(0)
    assert_equal "Freight::Label", first[:owner]
    assert_equal 1, first[:slot]
    assert_equal 2, counts.fetch("Freight::Label")
    assert_equal Digest::SHA256.hexdigest(SOURCE + "\nclass ::Freight::Label\nend\n"), first[:sha256]
  end

  def test_two_readers_share_one_slot_and_preserve_the_other
    source = SOURCE.sub("attr_reader :code", "attr_reader :code, :locale\nattr_reader :label")
                   .sub("@code = code", "@code = code\n@label = code")
    row = find(source).first.fetch(0)
    names = row.fetch(:readers).map { [_1[:reader], _1[:slot]] }
    assert_equal [["code", 1], ["locale", 0], ["label", 1]], names
    data = JSON.parse(JSON.generate(row))
    signature = DependencyStorage.multi_signature(data)
    assert_includes signature, "attr_reader code: T1"
    assert_includes signature, "attr_reader label: T1"
    assert_includes signature, "attr_reader locale: T0"
    declaration = RBS::Parser.parse_signature(signature).last.first
    assert_equal [[2, 1, 1], [2, 0, 0], [2, 1, 1]], DependencyStorageCertificates.multi_slots(data, declaration)
    changed = signature.sub("attr_reader code: T1", "attr_reader code: T0")
    bad = RBS::Parser.parse_signature(changed).last.first
    assert_equal [2, 1, 0], DependencyStorageCertificates.multi_slots(data, bad).first
  end

  def test_explicit_method_and_auxiliary_literal_assignment
    source = SOURCE.sub("attr_reader :code", "def ticket_code; return @code; end")
                   .sub("@locale = locale", "@locale = []")
    row = find(source).first.fetch(0)
    reader = row.fetch(:readers).fetch(0)
    assert_equal ["ticket_code", "@code", 1, true], reader.values_at(:reader, :field, :slot, :direct)
    data = JSON.parse(JSON.generate(row))
    rbs = DependencyStorage.multi_signature(data)
    assert_includes rbs, "class ::Freight::Label[T0]"
    assert_includes rbs, "def ticket_code: () -> T0"
    declaration = RBS::Parser.parse_signature(rbs).last.first
    assert_equal [[2, 1, 1]], DependencyStorageCertificates.multi_slots(data, declaration)
    assert_empty find(source.sub("@code = code", "@code = nil")).first
    assert_empty find(source.sub("@locale = []", "@locale = compute")).first
    assert_empty find(source.sub("def ticket_code", "private\ndef ticket_code")).first
  end

  def test_explicit_reader_on_a_real_object_and_in_steep
    source = SOURCE.sub("attr_reader :code", "def ticket_code = @code").sub("@locale = locale", "@locale = nil")
    fact = find(source).first.fetch(0)
    signature = "module ::Freight\nend\n" + DependencyStorage.multi_signature(JSON.parse(JSON.generate(fact)))
    namespace = Module.new
    namespace.module_eval(source)
    klass = namespace.const_get(:Freight).const_get(:Label)
    marker = Object.new
    assert_same marker, klass.new(:plain, marker).ticket_code

    probe = <<~RUBY
      class Probe
        def read = Freight::Label.new(:plain, 42).ticket_code
        def wrong = Freight::Label.new(:plain, 42).ticket_code
      end
    RUBY
    types = "class Probe\n  def read: () -> Integer\n  def wrong: () -> String\nend\n"
    failures = Pipeline::Chain.measure({ "app/probe.rb" => probe }, signature + types)[:diagnostics]
    assert_equal [[3, "Ruby::MethodBodyTypeMismatch"]], failures.map { _1.values_at(:line, :id) }
  end

  def test_declines_attribute_writes_and_custom_constructors
    assert_empty find(SOURCE.sub("attr_reader", "attr_accessor")).first
    assert_empty find(SOURCE.sub("attr_reader :code", "attr_reader :code\ndef self.new(*args) = super")).first
    assert_empty find(SOURCE.sub("attr_reader :code", "attr_reader :code\ndef reset; @code = nil; end")).first
    assert_empty find(SOURCE.sub("class Label", "class Label < Struct")).first
  end
end
