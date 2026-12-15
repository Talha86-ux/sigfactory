# frozen_string_literal: true

require "test_helper"

# A model that a library defines. Where a signature declares it as a plain
# class, as the Rails signatures do ActiveStorage::Attachment, sigfactory
# writes it the signature of an app model, less what that signature
# declares. Where no signature declares it, as with the two models of the
# shop tracking library, it gets the same signature around the methods the
# library defines on it, which are written untyped. Either way the database
# of the app holds its table. The test that boots a copy of the shop skips
# until the bundle of the fixture is installed; SIGFACTORY_FIXTURE=required
# turns the skip into a failure.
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

  # The record comes from `find_by!`, which sigfactory types for a model
  # with or without a collection.
  def test_a_library_model_answers_its_query_methods_and_columns
    ruby = <<~RUBY
      class Probe
        def run
          coupon = Vault::Coupon.find_by!(percent: 10)
          coupon.redeem
          coupon.percent
          coupon.percnt
          Vault::Coupon.wher(percent: 10)
        end
      end
    RUBY
    [false, true].each do |collection|
      shop = Probe.shop(collection)
      coupon = shop.models.find { _1.name == "Coupon" }
      library = coupon.with(name: "Vault::Coupon", path: "vault/lib/vault/coupon.rb")
      facts = shop.with(models: [*shop.models, library].sort_by(&:name))
      assert_equal [
        "app/probe.rb:6:11: [error] Type `::Vault::Coupon` does not have method `percnt`",
        "app/probe.rb:7:18: [error] Type `singleton(::Vault::Coupon)` does not have method `wher`"
      ], Probe.check(ruby, rbs: LIBRARY, facts: facts, collection: collection).map(&:to_s)
    end
  end

  PROBE = <<~RUBY
    class Probe
      def run(number)
        shipment = Tracking::Shipment.find_by!(number: number)
        [shipment.carrier, shipment.scans.first&.place, shipment.delivered?, Tracking::Scan.where(shipment: shipment).pluck(:place)]
        shipment.carier
        Tracking::Scan.where(plce: "door")
        Tracking::Scan.includes(:shipmnt)
        Tracking::Scan.where(shipment: Order.new)
      end
    end
  RUBY

  MISTAKES = <<~TEXT
    app/probe.rb:5:13: [error] Type `::Tracking::Shipment` does not have method `carier`
    app/probe.rb:6:25: [error] Tracking::Scan has no column plce. Did you mean place? (columns: id, shipment_id, place, scanned_at)
    app/probe.rb:7:28: [error] Tracking::Scan has no association shipmnt. Did you mean shipment? (associations: shipment)
    app/probe.rb:8:35: [error] Tracking::Scan.shipment takes Tracking::Shipment, not Order.
  TEXT

  # The right calls on the first two lines of run pass, and each mistake
  # after them comes back in the model's words.
  def test_a_librarys_model_is_held_to_its_columns_and_associations
    Shop.require!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      Probe.write(dir, "sig/probe.rbs", "class Probe\n  def run: (String number) -> untyped\nend\n")
      Probe.write(dir, "app/probe.rb", PROBE)
      _, out, = Shop.sigfactory(dir, "check", "--no-baseline")
      assert_equal MISTAKES, out.lines.grep(/\Aapp\/probe\.rb/).join
    end
  end

  # The facts name the library's models after the shop's own, each with the
  # file of the library that defines it, and the abstract class between
  # them and Active Record is no model.
  def test_the_facts_hold_the_librarys_models_with_tables
    shipment = Shop.facts.model("Tracking::Shipment") or flunk
    assert_equal ["tracking_shipments", %w[id number carrier], %w[scans]], [shipment.table, shipment.attributes.map(&:name), shipment.associations.map(&:name)]
    assert_nil Shop.facts.model("Tracking::Record")
    assert_equal %w[Tracking::Record Tracking::Scan Tracking::Shipment], (Shop.facts.outside || []).map { _1.namespace.name }.grep(/\ATracking::(Record|Scan|Shipment)\z/)
  end

  # The model's signature stands around the skeleton of the class: the
  # superclass and the method the library wrote come from the booted app,
  # and the columns and the association from the table.
  def test_the_signature_is_a_models_around_what_the_library_defines
    written = Sigfactory::Signatures.of(Shop.facts, Shop.declarations, Shop.outlines).fetch("tracking/shipment.rbs")
    assert_includes written, "class ::Tracking::Shipment < ::Tracking::Record\n"
    assert_includes written, "  %a{pure} def carrier: () -> ::String?\n"
    assert_includes written, "  def scans: () -> ::Tracking::Scan::ActiveRecord_Associations_CollectionProxy\n"
    assert_includes written, "  def delivered?: () ?{ (untyped) -> untyped } -> untyped\n"
    assert_equal 1, written.scan("def delivered?:").size
  end
end
