# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "sigfactory/reflect"

# What Reflect decides from where a class is defined, without a booted app.
class ReflectTest < Minitest::Test
  class Product; end
  class Item < Class.new(Class.new(Product)); end
  class CustomType
    def deserialize(value) = value
  end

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

  SENTINEL = BasicObject.new

  def test_answers_treats_a_basic_object_constant_as_missing
    asked = { "instance" => [], "singleton" => [], "constants" => [], "ancestors" => false }
    answers = Sigfactory::Reflect::Answers.new({ "ReflectTest::SENTINEL" => asked, "ReflectTest::SENTINEL::Nested" => asked }).read
    assert_equal({ "ReflectTest::SENTINEL" => "missing", "ReflectTest::SENTINEL::Nested" => "missing" }, answers.to_h { [_1[:name], _1[:kind]] })
  end

  def test_read_skips_anonymous_modules_and_uses_module_name_for_custom_name_methods
    reader = self.reader
    reader.define_singleton_method(:tops) { [Module.new, Lookup] }
    reader.define_singleton_method(:nested) { |_| [] }
    reader.define_singleton_method(:namespace) { |mod| { name: Sigfactory::Reflect::Namespaces::MODULE_NAME.bind_call(mod) } }
    assert_equal [{ name: "ReflectTest::Lookup" }], reader.read
    assert_nil reader.send(:library, Module.new)
  end

  # A module prepended to a class, as Reflect's own recorder is to Module,
  # that defines a method the class defines too, and one of its own.
  module Stamped
    def label = "#{super}!"

    def stamp = "stamped"
  end

  class Parcel
    prepend Stamped

    def label = "parcel"

    def weight = 1

    # Another name for a method Ruby wrote in C.
    alias_method :kind, :class
  end

  # A reader with no booted app behind it: no file is the app's.
  def reader
    reader = Sigfactory::Reflect::Namespaces.allocate
    reader.instance_variable_set(:@root, "/nowhere")
    reader.instance_variable_set(:@real, {})
    reader
  end

  # Ruby lists what a prepended module defines among the class's own
  # methods and answers with the module's definition. The class's own is
  # the one below it, and a method of the module alone is not the class's.
  # An alias of a method written in C has no file, as that method has
  # none, and is the class's own all the same.
  def test_a_method_under_a_prepended_module_and_an_alias_of_a_c_method_are_the_classes_own
    assert_equal %w[kind label weight], reader.send(:library_methods, Parcel).map { _1[:name] }
    assert_empty reader.send(:library_methods, Comparable)
  end

  # A class of Ruby's own has no file, a file Ruby ships, or line 0 of
  # the command that started Ruby. A class of a gem or of this test has a
  # file of its own, and so has every class under it, whatever defines
  # that one.
  def test_a_class_of_rubys_own_is_told_from_a_librarys
    reader = self.reader
    assert_equal [], %w[String Integer Kernel Comparable Process File::Stat Set DidYouMean::Correctable].reject { reader.send(:ruby?, _1) }
    assert_equal [], %w[ReflectTest::Product ReflectTest Minitest::Test Sigfactory::Reflect].select { reader.send(:ruby?, _1) }
    assert reader.send(:shipped?, "<internal:kernel>")
    assert reader.send(:shipped?, File.join(RbConfig::CONFIG.fetch("rubylibdir"), "tempfile.rb"))
    refute reader.send(:shipped?, __FILE__)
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

  # A file nothing requires defines a class the booted app does not hold.
  # A name written in it still means what Ruby would find once the file is
  # loaded: the class holds no constant yet, so the ones around it and the
  # top answer.
  def test_a_name_in_a_class_the_app_has_not_loaded_means_the_one_further_out
    reader = Sigfactory::Reflect::Namespaces.allocate
    assert_equal "ReflectTest::Shelf::Label", reader.resolve("Label", ["ReflectTest::Shelf::Unloaded::Deeper", "ReflectTest::Shelf::Unloaded", "ReflectTest::Shelf"])
    assert_equal "File::Stat", reader.resolve("File::Stat", ["ReflectTest::Unloaded"])
    assert_equal "ReflectTest::Shelf", reader.resolve("Shelf::BLANK", ["ReflectTest::Unloaded", "ReflectTest"])
    assert_nil reader.resolve("Missing", ["ReflectTest::Unloaded"])
  end

  def test_the_superclass_skips_anonymous_classes_and_stops_at_the_root
    asked = { "instance" => [], "singleton" => [], "constants" => [], "ancestors" => false }
    answers = Sigfactory::Reflect::Answers.new({ Item.name => asked, "BasicObject" => asked }).read
    assert_equal({ Item.name => Product.name, "BasicObject" => nil }, answers.to_h { [_1[:name], _1[:superclass]] })
  end

  # A type that reads what the database or the code hands it.
  class Plain
    def deserialize(value) = value
    def cast(value) = value
  end

  # A model as Reflect asks it about defaults: its types by column.
  class Stocked
    def self.attribute_types = %w[sku quantity note].to_h { [_1, Plain.new] }
  end

  COLUMN = Struct.new(:name, :null, :default)

  def defaulted?(model, name, default) = Sigfactory::Reflect.defaulted?(model, COLUMN.new(name, false, default))

  # A new record reads the default the schema writes down, until the
  # model gives the attribute a default of its own. That one counts when
  # it is a value: a lambda can answer nil, and nil is no value.
  def test_a_default_counts_when_a_new_record_reads_a_value_from_it
    model = Class.new(Stocked)
    refute defaulted?(model, "sku", nil)
    assert defaulted?(model, "quantity", "1")
    Sigfactory::Reflect::ATTRIBUTE_DEFAULTS[model] = { "sku" => "none", "quantity" => -> { 1 }, "note" => nil }
    assert defaulted?(model, "sku", nil)
    refute defaulted?(model, "quantity", "1")
    refute defaulted?(model, "note", "empty")
    assert defaulted?(Class.new(model), "sku", nil)
    refute Sigfactory::Reflect.defaulted?(model, Sigfactory::Reflect::Virtual.new(name: "sku", null: true))
  ensure
    Sigfactory::Reflect::ATTRIBUTE_DEFAULTS.delete(model)
  end

  # The recorder keeps a default only where the call gives one, nil too,
  # and hands Rails the call as it came.
  def test_the_default_of_an_attribute_call_is_kept_and_the_call_goes_on
    host = Class.new { def self.attribute(name, type = nil, **options, &block) = [name, type, options, block&.call] }
    host.singleton_class.prepend(Sigfactory::Reflect::AttributeRecorder)
    assert_equal [:sku, nil, {}, nil], host.attribute(:sku)
    assert_equal [:note, :string, { default: nil, limit: 5 }, 1], host.attribute(:note, :string, default: nil, limit: 5) { 1 }
    assert_equal [:size, :integer, { limit: 2 }, 2], host.attribute(:size, :integer, limit: 2) { 2 }
    assert_equal({ "note" => nil }, Sigfactory::Reflect::ATTRIBUTE_DEFAULTS[host])
  ensure
    Sigfactory::Reflect::ATTRIBUTE_DEFAULTS.delete(host)
  end

  def test_an_unknown_type_has_neither_a_declared_nor_a_builtin_mapping
    model = Class.new { define_singleton_method(:attribute_types) { { "quantity" => CustomType.new } } }
    column = COLUMN.new("quantity", false, nil)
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
