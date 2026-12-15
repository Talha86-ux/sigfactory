# frozen_string_literal: true

require "minitest/autorun"
require "prism"
require_relative "renamable"

class RenamableTest < Minitest::Test
  def defs(text)
    visitor = Renamable::Defs.new("app/models/parcel.rb")
    Prism.parse(text).value.accept(visitor)
    visitor.found.map(&:target)
  end

  def test_each_def_gets_the_owner_rbs_gives_it
    text = <<~RUBY
      module Shipping
        class Parcel
          def weight = 1
          def self.heaviest = nil
          class << self
            def lightest = nil
          end
          included do
            def hidden = nil
          end
          class_methods do
            def bulk = nil
          end
        end
      end
      class Shipping::Crate
        def open = nil
      end
      def loose = nil
    RUBY
    assert_equal ["::Shipping::Parcel#weight", "::Shipping::Parcel.heaviest", "::Shipping::Parcel.lightest",
                  "::Shipping::Parcel.bulk", "::Shipping::Crate#open"], defs(text)
  end

  def test_a_reason_without_its_names_groups_with_others
    assert_equal "the receiver is untyped, so the call may reach _",
                 Renamable.shape("the receiver is untyped, so the call may reach ::Parcel#weight")
    assert_equal %(a literal "_" spells the name), Renamable.shape(%(a literal "weight" spells the name))
    assert_equal "_(:_) names the method by a literal", Renamable.shape("respond_to?(:weight) names the method by a literal")
    assert_equal "the type checker could not resolve the call (_) on _",
                 Renamable.shape("the type checker could not resolve the call (no_method) on (::Parcel | nil)")
  end
end
