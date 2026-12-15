# frozen_string_literal: true

# Holds the schema reader to what it reads of a made-up application: the
# models it finds and their base, the columns it types, the associations
# whose models and keys are both there, and the normalizers it can trust;
# and to what it leaves untyped: an irregular name, a column whose storage
# it does not know, and a column that a decoder of the model replaces.

require "minitest/autorun"
require "prism"
require_relative "schema"

class SchemaTest < Minitest::Test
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

  # The readers of a model that the scan typed, by name.
  def typed(report, owner = "Book")
    row = report[:models].find { _1[:owner] == owner }
    (row[:columns] + row[:associations]).filter_map { [_1[:name], _1[:type]] if _1[:type] }.to_h
  end

  def test_models_on_active_record_itself_where_the_app_has_no_application_record
    report = Schema.scan({ "app/model.rb" => "class Book < ActiveRecord::Base\nend\n" }, SCHEMA)
    assert_equal ["Book"], report[:models].map { _1[:owner] }
    assert_equal "ActiveRecord::Base", report[:base]
  end

  def test_a_namespaced_model_needs_its_booted_table
    files = { "app/models/shop.rb" => "module Shop\nend\n", "app/models/shop/book.rb" => "class Shop::Book < ApplicationRecord\nend\n",
              "app/models/application_record.rb" => "class ApplicationRecord < ActiveRecord::Base\nend\n" }
    assert_empty Schema.scan(files, SCHEMA)[:models]
    assert_equal ["Shop::Book"], Schema.scan(files, SCHEMA, "Shop::Book" => "books")[:models].map { _1[:owner] }
  end

  def test_irregular_names_are_unresolved
    report = scan("belongs_to :shelf")
    assert_equal ["shelves"], report[:unmatched_tables]
    assert_equal 0, report.dig(:summary, :associations)
    assert_equal "::String?", typed(report)["title"]
    refute typed(report).key?("published_at")
    refute typed(report).key?("labels")
  end

  def test_associations_need_both_models_and_keys
    schema = SCHEMA.sub("shelves", "shelfs")
    assert_equal 2, scan("belongs_to :shelf", schema).dig(:summary, :associations)
    assert_equal 0, scan("belongs_to :shelf", schema.sub("shelf_id", "other")).dig(:summary, :associations)
    assert_equal 1, scan("belongs_to :shelf, polymorphic: true", schema).dig(:summary, :associations)
  end

  def test_string_normalization
    expr = "normalizes :title, with: ->(x) { x.strip.downcase }"
    assert_equal "::String?", typed(scan(expr))["title"]
    [expr.sub("downcase", "size"), expr.sub("x.strip", "other.strip"),
     expr.sub("x.strip", "return 1; x.strip"), expr + "\nattribute :title, SomeType.new"].each do |unsafe|
      refute typed(scan(unsafe)).key?("title"), unsafe
    end
    refute Schema.string_normalizer?(Prism.parse("normalizes :title, with: -> { it.strip }").value.statements.body.first)
  end

  def test_custom_decoder_and_replacement
    ["attribute :title, SomeType.new", "def title = nil", "enum :title, { a: 1 }"].each do |body|
      refute typed(scan(body)).key?("title"), body
    end
  end
end
