# frozen_string_literal: true

require "test_helper"

# The shop once it drops its RBS collection: sigfactory reads the core
# signatures, the standard libraries the booted app says it can call, and
# the app's own files, and asks the booted app for every class of Rails its
# signatures name. The run boots a copy of the shop, so it skips until the fixture's
# bundle is installed; SIGFACTORY_FIXTURE=required turns the skip into a
# failure.
class NoCollectionTest < Minitest::Test
  COLLECTION = ["rbs_collection.yaml", "rbs_collection.lock.yaml", ".gem_rbs_collection"].freeze

  # The shop's own Steepfile. It names no library: the collection named
  # the standard ones, such as Minitest, which the tests stand on.
  STEEPFILE = <<~RUBY
    target :app do
      signature "sig"
      check "app", "test"
    end
  RUBY

  PROBE = <<~RUBY
    class Probe
      def run(customer, order)
        Order.where(nte: "x")
        Order.where(customer_id: Order::Id[1])
        Order.includes(:line_itemz)
        customer.orders.maximum(:totl)
        Order.order(placd_at: :desc)
        LineItem.where(order: customer)
        Order.new(totl: 3)
        order.update!(status: 3)
        Order.pluck(:sku)
        Order.joins(:custmer)
        Order.find_by(placed_at: "yesterday")
        order.staus
        Order.where(note: "x").order(:placed_at).pluck(:total)
        [2.days.ago, Time.current, "PCL-1".blank?, 3.kilograms, Time.next_pickup]
      end

      def standard
        [JSON.parse("{}"), Dir.mktmpdir, BigDecimal("1"), Date.current, Logger.new($stdout)]
        JSON.prase("{}")
      end

      def library(number)
        shipment = Tracking::Shipment.find_by!(number: number)
        [shipment.carrier, shipment.scans.first&.place, shipment.delivered?, Tracking::Scan.where(shipment: shipment).pluck(:place)]
        shipment.carier
        Tracking::Scan.where(plce: "door")
        Tracking::Scan.includes(:shipmnt)
      end

      def blocks
        [%w[paid shipped].index_by(&:itself), Order.find_each(&:touch), Order.all.find_each(&:touch), Tracking::Shipment.find_each(&:delivered?)]
        [Tracking::Page.url_for({}), Tracking::Page.url_for([])]
        Tracking::Page.url_for(1, 2)
      end

      def relations(customer)
        [Order.where(note: "x").model_name, customer.orders.human_attribute_name(:note), Order.all.authenticate_by(note: "x"), customer.orders.count("distinct coupon_id"), Order.all.take, Order.where(note: "x").first(2)]
        Order.where(note: "x").model_nme
      end
    end
  RUBY

  COLUMNS = "(columns: id, customer_id, coupon_id, status, total, placed_at, note, created_at, updated_at)"
  ASSOCIATIONS = "(associations: customer, coupon, line_items)"

  # Each planted mistake comes back in the model's words, as it does with
  # the collection, and the right calls on the last two lines of run pass:
  # a query, and what Active Support and the shop's library add to Integer,
  # String, and Time, which the booted app reports. So do the calls into
  # the standard libraries: the booted app has loaded json, tmpdir, date,
  # and logger, its bundle holds bigdecimal, and RBS ships the signatures
  # of each, with what Active Support adds to Date beside them. The last
  # method reads the models of the shop's tracking library, which no
  # signature declares: the shop's database holds their tables, so each is
  # held to its columns and associations as the shop's own models are.
  # blocks hands a symbol with `&` to methods that Active Support and
  # Active Record wrote, and an empty hash and an empty array to a method of
  # the shop's library: no warning comes for either, and one argument too
  # many is still refused. relations calls class methods that every model
  # has from Active Record on a relation and on an association, which
  # hand them to the model, and then count with a column, take, and first
  # with a limit, which are Active Record's own and not the methods of
  # the same names that Enumerable has.
  MISTAKES = <<~TEXT
    app/probe.rb:3:16: [error] Order has no column nte. Did you mean note? #{COLUMNS}
    app/probe.rb:4:29: [error] Order.customer_id takes Customer::Id, Integer, or String, not Order::Id.
    app/probe.rb:5:19: [error] Order has no association line_itemz. Did you mean line_items? #{ASSOCIATIONS}
    app/probe.rb:6:28: [error] Order has no column totl. Did you mean total? #{COLUMNS}
    app/probe.rb:7:16: [error] Order has no column placd_at. Did you mean placed_at? #{COLUMNS}
    app/probe.rb:8:26: [error] LineItem.order takes Order, not Customer.
    app/probe.rb:9:14: [error] Order has no column totl. Did you mean total? #{COLUMNS}
    app/probe.rb:10:26: [error] Order.status takes "pending", "paid", "shipped", :pending, :paid, or :shipped, not Integer.
    app/probe.rb:11:16: [error] Order has no column sku. #{COLUMNS}
    app/probe.rb:12:16: [error] Order has no association custmer. Did you mean customer? #{ASSOCIATIONS}
    app/probe.rb:13:29: [error] Order.placed_at takes ActiveSupport::TimeWithZone or Time, not String.
    app/probe.rb:14:10: [error] Type `::Order` does not have method `staus`
    app/probe.rb:21:9: [error] Type `singleton(::JSON)` does not have method `prase`
    app/probe.rb:27:13: [error] Type `::Tracking::Shipment` does not have method `carier`
    app/probe.rb:28:25: [error] Tracking::Scan has no column plce. Did you mean place? (columns: id, shipment_id, place, scanned_at)
    app/probe.rb:29:28: [error] Tracking::Scan has no association shipmnt. Did you mean shipment? (associations: shipment)
    app/probe.rb:35:30: [error] Unexpected positional argument
    app/probe.rb:40:27: [error] Type `::Order::ActiveRecord_Relation` does not have method `model_nme`
  TEXT

  # What the shop's own code gets with the collection too: a method defined
  # in a scope's block, and a concern's private method.
  KNOWN = <<~TEXT
    app/models/concerns/labelled.rb:12:8: [warning] Method `::Labelled#label_prefix` is not declared in RBS
    app/models/order.rb:21:8: [warning] Method `::Order#newest_first` is not declared in RBS
    app/models/order.rb:21:23: [error] Type `::Order` does not have method `order`
  TEXT

  # A test of the shop's with two mistakes. Nothing but the helper names
  # the test case class, which the helper reopens, so the booted app is
  # asked for it: the test answers what Rails and the helper give it, and
  # its blocks run on the test.
  TEST = <<~RUBY
    require "test_helper"

    class ProbeTest < ActiveSupport::TestCase
      setup { @customer = regular("emi") }

      test "a customer has orders" do
        assert_equal 1, @customer.orders.count
        assert_difference -> { Order.count }, 1 do
          regulr
        end
        travel_too 1.day
      end
    end
  RUBY

  TEST_MISTAKES = <<~TEXT
    test/models/probe_test.rb:9:6: [error] Type `::ProbeTest` does not have method `regulr`
    test/models/probe_test.rb:11:4: [error] Type `::ProbeTest` does not have method `travel_too`
  TEXT

  # The copy starts with the facts and signatures the shop committed with
  # its collection, so the check also has to see that they no longer fit.
  # No diagnostic sits in a signature file: every name the signatures use
  # is declared by something the checker reads.
  def test_the_shop_without_its_collection_is_held_to_its_columns_and_associations
    Shop.require!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      COLLECTION.each { FileUtils.rm_f(File.join(dir, _1)) }
      Probe.write(dir, "Steepfile", STEEPFILE)
      Probe.write(dir, "sig/probe.rbs", "class Probe\n  def run: (Customer customer, Order order) -> untyped\n  def standard: () -> untyped\n  def library: (String number) -> untyped\n  def blocks: () -> untyped\n  def relations: (Customer customer) -> untyped\nend\n")
      Probe.write(dir, "app/probe.rb", PROBE)
      Probe.write(dir, "test/models/probe_test.rb", TEST)
      status, out, err = Shop.sigfactory(dir, "check", "--no-baseline")
      lines = (MISTAKES + KNOWN + TEST_MISTAKES).lines.sort_by { |line| [line[/\A[^:]+/], line[/:(\d+):/, 1].to_i, line[/:\d+:(\d+):/, 1].to_i] }
      assert_equal [1, lines.join, "#{lines.size} diagnostics\n"], [status, out, err]

      # The facts were read with those libraries declared, and name them,
      # so the next check needs no boot: it runs with no bin/rails.
      facts = Sigfactory::Facts.load(File.join(dir, Sigfactory::Workspace::FACTS))
      libraries = facts.libraries or flunk
      assert_equal %w[bigdecimal date json logger minitest tmpdir], libraries.read & %w[bigdecimal date json logger minitest tmpdir]
      assert_equal libraries.loaded, libraries.read
      assert_equal STEEPFILE, File.read(File.join(dir, "Steepfile"))
      FileUtils.rm(File.join(dir, "bin/rails"))
      assert_equal [1, lines.join, "#{lines.size} diagnostics\n"], Shop.sigfactory(dir, "check", "--no-baseline")

      order = File.read(File.join(dir, "sig/sigfactory/order.rbs"))
      refute_match(/ClassMethods\[|Relation::Methods|Arel::Nodes::t\b/, order)
      assert File.file?(File.join(dir, "sig/sigfactory/active_record/relation.rbs"))

      # A block of one argument is only for a method the library wrote.
      # An initializer of the shop's defines count_text on a class of
      # Active Model, and the checker holds that def to its signature, so
      # its block takes any arguments. full_messages is the library's own,
      # though a module the shop prepends defines it too.
      errors = facts.outside&.find { _1.namespace.name == "ActiveModel::Errors" } or flunk
      assert_equal ["count_text"], errors.app_methods.map(&:name)
      skeleton = File.read(File.join(dir, "sig/sigfactory/active_model/errors.rbs"))
      assert_includes skeleton, "  def count_text: () ?{ (?) -> untyped } -> untyped\n"
      assert_includes skeleton, "  def full_messages: () ?{ (untyped) -> untyped } -> untyped\n"
    end
  end

  # One class per kind the callback macros of Rails are called on. Every
  # line but the one that misspells a method is right code: Rails runs the
  # block and each lambda on an instance, where the private methods are.
  INSTANCE_RUN = {
    "app/controllers/application_controller.rb" => <<~RUBY,
      class ApplicationController < ActionController::Base
        protect_from_forgery with: :exception, unless: -> { api? }
        rate_limit to: 10, within: 60, by: -> { client }, with: -> { slow_down }
        content_security_policy(if: -> { api? }) { |policy| policy.default_src(client) }
        before_action :sign_in, only: :show, unless: -> { api? }
        before_action { sign_in }
        prepend_before_action -> { sign_in }, if: :api?
        around_action ->(controller, action) { action.call if client }
        after_action { sign_inn }
        rescue_from(ActiveRecord::RecordNotFound) { slow_down }

        private

        def api? = request.format.json?
        def client = request.remote_ip
        def sign_in = nil
        def slow_down = head(:too_many_requests)
      end
    RUBY
    "app/models/timed_coupon.rb" => <<~RUBY,
      class TimedCoupon < Coupon
        before_create { self.code = fresh_code }
        before_save :stamp, if: -> { code.blank? }, unless: :expired?
        before_validation -> { self.code ||= fresh_code }, on: :create
        after_create_commit -> { self.class.sweep }
        after_commit { stamp }
        after_destroy { stmp }
        validates :code, presence: true, if: -> { new_record? || expired? }
        validates_presence_of :percent, unless: -> { expired? }
        validate { stamp if expired? }

        def self.sweep = nil
        def expired? = expires_on.nil?

        private

        def fresh_code = "TIMED"
        def stamp = nil
      end
    RUBY
    "app/jobs/sweep_job.rb" => <<~RUBY,
      class SweepJob < ActiveJob::Base
        before_perform { note }
        around_perform ->(job, block) { block.call if note }
        after_enqueue :note, if: -> { note }
        after_perform { nte }
        rescue_from(StandardError) { note }

        def perform = nil

        private

        def note = nil
      end
    RUBY
    "app/channels/stock_channel.rb" => <<~RUBY,
      class StockChannel < ApplicationCable::Channel
        before_subscribe { greet }
        after_subscribe :greet, unless: -> { greet }
        before_unsubscribe { gret }

        private

        def greet = nil
      end
    RUBY
    "app/mailers/notice_mailer.rb" => <<~RUBY
      class NoticeMailer < ActionMailer::Base
        before_action { stamp }
        before_deliver -> { stamp }
        after_deliver { stmp }

        private

        def stamp = nil
      end
    RUBY
  }.freeze

  MISSPELLED = <<~TEXT
    app/channels/stock_channel.rb:4:23: [error] Type `::StockChannel` does not have method `gret`
    app/controllers/application_controller.rb:9:17: [error] Type `::ApplicationController` does not have method `sign_inn`
    app/jobs/sweep_job.rb:5:18: [error] Type `::SweepJob` does not have method `nte`
    app/mailers/notice_mailer.rb:4:18: [error] Type `::NoticeMailer` does not have method `stmp`
    app/models/timed_coupon.rb:7:18: [error] Type `::TimedCoupon` does not have method `stmp`
  TEXT

  # With no collection, the booted app reports each callback macro on the
  # class or module of Rails that defines it, and its signature gives the
  # block and the lambdas the instance as their self. The shop loads no
  # controller of its own, so the copy also loads Action Controller, and
  # keeps the mailer's helpers out of the controller's views, where the
  # mailer's own methods are not.
  def test_a_block_that_rails_runs_on_an_instance_is_checked_on_the_instance
    Shop.require!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      COLLECTION.each { FileUtils.rm_f(File.join(dir, _1)) }
      Probe.write(dir, "Steepfile", STEEPFILE)
      application = File.read(File.join(dir, "config/application.rb"))
      application = application.sub(%(require "action_cable/engine"\n)) { "#{_1}require \"action_controller/railtie\"\n" }
                               .sub("    config.eager_load = false\n") { "#{_1}    config.action_controller.include_all_helpers = false\n" }
      Probe.write(dir, "config/application.rb", application)
      INSTANCE_RUN.each { |path, ruby| Probe.write(dir, path, ruby) }
      status, out, err = Shop.sigfactory(dir, "check", "--no-baseline")
      lines = (MISSPELLED + KNOWN).lines.sort_by { |line| [line[/\A[^:]+/], line[/:(\d+):/, 1].to_i, line[/:\d+:(\d+):/, 1].to_i] }
      assert_equal [1, lines.join, "#{lines.size} diagnostics\n"], [status, out, err]
    end
  end

  # A file that reopens the helpers module of Rails to add a class to it,
  # as an app does under lib/ or in an override, and a helper that calls
  # the view helpers of Rails.
  REOPENED = {
    "app/services/overrides/amount_tag_override.rb" => <<~RUBY,
      module ActionView::Helpers
        class AmountTag
          def to_s = "amount"
        end
      end
    RUBY
    "app/helpers/money_helper.rb" => <<~RUBY
      module MoneyHelper
        def amount(cents) = format("%d cents", cents)

        def badge(cents) = content_tag(:b, number_with_delimiter(cents))

        def bdge(cents) = contnt_tag(:b, cents)
      end
    RUBY
  }.freeze

  VIEW = "(::Object & ::ActionView::Base & ::MoneyHelper::_View & ::MoneyHelper)"

  MISSPELLED_HELPERS = <<~TEXT
    app/helpers/money_helper.rb:6:20: [error] Type `#{VIEW}` does not have method `contnt_tag`
  TEXT

  # With no collection, the booted app reports the helpers module of Rails
  # with every module it includes. The file that reopens it adds to that,
  # so a helper still answers the view helpers.
  def test_a_module_of_rails_that_the_app_reopens_keeps_its_helpers
    Shop.require!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      COLLECTION.each { FileUtils.rm_f(File.join(dir, _1)) }
      Probe.write(dir, "Steepfile", STEEPFILE)
      REOPENED.each { |path, ruby| Probe.write(dir, path, ruby) }
      status, out, err = Shop.sigfactory(dir, "check", "--no-baseline")
      lines = (MISSPELLED_HELPERS + KNOWN).lines.sort_by { |line| [line[/\A[^:]+/], line[/:(\d+):/, 1].to_i, line[/:\d+:(\d+):/, 1].to_i] }
      assert_equal [1, lines.join, "#{lines.size} diagnostics\n"], [status, out, err]
    end
  end
end
