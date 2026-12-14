# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "sigfactory/reflect"

# What Reflect decides from where a class is defined, without a booted app.
class ReflectTest < Minitest::Test
  class Product; end
  class Item < Class.new(Class.new(Product)); end
  class CustomType; end

  # A library module whose own `name` is not Module's, as REXML::Functions
  # has for the XPath function of that name: it takes an argument and
  # raises outside a query.
  module Lookup
    def self.name(node) = node.fetch(:name)
  end

  class Catalog
    include Lookup
    include Comparable
  end

  def test_a_module_with_a_name_method_of_its_own_is_read_by_the_name_ruby_gave_it
    assert Sigfactory::Reflect.public_constant?(Lookup)
    reader = Sigfactory::Reflect::Namespaces.allocate
    assert_equal ["Comparable", "ReflectTest::Lookup"], reader.send(:direct, Catalog.ancestors - Object.ancestors - [Catalog]).sort
  end

  # A library can keep any object in a constant: a proxy that descends
  # from BasicObject answers neither is_a? nor name.
  module Shelf
    BLANK = BasicObject.new
    ALIAS = Product
    class Label; end
  end

  def test_a_constant_is_told_from_a_class_without_asking_the_value
    reader = Sigfactory::Reflect::Namespaces.allocate
    assert_nil reader.send(:named, Shelf::BLANK, "ReflectTest::Shelf::BLANK")
    assert_nil reader.send(:named, Shelf::ALIAS, "ReflectTest::Shelf::ALIAS")
    assert_same Shelf::Label, reader.send(:named, Shelf::Label, "ReflectTest::Shelf::Label")
    assert_same Lookup, reader.send(:named, Lookup, "ReflectTest::Lookup")
  end

  def test_the_superclass_skips_anonymous_classes_and_stops_at_the_root
    asked = { "instance" => [], "singleton" => [], "constants" => [], "ancestors" => false }
    answers = Sigfactory::Reflect::Answers.new({ Item.name => asked, "BasicObject" => asked }).read
    assert_equal({ Item.name => Product.name, "BasicObject" => nil }, answers.to_h { [_1[:name], _1[:superclass]] })
  end

  def test_an_unknown_type_has_neither_a_declared_nor_a_builtin_mapping
    model = Struct.new(:attribute_types).new({ "quantity" => CustomType.new })
    column = Struct.new(:name, :null).new("quantity", false)
    left = []
    field = Sigfactory::Reflect.attribute(model, column, [], left)
    assert_nil field[:reads]
    assert_nil field[:writes]
    assert_equal "ReflectTest::CustomType is a type sigfactory does not know", field[:untyped]
    assert_equal [field[:untyped]], left.map { _1[:reason] }
  end

  # Rails defines the reader of a through association whose through: names
  # no association, and reading it raises, so its target stays untyped. The
  # foreign key is never asked for: it raises on such an association too.
  def test_a_through_association_that_names_no_association_is_untyped
    reflection = Object.new
    def reflection.name = :tag
    def reflection.macro = :has_one
    def reflection.options = { through: :tagings }
    def reflection.through_reflection? = true
    def reflection.through_reflection = nil
    def reflection.collection? = false
    def reflection.scope = nil
    def reflection.extensions = []
    def reflection.foreign_key = raise(NoMethodError, "undefined method 'klass' for nil")
    def reflection.klass = raise(NoMethodError, "undefined method 'klass' for nil")
    left = []
    field = Sigfactory::Reflect.association(Product, reflection, [Product], left)
    assert_nil field[:model]
    assert_equal [], field[:foreign_key]
    assert_equal ["it goes through tagings, which ReflectTest::Product does not define, so Rails raises when it is read"],
      left.map { _1[:reason] }
  end

  # The types of a model's attributes are RBS text. Each class one names
  # is asked about once, whether a column or an attribute with no column
  # names it, and a type that names none, such as untyped, adds nothing.
  def test_the_classes_the_attribute_types_name_are_asked_about
    models = [{ attributes: [{ reads: "::ActiveSupport::TimeWithZone?", writes: "::ActiveSupport::TimeWithZone | ::Time | nil" }, { reads: nil, writes: nil }],
                virtual_attributes: [{ reads: "::Array[::Shelf::Label]", writes: "untyped" }] },
              { attributes: [{ reads: "::Time?", writes: "bool" }], virtual_attributes: [] }]
    assert_equal %w[ActiveSupport::TimeWithZone Array Shelf::Label Time], Sigfactory::Reflect.value_classes(models)
  end

  # A model in lib/ that extends a library's namespace is the app's; one
  # under vendor/ is a gem's.
  def test_a_model_anywhere_under_the_root_but_vendor_is_the_apps
    Dir.mktmpdir do |dir|
      root = File.realpath(dir)
      { "lib/rails_ext" => "ReflectTestLibModel", "vendor/gems/kit" => "ReflectTestVendorModel" }.each do |folder, name|
        FileUtils.mkdir_p(File.join(root, folder))
        path = File.join(root, folder, "model.rb")
        File.write(path, "class #{name}; end\n")
        load path
      end
      assert Sigfactory::Reflect.own?(ReflectTestLibModel, root)
      refute Sigfactory::Reflect.own?(ReflectTestVendorModel, root)
    ensure
      Object.send(:remove_const, :ReflectTestLibModel) if defined?(ReflectTestLibModel)
      Object.send(:remove_const, :ReflectTestVendorModel) if defined?(ReflectTestVendorModel)
    end
  end
end
