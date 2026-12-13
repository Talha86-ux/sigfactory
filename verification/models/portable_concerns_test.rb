# frozen_string_literal: true

require "minitest/autorun"
require_relative "portable_concerns"

class PortableConcernsTest < Minitest::Test
  SOURCE = <<~'RUBY'
    module Labelled
      extend ActiveSupport::Concern
      included do
        scope :by_latest, -> { order(id: :desc) }
      end
      class_methods do
        def prefix = model_name.human
      end
      def label = "#{self.class.prefix} #{id}"
    end
  RUBY

  def test_extracts_concern_contract
    row = PortableConcerns.contract(PortableSchema.parse(SOURCE).first)
    assert_equal({ scope: "by_latest", order: "id", direction: "desc", prefix: "prefix",
      instance: "label", reader: "id", line: 6 }, row)
  end

  def test_rejects_unsupported_macro_or_interpolation
    assert_nil PortableConcerns.contract(PortableSchema.parse(SOURCE.sub("id: :desc", "id: direction")).first)
    assert_nil PortableConcerns.contract(PortableSchema.parse(SOURCE.sub('#{id}', '#{id.to_s}')).first)
  end

  def test_every_literal_host_must_supply_the_reader
    row = PortableConcerns.contract(PortableSchema.parse(SOURCE).first)
    files = { "app/models/known.rb" => "class Known < ApplicationRecord; include(Labelled); end" }
    models = { "Known" => { pluck_types: { "id" => "::Integer?" }, order_columns: ["id"] } }
    groups = PortableSchema.model_nodes(files)
    assert_equal({ "Known" => "::Integer?" }, PortableConcerns.hosts(groups, models, "Labelled", row).fetch(:host_types))
    groups = PortableSchema.model_nodes(files.merge("app/models/unknown.rb" => "class Unknown; include ::Labelled; end"))
    assert_nil PortableConcerns.hosts(groups, models, "Labelled", row)
  end

  def test_inherited_query_requires_the_standard_discriminator
    source = <<~RUBY
      class ApplicationRecord < ActiveRecord::Base; end
      class Coupon < ApplicationRecord; end
      class GiftCoupon < Coupon; end
    RUBY
    installed = { inherited: { "GiftCoupon" => "Coupon" } }
    groups = PortableSchema.model_nodes("app/models/coupon.rb" => source)
    assert_equal({ "GiftCoupon" => "Coupon" },
      PortableConcerns.inherited_queries(groups, { "Coupon" => { sti_column: true } }, installed, true))
    assert_empty PortableConcerns.inherited_queries(groups, { "Coupon" => { sti_column: false } }, installed, true)
    changed = source.sub("ActiveRecord::Base; end", "ActiveRecord::Base; self.inheritance_column = :kind; end")
    custom_groups = PortableSchema.model_nodes("app/models/coupon.rb" => changed)
    assert_empty PortableConcerns.inherited_queries(custom_groups, { "Coupon" => { sti_column: true } }, installed, true)
  end
end
