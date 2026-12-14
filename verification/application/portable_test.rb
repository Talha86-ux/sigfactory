# frozen_string_literal: true

# Exercise the static adapter on invented names without loading Rails.
require "minitest/autorun"
require_relative "../models/portable_schema"
require_relative "../testing/portable_tests"
require_relative "portable_probes"
require_relative "portable_certificates"
require_relative "portable"

class PortableTest < Minitest::Test
  SCHEMA = <<~RUBY
    ActiveRecord::Schema[8.1].define do
      create_table "books" do |t|
        t.string "title", null: false
        t.integer "shelf_id"
        t.datetime "published_at"
        t.string "labels", array: true
      end
      create_table "shelves" do |t|
        t.string "name"
      end
    end
  RUBY

  def scan(body, schema = SCHEMA)
    PortableSchema.scan({ "app/model.rb" => <<~RUBY }, schema)
      class ApplicationRecord < ActiveRecord::Base
      end
      class Book < ApplicationRecord
        #{body}
      end
      class Shelf < ApplicationRecord
        has_many :books
      end
    RUBY
  end

  def loaded_libraries(observation)
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "library_surface_observations.json"), JSON.generate(observation)) if observation
      Portable.loaded_libraries(dir)
    end
  end

  def test_a_loaded_file_names_the_standard_library_the_rbs_gem_ships_for_it
    libraries, report = loaded_libraries("features" => %w[json net/http paperclip rails uri uri/common])

    assert_equal %w[json net-http uri], libraries
    assert_equal libraries, report.fetch(:libraries)
    assert_equal 3, report.fetch(:assumptions).size
  end

  def test_no_library_is_named_without_the_list_of_loaded_files
    assert_equal [[], { unresolved: "no Rails surface conformance" }], loaded_libraries(nil)
    assert_equal [[], { unresolved: "version mismatch" }], loaded_libraries("unresolved" => "version mismatch", "features" => %w[uri])
    assert_equal [[], { unresolved: "the surface conformance lists no loaded files" }], loaded_libraries("classes" => {})
  end

  def test_a_loaded_library_types_a_constant_the_file_names_with_no_require
    files = { "app/card.rb" => "class Card\n  def host = URI.parse(\"https://example.test/\").host\nend\n" }
    signature = "class ::Card\n  def host: () -> ::String?\nend\n"

    assert_equal({ "Ruby::UnknownConstant" => 1, "Sigfactory::UntypedCall" => 2 }, Portable.measure(files, signature).fetch(:codes))
    assert_equal({}, Portable.measure(files, signature, %w[uri]).fetch(:codes))
    Portable.checking(files, signature, %w[uri]) { |_, dir| assert_includes File.read("#{dir}/Steepfile"), "  library \"uri\"\n" }
  end

  def test_a_concern_one_class_includes_reads_as_that_class
    files = {
      "app/models/shelf.rb" => "class Shelf < ApplicationRecord\n  include Labeled\nend\n",
      "app/models/concerns/labeled.rb" => <<~RUBY,
        module Labeled
          extend ActiveSupport::Concern
          include Naming

          included do
            before_save :tidy
          end

          class_methods do
            def labeled = all
          end

          def label = name
          private def tidy = nil
        end
      RUBY
      "app/models/concerns/naming.rb" => "module Naming\n  def name = 'x'\nend\n",
      "app/models/crate.rb" => "class Crate\n  include Naming\nend\n"
    }
    sole = Portable.sole_includers(files, Set["Shelf", "Crate"])
    assert_equal({ "Labeled" => "Shelf" }, sole)
    text = Portable.concern_signature(files, "Labeled", true, Set["Naming"])
    assert_includes text, "module ::Labeled\n  extend ::ActiveSupport::Concern\n  include ::Naming\n"
    assert_includes text, "  def label: () ?{ (?) -> untyped } -> untyped\n"
    assert_includes text, "  private def tidy: () ?{ (?) -> untyped } -> untyped\n"
    assert_includes text, "module ::Labeled::ClassMethods\n  def labeled: () ?{ (?) -> untyped } -> untyped\nend\n"
    checked = Portable.included_blocks(files, sole.transform_values { "singleton(::#{_1})" })
    assert_includes checked.fetch("app/models/concerns/labeled.rb"), "  included do # @type self: singleton(::Shelf)\n"
    assert_equal files.fetch("app/models/shelf.rb"), checked.fetch("app/models/shelf.rb")
  end

  def test_a_module_mixed_in_where_outline_does_not_see_gets_no_self
    files = {
      "app/models/shelf.rb" => "class Shelf < ApplicationRecord\n  include Labeled\n  include Tagged\nend\n",
      "app/models/concerns/labeled.rb" => "module Labeled\n  def label = 1\nend\n",
      "app/models/concerns/tagged.rb" => "module Tagged\n  def tag = 1\nend\n",
      "config/initializers/labels.rb" => "Crate.include Labeled\nCrate.class_eval do\n  include ::Tagged\nend\n"
    }
    assert_equal Set["Labeled", "Tagged"], Portable.mixed_elsewhere(files)
    assert_empty Portable.sole_includers(files, Set["Shelf"], Portable.mixed_elsewhere(files))
    assert_equal({ "Labeled" => "Shelf", "Tagged" => "Shelf" }, Portable.sole_includers(files, Set["Shelf"]))
  end

  def test_a_concern_several_classes_include_reads_as_their_union
    files = {
      "app/models/shelf.rb" => "class Shelf < ApplicationRecord\n  include Labeled\nend\n",
      "app/models/crate.rb" => "class Crate < ApplicationRecord\n  include Labeled\nend\n",
      "app/models/concerns/labeled.rb" => <<~RUBY
        module Labeled
          extend ActiveSupport::Concern
          KINDS = %w[ a b ]

          included do
            validates :label, inclusion: { in: KINDS }
          end
        end
      RUBY
    }
    shared = Portable.shared_includers(files, Set["Shelf", "Crate"])
    assert_equal({ "Labeled" => %w[Crate Shelf] }, shared)
    assert_empty Portable.shared_includers(files, Set["Shelf"])
    assert_includes Portable.concern_signature(files, "Labeled", true, Set[]), "  KINDS: untyped\n"
    checked = Portable.included_blocks(files, { "Labeled" => "singleton(::Crate) | singleton(::Shelf)" })
    assert_includes checked.fetch("app/models/concerns/labeled.rb"), "  included do # @type self: singleton(::Crate) | singleton(::Shelf)\n"
    shelf = Prism.parse(files.fetch("app/models/shelf.rb")).value.statements.body.first
    assert_equal ["validates :label, inclusion: { in: KINDS }"], PortableValidations.included_calls(files, "Shelf", shelf).map(&:slice)
  end

  def test_models_on_active_record_itself_where_the_app_has_no_application_record
    report = PortableSchema.scan({ "app/model.rb" => "class Book < ActiveRecord::Base\nend\n" }, SCHEMA)
    assert_equal ["Book"], report[:models].map { _1[:owner] }
    text = PortableSchema.render(report)
    assert_includes text, "class ::Book < ::ActiveRecord::Base\n"
    refute_includes text, "ApplicationRecord"
    assert_equal "class ::Book < ::ActiveRecord::Base", PortableSchema.header(text, "::Book")
  end

  def test_a_namespaced_model_needs_its_booted_table_and_a_module_around_it
    files = { "app/models/shop.rb" => "module Shop\nend\n", "app/models/shop/book.rb" => "class Shop::Book < ApplicationRecord\nend\n",
              "app/models/application_record.rb" => "class ApplicationRecord < ActiveRecord::Base\nend\n" }
    assert_empty PortableSchema.scan(files, SCHEMA)[:models]
    report = PortableSchema.scan(files, SCHEMA, "Shop::Book" => "books")
    assert_equal ["Shop::Book"], report[:models].map { _1[:owner] }
    assert_includes PortableSchema.render(report), "module ::Shop\nend\nclass ::Shop::Book < ::ApplicationRecord\n"
    refute PortableSchema.string_normalizer?(Prism.parse("normalizes :title, with: -> { it.strip }").value.statements.body.first)
  end

  def test_irregular_names_are_unresolved
    report = scan("belongs_to :shelf")
    assert_equal ["shelves"], report[:unmatched_tables]
    assert_equal 0, report.dig(:summary, :associations)
    text = PortableSchema.render(report)
    assert_includes text, "def title: () -> ::String?"
    refute_includes text, "def published_at:"
    refute_includes text, "def labels:"
  end

  def test_associations_need_both_models_and_keys
    schema = SCHEMA.sub("shelves", "shelfs")
    assert_equal 2, scan("belongs_to :shelf", schema).dig(:summary, :associations)
    assert_equal 0, scan("belongs_to :shelf", schema.sub("shelf_id", "other")).dig(:summary, :associations)
    assert_equal 1, scan("belongs_to :shelf, polymorphic: true", schema).dig(:summary, :associations)
  end

  def test_string_normalization
    expr = "normalizes :title, with: ->(x) { x.strip.downcase }"
    assert_includes PortableSchema.render(scan(expr)), "def title: () -> ::String?"
    [expr.sub("downcase", "size"), expr.sub("x.strip", "other.strip"),
     expr.sub("x.strip", "return 1; x.strip"), expr + "\nattribute :title, SomeType.new"].each do |unsafe|
      refute_includes PortableSchema.render(scan(unsafe)), "def title:"
    end
  end

  def test_custom_decoder_and_replacement
    ["attribute :title, SomeType.new", "def title = nil", "enum :title, { a: 1 }"].each do |body|
      refute_includes PortableSchema.render(scan(body)), "def title:"
    end
  end

  def test_assertion_chain_rejects_early_return
    rows = PortableTests.assertions(<<~RUBY)
      def assert_equal(a, b, msg = nil) = assert(a == b)
      def assert(a, msg = nil) = true
      def refute(a, msg = nil)
        return false if a
        assert(!a)
      end
    RUBY
    assert_equal %i[assert assert_equal], rows.keys
    assert_equal "assert", rows[:assert_equal][:via]
    assert_raises(RuntimeError) { PortableCertificates.chain("a", { "a" => { "via" => "a" } }) }
  end

  def test_injection_preserves_non_ascii_source
    code = "test '雪' do\n  assert true\nend\n"
    result, n = PortableProbes.inject(code)
    assert_equal 1, n
    assert_equal code.b, result.sub("nil.__sigfactory_probe__; ", "")
  end

  def test_injection_reaches_a_body_with_ensure
    code = "test 'x' do\n  assert true\nensure\n  cleanup\nend\n"
    result, n = PortableProbes.inject(code)
    assert_equal 1, n
    assert_includes result, "nil.__sigfactory_probe__; assert true"
  end
end
