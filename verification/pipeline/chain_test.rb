# frozen_string_literal: true

# Exercise the static adapter on invented names without loading Rails.
require "minitest/autorun"
require_relative "../readers/schema"
require_relative "models"
require_relative "probes"
require_relative "chain"

class ChainTest < Minitest::Test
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
    Schema.scan({ "app/model.rb" => <<~RUBY }, schema)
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
      Pipeline::Chain.loaded_libraries(dir)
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

    assert_equal({ "Ruby::UnknownConstant" => 1, "Sigfactory::UntypedCall" => 2 }, Pipeline::Chain.measure(files, signature).fetch(:codes))
    assert_equal({}, Pipeline::Chain.measure(files, signature, %w[uri]).fetch(:codes))
    Pipeline::Chain.checking(files, signature, %w[uri]) { |_, dir| assert_includes File.read("#{dir}/Steepfile"), "  library \"uri\"\n" }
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
    sole = Pipeline::Chain.sole_includers(files, Set["Shelf", "Crate"])
    assert_equal({ "Labeled" => "Shelf" }, sole)
    text = Pipeline::Chain.concern_signature(files, "Labeled", true, Set["Naming"])
    assert_includes text, "module ::Labeled\n  extend ::ActiveSupport::Concern\n  include ::Naming\n"
    assert_includes text, "  def label: () ?{ (?) -> untyped } -> untyped\n"
    assert_includes text, "  private def tidy: () ?{ (?) -> untyped } -> untyped\n"
    assert_includes text, "module ::Labeled::ClassMethods\n  def labeled: () ?{ (?) -> untyped } -> untyped\nend\n"
    checked = Pipeline::Chain.included_blocks(files, sole.transform_values { "singleton(::#{_1})" })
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
    assert_equal Set["Labeled", "Tagged"], Pipeline::Chain.mixed_elsewhere(files)
    assert_empty Pipeline::Chain.sole_includers(files, Set["Shelf"], Pipeline::Chain.mixed_elsewhere(files))
    assert_equal({ "Labeled" => "Shelf", "Tagged" => "Shelf" }, Pipeline::Chain.sole_includers(files, Set["Shelf"]))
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
    shared = Pipeline::Chain.shared_includers(files, Set["Shelf", "Crate"])
    assert_equal({ "Labeled" => %w[Crate Shelf] }, shared)
    assert_empty Pipeline::Chain.shared_includers(files, Set["Shelf"])
    assert_includes Pipeline::Chain.concern_signature(files, "Labeled", true, Set[]), "  KINDS: untyped\n"
    checked = Pipeline::Chain.included_blocks(files, { "Labeled" => "singleton(::Crate) | singleton(::Shelf)" })
    assert_includes checked.fetch("app/models/concerns/labeled.rb"), "  included do # @type self: singleton(::Crate) | singleton(::Shelf)\n"
  end

  def test_the_render_puts_models_on_active_record_itself_where_the_app_has_no_application_record
    report = Schema.scan({ "app/model.rb" => "class Book < ActiveRecord::Base\nend\n" }, SCHEMA)
    text = Pipeline::Models.render(report)
    assert_includes text, "class ::Book < ::ActiveRecord::Base\n"
    refute_includes text, "ApplicationRecord"
    assert_equal "class ::Book < ::ActiveRecord::Base", Pipeline::Models.header(text, "::Book")
  end

  def test_the_render_declares_the_module_around_a_namespaced_model
    files = { "app/models/shop.rb" => "module Shop\nend\n", "app/models/shop/book.rb" => "class Shop::Book < ApplicationRecord\nend\n",
              "app/models/application_record.rb" => "class ApplicationRecord < ActiveRecord::Base\nend\n" }
    report = Schema.scan(files, SCHEMA, "Shop::Book" => "books")
    assert_includes Pipeline::Models.render(report), "module ::Shop\nend\nclass ::Shop::Book < ::ApplicationRecord\n"
  end

  def test_the_render_writes_a_reader_for_each_typed_column_alone
    text = Pipeline::Models.render(scan("belongs_to :shelf"))
    assert_includes text, "def title: () -> ::String?"
    refute_includes text, "def published_at:"
    refute_includes text, "def labels:"
  end

  def test_injection_preserves_non_ascii_source
    code = "test '雪' do\n  assert true\nend\n"
    result, n = Pipeline::Probes.inject(code)
    assert_equal 1, n
    assert_equal code.b, result.sub("nil.__sigfactory_probe__; ", "")
  end

  def test_injection_reaches_a_body_with_ensure
    code = "test 'x' do\n  assert true\nensure\n  cleanup\nend\n"
    result, n = Pipeline::Probes.inject(code)
    assert_equal 1, n
    assert_includes result, "nil.__sigfactory_probe__; assert true"
  end
end
