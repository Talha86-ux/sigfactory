# frozen_string_literal: true

require "test_helper"

# The shop once it drops its RBS collection: sigfactory reads the core
# signatures, the standard libraries the Steepfile names, and the app's own
# files, and asks the booted app for every class of Rails its signatures
# name. The run boots a copy of the shop, so it skips until the fixture's
# bundle is installed; SIGFACTORY_FIXTURE=required turns the skip into a
# failure.
class NoCollectionTest < Minitest::Test
  COLLECTION = ["rbs_collection.yaml", "rbs_collection.lock.yaml", ".gem_rbs_collection"].freeze

  # The shop's own Steepfile checks the tests too. Without the collection
  # nothing declares the test case class they stand on, so this one leaves
  # them out until sigfactory asks the booted app for that class as well.
  STEEPFILE = <<~RUBY
    target :app do
      signature "sig"
      library "date", "json"
      check "app"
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
      end
    end
  RUBY

  COLUMNS = "(columns: id, customer_id, coupon_id, status, total, placed_at, note, created_at, updated_at)"
  ASSOCIATIONS = "(associations: customer, coupon, line_items)"

  # Each planted mistake comes back in the model's words, as it does with
  # the collection, and the right call on the last line passes.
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
  TEXT

  # What the shop's own code gets with the collection too: a method defined
  # in a scope's block, and a concern's private method.
  KNOWN = <<~TEXT
    app/models/concerns/labelled.rb:12:8: [warning] Method `::Labelled#label_prefix` is not declared in RBS
    app/models/order.rb:21:8: [warning] Method `::Order#newest_first` is not declared in RBS
    app/models/order.rb:21:23: [error] Type `::Order` does not have method `order`
  TEXT

  # Wrong errors that are left, each on right code: a method Active Support
  # adds to every class, which no signature declares, and a module the app
  # prepends to the singleton of a class of Rails. This list may only get
  # shorter.
  WRONG = <<~TEXT
    app/models/comment.rb:7:2: [error] Type `singleton(::Comment)` does not have method `delegate_missing_to`
    app/models/coupon.rb:9:2: [error] Type `singleton(::Coupon)` does not have method `thread_mattr_accessor`
    app/models/line_item.rb:10:2: [error] Type `singleton(::LineItem)` does not have method `delegate_missing_to`
    app/services/overrides/blank_errors_override.rb:7:4: [error] Type `(::Object & ::BlankErrors)` does not have method `new`
    app/services/overrides/support_note_override.rb:7:27: [error] Type `(::Object & ::SupportNote)` does not have method `message`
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
      Probe.write(dir, "sig/probe.rbs", "class Probe\n  def run: (Customer customer, Order order) -> untyped\nend\n")
      Probe.write(dir, "app/probe.rb", PROBE)
      status, out, err = Shop.sigfactory(dir, "check", "--no-baseline")
      lines = (MISTAKES + KNOWN + WRONG).lines.sort_by { |line| [line[/\A[^:]+/], line[/:(\d+):/, 1].to_i, line[/:\d+:(\d+):/, 1].to_i] }
      assert_equal [1, lines.join, "#{lines.size} diagnostics\n"], [status, out, err]

      order = File.read(File.join(dir, "sig/sigfactory/order.rbs"))
      refute_match(/ClassMethods\[|Relation::Methods|Arel::Nodes::t\b/, order)
      assert File.file?(File.join(dir, "sig/sigfactory/active_record/relation.rbs"))
    end
  end
end
