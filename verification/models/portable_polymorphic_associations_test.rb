# frozen_string_literal: true

require "minitest/autorun"
require_relative "portable_polymorphic_associations"

class PortablePolymorphicAssociationsTest < Minitest::Test
  SCHEMA = <<~RUBY
    ActiveRecord::Schema.define do
      create_table "owners" do |t|
        t.string "name"
      end
      create_table "notes" do |t|
        t.integer "subject_id"
        t.string "subject_type"
      end
    end
  RUBY
  FILES = {
    "app/models/application_record.rb" => "class ApplicationRecord < ActiveRecord::Base; end",
    "app/models/owner.rb" => "class Owner < ApplicationRecord\n  has_many :notes, as: :subject\nend",
    "app/models/note.rb" => "class Note < ApplicationRecord\n  belongs_to :subject, polymorphic: true\nend"
  }.freeze

  def scan(key_type)
    models = PortableSchema.scan(FILES, SCHEMA).fetch(:models)
    owner = models.find { _1[:owner] == "Owner" }
    owner.fetch(:columns).find { _1[:name] == "id" }[:type] = key_type
    PortablePolymorphicAssociations.enrich(FILES, models, { "polymorphic" => true })
  end

  def test_an_inverse_does_not_close_the_set_of_readable_models
    direct, inverse = scan("::Integer?")
    assert_equal "::ActiveRecord::Base?", direct.fetch(:type)
    assert_equal %w[Note subject_id subject_type], inverse.values_at(:target, :foreign_key, :foreign_type)
  end

  def test_specialized_key_requires_evidence_of_encoding_for_an_inverse
    direct, inverse = scan("::Owner::Id?")
    assert_equal "::ActiveRecord::Base?", direct.fetch(:type)
    assert_nil inverse[:type]
    assert_equal "unverified polymorphic key conversion", inverse.fetch(:reason)
  end
end
