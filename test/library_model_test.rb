# frozen_string_literal: true

require "test_helper"

# Plain Steep on a model a library defines and declares, as Active Storage
# does ActiveStorage::Attachment: sigfactory writes it the signature of an
# app's model, less what the library's signature declares, so its query
# methods and the columns of its table are found.
class LibraryModelTest < Minitest::Test
  LIBRARY = <<~RBS
    class Probe
      def run: () -> untyped
    end

    module Vault
    end

    class Vault::Coupon < ActiveRecord::Base
      def redeem: () -> bool
    end
  RBS

  def test_a_library_model_answers_its_query_methods_and_columns
    coupon = Shop.facts.models.find { _1.name == "Coupon" }
    library = coupon.with(name: "Vault::Coupon", path: "vault/lib/vault/coupon.rb")
    facts = Shop.facts.with(models: [*Shop.facts.models, library].sort_by(&:name))
    found = Probe.check(<<~RUBY, rbs: LIBRARY, facts: facts).map(&:to_s)
      class Probe
        def run
          coupon = Vault::Coupon.where(percent: 10).first or return
          coupon.redeem
          coupon.percent
          coupon.percnt
          Vault::Coupon.wher(percent: 10)
        end
      end
    RUBY
    assert_equal [
      "app/probe.rb:6:11: [error] Type `::Vault::Coupon` does not have method `percnt`",
      "app/probe.rb:7:18: [error] Type `singleton(::Vault::Coupon)` does not have method `wher`"
    ], found
  end
end
