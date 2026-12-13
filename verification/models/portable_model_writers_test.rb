# frozen_string_literal: true

require "minitest/autorun"
require "prism"
require_relative "portable_model_writers"

class PortableModelWritersTest < Minitest::Test
  MODEL = { columns: [{ name: "label", type: "::String" }, { name: "tags", kind: :array }] }.freeze

  def scan(body, parent = "ApplicationRecord", base: true)
    klass = Prism.parse("class Entry < #{parent}\n#{body}\nend").value.statements.body.first
    PortableModelWriters.scan(klass, MODEL, { "label" => "::String" }, base)
  end

  def test_lists_the_writers_a_plain_body_makes
    fields, complete = scan(<<~RUBY)
      has_many :boxes
      has_many :comments, dependent: :destroy
      has_one :cover
      has_secure_password
      attr_accessor :skip
      validates :label, presence: true
      before_save :touch_label
      scope :recent, -> { order(:id) }
      def note=(value) = @note = value
    RUBY
    assert complete
    assert_equal %w[tags boxes box_ids comments comment_ids cover password password_confirmation password_challenge skip note],
      fields.keys
    assert fields.values.all?("untyped")
  end

  def test_an_include_or_an_unknown_macro_leaves_writers_unseen
    refute scan("include Taggable")[1]
    refute scan("has_one_attached :avatar")[1]
    refute scan("delegate :name=, to: :owner")[1]
    refute scan("has_many :aliases")[1]
  end

  def test_another_parent_or_a_busy_base_leaves_writers_unseen
    refute scan("", "Entry")[1]
    refute scan("", base: false)[1]
  end

  def test_singular_takes_only_the_plain_cases
    assert_equal ["box", "class", "issue", nil, nil], %w[boxes classes issues statuses news].map { PortableModelWriters.singular(_1) }
  end

  def test_quiet_base_allows_only_abstract_marks
    assert PortableModelWriters.quiet_base?({ "app/models/application_record.rb" => "class ApplicationRecord < ActiveRecord::Base\n  primary_abstract_class\nend" })
    refute PortableModelWriters.quiet_base?({ "app/models/application_record.rb" => "class ApplicationRecord < ActiveRecord::Base\n  include Stamped\nend" })
    assert PortableModelWriters.quiet_base?({})
  end
  def test_generated_lists_the_methods_the_macros_define
    klass = Prism.parse("class Entry < ApplicationRecord\n  belongs_to :repo, touch: true\n  has_many :boxes\n  attr_reader :seen\nend").value.statements.body.first
    assert_equal %w[repo repo= build_repo create_repo create_repo! reload_repo reset_repo repo_changed? repo_previously_changed?
      boxes boxes= box_ids box_ids= seen], PortableModelWriters.generated(klass)
  end
end
