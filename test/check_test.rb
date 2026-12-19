# frozen_string_literal: true

require "test_helper"

# Plain Steep on the signatures of the shop's committed facts: calls that
# are right pass, and each planted mistake comes back once, in the model's
# words. The Rails signatures are the stand-in, so this needs no app.
class CheckTest < Minitest::Test
  PROBE_RBS = <<~RBS
    class Probe
      def run: (Customer customer, Order order) -> untyped
    end
  RBS

  # A missing row is nil. With a count the array can be empty, but its
  # elements are always records, even after a scope or an association.
  def test_finders_follow_the_model_across_query_receivers
    code = <<~RUBY
      class Probe
        def run(customer, order)
          Order.first&.note
          Order.where(note: nil).last&.note
          customer.orders.take&.note
          Order.take(1).each { _1.note }
          Order.placed.first(2).each { _1.note }
          customer.orders.last(3).each { _1.note }
          Order.first.note
          Order.where(note: nil).take.note
          customer.orders.last.note
          Order.take(1).note
          Order.placed.first(2).note
          customer.orders.last(3).note
          Order.first!.note
          Order.placed.last!.note
          customer.orders.take!.note
          Order.where(note: nil).or(Order.placed).order(:id).first!.note
          Order.first!(2)
          Order.placed.last!(1)
          customer.orders.take!(3)
          Order.placed.or(Customer.where(id: 1))
        end
      end
    RUBY
    [false, true].each do |collection|
      found = Probe.check(code, rbs: PROBE_RBS, collection: collection)
      assert_equal (9..14).to_a + (19..22).to_a, found.map(&:line).sort, found.map(&:to_s).join("\n")
    end
  end

  # An empty relation still checks columns, even after another none.
  def test_none_keeps_the_model_for_later_queries
    code = <<~RUBY
      class Probe
        def run(customer, order)
          Order.none.select(:id).where(status: "paid")
          Order.placed.none.none.select(:id)
          customer.orders.none.where(id: 1)
          Order.none.select(:idd)
          Order.placed.none.where(idd: 1)
          customer.orders.none.select(:idd)
          Order.none(1)
        end
      end
    RUBY
    [false, true].each do |collection|
      found = Probe.check(code, rbs: PROBE_RBS, collection: collection)
      assert_equal [6, 7, 8, 9], found.map(&:line).sort, found.map(&:to_s).join("\n")
    end
  end

  # find_signed gives the model's record or nil on the model, a relation,
  # and an association, and takes a signed id with its purpose.
  def test_find_signed_gives_a_record_or_nil_on_each_query_receiver
    code = <<~RUBY
      class Probe
        def run(customer, token)
          Order.find_signed(token)&.note
          Order.placed.find_signed(token, purpose: :share)&.note
          customer.orders.find_signed(token)&.note
          Order.find_signed(token).note
          Order.placed.find_signed(token, purpose: :share).nte
        end
      end
    RUBY
    [false, true].each do |collection|
      found = Probe.check(code, rbs: PROBE_RBS, collection: collection)
      assert_equal [6, 7], found.map(&:line).sort, found.map(&:to_s).join("\n")
    end
  end

  # An attribute with no column reads and assigns as its type says, but a
  # query that names it fails in the database, so no condition takes it.
  def test_an_attribute_with_no_column_is_read_and_assigned_but_never_queried
    found = Probe.check(<<~RUBY, rbs: PROBE_RBS).map(&:to_s)
      class Probe
        def run(customer, order)
          order.gift_wrap = true
          Order.new(gift_wrap: false, total: 1).gift_wrap_changed?
          order.gift_wrap = "yes"
          Order.where(gift_wrap: true)
        end
      end
    RUBY
    assert_equal [
      "app/probe.rb:5:22: [error] Cannot pass a value of type `::String` as an argument of type `(bool | nil)`",
      "app/probe.rb:6:16: [error] Order has no column gift_wrap. (columns: id, customer_id, coupon_id, status, total, placed_at, note, created_at, updated_at)"
    ], found
  end

  # Rails reads an alias of a column as the column wherever a query names
  # it, so the alias takes and returns what the column does.
  def test_an_alias_of_a_column_is_queried_as_the_column
    found = Probe.check(<<~RUBY, rbs: PROBE_RBS).map(&:to_s)
      class Probe
        def run(customer, order)
          order.remark&.upcase
          Order.where(remark: "gift").order(:remark).order(remark: :desc).pluck(:remark)
          Order.pick(:remark).upcase
          Order.where(remark: 3)
          Order.order(:remrk)
          Order.new(remark: "gift", customer: customer).update(remark: 4)
        end
      end
    RUBY
    assert_equal [
      "app/probe.rb:5:24: [error] Type `(::String | nil)` does not have method `upcase`",
      "app/probe.rb:6:24: [error] Order.remark takes String, not Integer.",
      "app/probe.rb:7:16: [error] Order has no column remrk. Did you mean remark? (columns: id, customer_id, coupon_id, status, total, placed_at, note, created_at, updated_at)",
      "app/probe.rb:8:65: [error] Order.remark takes String, not Integer."
    ], found
  end

  # A model whose table does not exist has no columns to type, so its
  # class answers the query methods untyped.
  def test_a_model_without_a_table_answers_queries_untyped
    found = Probe.check(<<~RUBY, rbs: PROBE_RBS).map(&:to_s)
      class Probe
        def run(customer, order)
          Report.where(owner: customer).order(:made_at).first
          Report.wher(owner: customer)
        end
      end
    RUBY
    assert_equal ["app/probe.rb:4:11: [error] Type `singleton(::Report)` does not have method `wher`"], found
  end

  # A block on an association with extensions defines one more of them,
  # so the macro takes a block there.
  def test_an_association_with_extensions_takes_a_block
    found = Probe.check(<<~RUBY, rbs: PROBE_RBS).map(&:to_s)
      class Customer
        has_many :orders, -> { order(:placed_at) }, extend: OrderListing do
        end
      end
    RUBY
    assert_equal [], found
  end

  # An association's proxy extends the association's modules, so its
  # reader answers their methods too.
  def test_an_association_answers_its_extension_methods
    found = Probe.check(<<~RUBY, rbs: PROBE_RBS).map(&:to_s)
      class Probe
        def run(customer, order)
          customer.orders.heading.upcase
          customer.orders.first&.note
          customer.orders.headng
          order.line_items.heading
        end
      end
    RUBY
    assert_equal [
      "app/probe.rb:5:20: [error] Type `(::Order::ActiveRecord_Associations_CollectionProxy & ::OrderListing)` does not have method `headng`",
      "app/probe.rb:6:21: [error] Type `::LineItem::ActiveRecord_Associations_CollectionProxy` does not have method `heading`"
    ], found
  end

  # delegate_missing_to hands a record every method its target answers
  # and the record does not. An association to one class names the target
  # class. The same typo must fail on a parameter and on a record
  # reached through the association, with or without a collection.
  def test_a_record_answers_what_it_delegates_missing_methods_to
    calls = <<~RUBY
      item.summary
          item.paid?
          item.annotate("wrapped", pinned: true)
          item.sku.upcase
          item.sumary
    RUBY
    found = Probe.check(<<~RUBY, rbs: "class Probe\n  def run: (::LineItem item) -> untyped\nend\n").map(&:to_s)
      class Probe
        def run(item)
          #{calls.chomp}
        end
      end
    RUBY
    assert_equal ["app/probe.rb:7:9: [error] Type `::LineItem` does not have method `sumary`"], found
    read = <<~RUBY
      class Probe
        def run(customer, order)
          item = order.line_items.first or return
          #{calls.chomp}
        end
      end
    RUBY
    [false, true].each do |collection|
      assert_equal ["app/probe.rb:8:9: [error] Type `::LineItem` does not have method `sumary`"],
                   Probe.check(read, rbs: PROBE_RBS, collection: collection).map(&:to_s)
    end
  end

  # A method the app defines on a library class, in a file no checked
  # path holds, is the class's own: a misspelling is still refused.
  def test_a_library_class_answers_a_method_the_app_defines_on_it
    found = Probe.check(<<~PROBE, rbs: "class Probe\n  def run: (ActiveModel::Errors errors) -> untyped\nend\n").map(&:to_s)
      class Probe
        def run(errors)
          errors.count_text
          errors.count_txt
        end
      end
    PROBE
    assert_equal ["app/probe.rb:4:11: [error] Type `::ActiveModel::Errors` does not have method `count_txt`"], found
  end

  # A method a library defines on its own class that the library's signature
  # leaves out, such as CurrentAttributes.set, is answered untyped.
  def test_a_library_class_answers_a_method_its_signature_leaves_out
    rbs = "class Probe\n  def run: () -> untyped\nend\n\nclass Shift < ActiveSupport::CurrentAttributes\nend\n"
    found = Probe.check(<<~PROBE, rbs: rbs).map(&:to_s)
      class Probe
        def run
          Shift.set(user: nil) { 1 }
          Shift.sett(user: nil)
        end
      end
    PROBE
    assert_equal ["app/probe.rb:4:10: [error] Type `singleton(::Shift)` does not have method `sett`"], found
  end

  # What a library adds to a class of Ruby's own, as Active Support adds
  # `blank?` to every object, is answered untyped: a method on String, a
  # module mixed into Integer, a method on Time itself, and another name
  # for a method of String that Ruby wrote in C. Ruby's class stays
  # closed to every other name.
  def test_a_class_of_rubys_answers_what_a_library_adds_to_it
    found = Probe.check(<<~PROBE, rbs: "class Probe\n  def run: () -> untyped\nend\n").map(&:to_s)
      class Probe
        def run
          "PCL-1".tracking_number?
          "PCL-1".tracking_numbr?
          3.kilograms
          3.kilogram
          Time.next_pickup
          Time.next_pikup
          "PCL-1".begins_with?("PCL")
        end
      end
    PROBE
    assert_equal ["app/probe.rb:4:12: [error] Type `::String` does not have method `tracking_numbr?`",
                  "app/probe.rb:6:6: [error] Type `::Integer` does not have method `kilogram`",
                  "app/probe.rb:8:9: [error] Type `singleton(::Time)` does not have method `next_pikup`"], found
  end

  # A class method that a macro of a library defines on a model, such as
  # the reader and writer of thread_mattr_accessor, is answered untyped.
  def test_a_model_answers_the_class_methods_a_macro_defines
    found = Probe.check(<<~PROBE, rbs: PROBE_RBS).map(&:to_s)
      class Probe
        def run(customer, order)
          Coupon.issuing = false
          Coupon.issuing
          Coupon.isuing
        end
      end
    PROBE
    assert_equal ["app/probe.rb:5:11: [error] Type `singleton(::Coupon)` does not have method `isuing`"], found
  end

  # Rails gives main_app wherever it mixes in the route helpers, and it
  # answers the app's route helpers.
  def test_main_app_answers_the_route_helpers
    rbs = "class Probe\n  include ::Sigfactory::RouteMountedHelpers\n  def run: () -> untyped\nend\n"
    found = Probe.check(<<~PROBE, rbs: rbs).map(&:to_s)
      class Probe
        def run
          main_app.order_path(1) + main_app.order_url(1)
          main_app.ordr_path(1)
        end
      end
    PROBE
    assert_equal ["app/probe.rb:4:13: [error] Type `(::Sigfactory::RoutePathHelpers & ::Sigfactory::RouteUrlHelpers)` does not have method `ordr_path`"], found
  end

  # A library's module under Rails' own namespace, such as one a gem mixes
  # into ActionMailer::Base, is a patch like any other library's.
  def test_a_mailer_answers_what_another_library_mixes_in_under_rails_namespace
    found = Probe.check(<<~PROBE, rbs: PROBE_RBS).map(&:to_s)
      class Probe
        def run(customer, order)
          ReceiptMailer.tracks_deliveries(prefix: "X")
          ReceiptMailer.track_deliveries
        end
      end
    PROBE
    assert_equal ["app/probe.rb:4:18: [error] Type `singleton(::ReceiptMailer)` does not have method `track_deliveries`"], found
  end

  # in_batches without a block returns the batches, which take delete_all
  # and the rest, and with a block yields a relation of the model, with
  # the collection's signatures of Rails and without them alike: the type
  # is the batches contract's, and a library's class it names gets a
  # skeleton where no signature declares it.
  def test_in_batches_without_a_block_returns_the_batches
    code = <<~PROBE
      class Probe
        def run(customer, order)
          Order.paid.in_batches(of: 10).delete_all
          customer.orders.in_batches.update_all(note: nil)
          Order.in_batches { |batch| batch.where(nte: nil) }
        end
      end
    PROBE
    expected = ["app/probe.rb:5:43: [error] Order has no column nte. Did you mean note? (columns: id, customer_id, coupon_id, status, total, placed_at, note, created_at, updated_at)"]
    shipped = Sigfactory::Contracts.shipped
    assert_equal expected, Probe.check(code, rbs: PROBE_RBS, collection: true, contracts: shipped).map(&:to_s)
    assert_equal expected, Probe.check(code, rbs: PROBE_RBS, contracts: shipped).map(&:to_s)
  end

  # The module of the named routes includes Rails' polymorphic routes.
  def test_the_route_helpers_answer_the_polymorphic_routes
    rbs = "class Probe\n  include ::Sigfactory::RoutePolymorphicHelpers\n  def run: (untyped) -> untyped\nend\n"
    found = Probe.check(<<~PROBE, rbs: rbs).map(&:to_s)
      class Probe
        def run(order)
          polymorphic_url(order) + edit_polymorphic_path(order, anchor: "x")
          polymorphic_uri(order)
        end
      end
    PROBE
    assert_equal ["app/probe.rb:4:4: [error] Type `::Probe` does not have method `polymorphic_uri`"], found
  end

  # A scope's block extends the relation the scope returns, so that
  # relation answers the block's methods, through a proxy too.
  def test_a_scope_answers_its_extension_methods
    found = Probe.check(<<~RUBY, rbs: PROBE_RBS).map(&:to_s)
      class Probe
        def run(customer, order)
          Order.placed.newest_first.first&.note
          customer.orders.placed.newest_first
          Order.placed.where(status: "paid")
          Order.placed.newest_frist
          Order.where(status: "paid").newest_first
        end
      end
    RUBY
    assert_equal [
      "app/probe.rb:6:17: [error] Type `((::Order::ActiveRecord_Relation | ::Order::ActiveRecord_AssociationRelation) & ::Order::_Scope_placed)` does not have method `newest_frist`",
      "app/probe.rb:7:32: [error] Type `(::Order::ActiveRecord_Relation | ::Order::ActiveRecord_AssociationRelation)` does not have method `newest_first`"
    ], found
  end

  # calculate takes an operation and a column, an alias, an expression,
  # or nothing for a count, as count does.
  def test_calculate_takes_an_operation_and_a_column
    found = Probe.check(<<~RUBY, rbs: PROBE_RBS).map(&:to_s)
      class Probe
        def run(customer, order)
          Order.calculate(:sum, :total)
          customer.orders.calculate("maximum", :remark)
          Order.where(status: "paid").calculate(:count, nil)
          Order.calculate(:sum, "total * 2")
          Order.calculate(:sum, :totl)
        end
      end
    RUBY
    assert_equal [
      "app/probe.rb:7:26: [error] Order has no column totl. Did you mean total? (columns: id, customer_id, coupon_id, status, total, placed_at, note, created_at, updated_at)"
    ], found
  end

  def test_column_writes_take_touch_from_rails_8_1_onward
    code = <<~RUBY
      class Probe
        def run(customer, order)
          order.update_column(:note, "x", touch: true)
          order.update_columns(note: "x", touch: :placed_at)
          order.update_columns(touch: true, nte: "x")
          order.update_columns(touch: false, note: 1)
          order.update_column(:nte, "x", touch: true)
        end
      end
    RUBY
    found = Probe.check(code, rbs: PROBE_RBS)
    assert_equal [[5, "nte"], [6, "note"], [7, "nte"]], found.map { |error| [error.line, error.name] }
    older = Probe.check(code, rbs: PROBE_RBS, facts: Shop.facts.with(rails: "8.0.4"))
    assert_includes older.map(&:line), 3
    assert_includes older.map(&:line), 4
  end

  # A method that writes a record's columns past its writers names each
  # column as a literal or a keyword, and an attribute with no column is
  # not one. A change in memory, such as toggle, takes any attribute. The
  # last line reads its records in the block of `each`, which says what
  # it yields only in the Rails signatures: with no collection that one
  # mistake is not seen.
  def test_a_record_write_that_skips_the_writers_names_columns
    code = <<~RUBY
      class Probe
        def run(customer, order)
          order.update_columns(note: "x", remark: nil)
          order.update_column(:placed_at, nil)
          order.toggle(:gift_wrap).toggle!(:gift_wrap)
          Order.destroy_by(status: "paid")
          Order.where(note: nil).delete_by(remark: "x")
          order.line_items.each { _1.increment!(:quantity).decrement(:unit_price, 2) }
          order.update_columns(nte: "x")
          order.update_columns(note: 1)
          order.update_column(:placd_at, nil)
          order.update_column(:gift_wrap, true)
          order.toggle(:gift_wrp)
          Order.destroy_by(stauts: "paid")
          order.line_items.each { _1.increment!(:quantty) }
        end
      end
    RUBY
    seen = [
      "app/probe.rb:9:25: [error] Order has no column nte. Did you mean note? (columns: id, customer_id, coupon_id, status, total, placed_at, note, created_at, updated_at)",
      "app/probe.rb:10:31: [error] Order.note takes String, not Integer.",
      "app/probe.rb:11:24: [error] Order has no column placd_at. Did you mean placed_at? (columns: id, customer_id, coupon_id, status, total, placed_at, note, created_at, updated_at)",
      "app/probe.rb:12:24: [error] Order has no column gift_wrap. (columns: id, customer_id, coupon_id, status, total, placed_at, note, created_at, updated_at)",
      "app/probe.rb:13:17: [error] Order has no column gift_wrp. Did you mean gift_wrap? (columns: id, customer_id, coupon_id, status, total, placed_at, note, created_at, updated_at)",
      "app/probe.rb:14:21: [error] Order has no column stauts. Did you mean status? (columns: id, customer_id, coupon_id, status, total, placed_at, note, created_at, updated_at)"
    ]
    in_each = "app/probe.rb:15:42: [error] LineItem has no column quantty. Did you mean quantity? (columns: id, order_id, sku, quantity, unit_price, created_at, updated_at)"
    assert_equal seen, Probe.check(code, rbs: PROBE_RBS).map(&:to_s)
    assert_equal seen + [in_each], Probe.check(code, rbs: PROBE_RBS, collection: true).map(&:to_s)
  end

  # where with no argument starts a chain: its not takes what where takes,
  # and its missing and associated take associations.
  def test_a_where_chain_takes_what_where_takes
    found = Probe.check(<<~RUBY, rbs: PROBE_RBS).map(&:to_s)
      class Probe
        def run(customer, order)
          Order.where.not(status: "paid").where.missing(:coupon).first&.note
          customer.orders.where.associated(:line_items).where.not("total > ?", 3)
          Order.where.inspect
          Order.where.not(stauts: "paid")
          Order.where.missing(:cupon)
          Order.where.not(customer: order)
        end
      end
    RUBY
    assert_equal [
      "app/probe.rb:6:20: [error] Order has no column stauts. Did you mean status? (columns: id, customer_id, coupon_id, status, total, placed_at, note, created_at, updated_at)",
      "app/probe.rb:7:24: [error] Order has no association cupon. Did you mean coupon? (associations: customer, coupon, line_items)",
      "app/probe.rb:8:30: [error] Order.customer takes Customer, not Order."
    ], found
  end

  # A braced Hash is the same call as keywords to these methods, so a right
  # one passes and a wrong key or value is refused as it is in keywords.
  def test_a_braced_hash_is_checked_as_its_keywords
    found = Probe.check(<<~RUBY, rbs: PROBE_RBS)
      class Probe
        def run(customer, order)
          Order.where({status: "paid", customer: customer})
          customer.orders.where({orders: {total: 1..}})
          Order.new({note: "x", total: 3})
          Order.create!({note: "x"})
          Order.where({nte: "x"})
          Order.new({totl: 3})
          Order.find_by({placed_at: "yesterday"})
          Order.where({"note" => "x"})
        end
      end
    RUBY
    columns = "(columns: id, customer_id, coupon_id, status, total, placed_at, note, created_at, updated_at)"
    assert_equal [
      "app/probe.rb:7:17: [error] Order has no column nte. Did you mean note? #{columns}",
      "app/probe.rb:8:15: [error] Order has no column totl. Did you mean total? #{columns}",
      "app/probe.rb:9:30: [error] Order.placed_at takes ActiveSupport::TimeWithZone or Time, not String."
    ], found.map(&:to_s)
  end

  # Rails' readers that can be nil are pure, so a read after a test of the
  # same reader is not nil. The checker forgets the test after a call on
  # the same variable, as order.reload, and reads nil again. Where it does
  # not, after a call on self or in a loop, sigfactory says at the read
  # what can change the record.
  # A predicate can narrow a pure read just like a bare condition. A write
  # after the test makes that narrowing unsafe on either branch.
  def test_a_write_after_a_predicate_invalidates_the_read
    found = Probe.check(<<~RUBY, rbs: "class Order\n  def review: () -> untyped\nend\n", contracts: Sigfactory::Contracts.shipped)
      class Order
        def review
          if note.present?
            self.note = nil
            note.upcase
          end
          if !note.blank?
            self.note = nil
            note.upcase
          end
          if !note.nil?
            self.note = nil
            note.upcase
          end
          unless note.nil?
            self.note = nil
            note.upcase
          end
          if note.nil?
            return
          else
            self.note = nil
            note.upcase
          end
        end
      end
    RUBY
    assert_equal [5, 9, 13, 17, 23], found.map(&:line)
    found.each { |line| assert_equal "Sigfactory::ChangedRead", line.id }
  end

  def test_a_read_after_a_test_is_not_nil_until_the_record_can_change
    rbs = <<~RBS
      class Probe
        def run: (Customer customer, Order order) -> untyped
        def reloaded: (Order order) -> untyped
        def each_time: (Order order, Array[String] notes) -> untyped
      end

      class Order
        def recheck: () -> untyped
        def rewrite: () -> untyped
      end
    RBS
    found = Probe.check(<<~RUBY, rbs: rbs)
      class Probe
        def run(customer, order)
          return unless order.note && order.coupon
          order.note.upcase
          order.coupon.code.upcase
        end

        def reloaded(order)
          return unless order.note
          order.reload
          order.note.upcase
        end

        def each_time(order, notes)
          return unless order.note
          notes.each do |note|
            order.note.upcase
            order.note = note
          end
        end
      end

      class Order
        def recheck
          return unless note
          reload
          note.upcase
        end

        def rewrite
          return if !coupon
          self.coupon = nil
          coupon.code
        end
      end
    RUBY
    assert_equal [
      "app/probe.rb:11:15: [error] Type `(::String | nil)` does not have method `upcase`",
      "app/probe.rb:17:12: [error] Order#note can be nil here. It was checked on line 15, but the call note= on line 18 can change it.",
      "app/probe.rb:27:4: [error] Order#note can be nil here. It was checked on line 25, but the call reload on line 26 can change it.",
      "app/probe.rb:33:4: [error] Order#coupon can be nil here. It was checked on line 31, but the call coupon= on line 32 can change it."
    ], found.map(&:to_s)
  end

  # A call of a method of the app between the test and the read changes
  # only what its body can change: a helper that keeps a value in an
  # instance variable leaves the read narrowed, one that writes the
  # association does not.
  def test_a_method_of_the_app_changes_only_what_its_body_writes
    rbs = <<~RBS
      class Order
        def kept: () -> untyped
        def dropped: () -> untyped
        def label: () -> untyped
        def forget: () -> untyped
      end
    RBS
    found = Probe.check(<<~RUBY, rbs: rbs)
      class Order
        def kept
          return unless coupon
          label
          coupon.code
        end

        def dropped
          return unless coupon
          forget
          coupon.code
        end

        def label
          @label ||= "order"
        end

        def forget
          self.coupon = nil
        end
      end
    RUBY
    assert_equal [
      "app/probe.rb:11:4: [error] Order#coupon can be nil here. It was checked on line 9, but the call forget on line 10 can change it."
    ], found.map(&:to_s)
  end

  # What a macro such as has_secure_token or accepts_nested_attributes_for
  # generates is answered, untyped, and an assignment takes every public
  # writer the model has, such as a store key's.
  def test_a_method_rails_generates_is_answered_by_its_shape
    found = Probe.check(<<~RUBY, rbs: PROBE_RBS).map(&:to_s)
      class Probe
        def run(customer, order)
          customer.regenerate_invite_token
          order.line_items_attributes = [{ sku: "a" }]
          Order.new(customer: customer, line_items_attributes: [{ sku: "a", quantity: 1 }])
          Customer.create!(name: "aki", theme: "dark")
          customer.regenerate_invite_tokn
          customer.update(thme: "dark")
        end
      end
    RUBY
    assert_equal [
      "app/probe.rb:7:13: [error] Type `::Customer` does not have method `regenerate_invite_tokn`",
      "app/probe.rb:8:20: [error] Customer has no column thme. (columns: id, name, email, preferences, settings, invite_token, created_at, updated_at)"
    ], found
  end

  def test_right_calls_report_nothing
    found = Probe.check(<<~RUBY, rbs: PROBE_RBS)
      class Customer
        has_many :orders, -> { order(:placed_at).where(status: :paid) }
        has_one :last_order, -> { order(placed_at: :desc) }
      end

      class Probe
        def run(customer, order)
          Order.where(status: :paid).where.not(note: nil).order(:placed_at).pluck(:total)
          Order.where("total > ?", 3).rewhere(status: "shipped")
          Order.where(customer: customer, placed_at: Time.now..)
          Order.joins(:customer).where(customer: { name: "Ann" })
          Order.find_by(id: 1)&.status
          Order.find(1).customer&.name
          Order.exists?
          Order.order(placed_at: :desc, id: :asc).pick(:note)
          Order.includes(:customer, line_items: :order).joins(:coupon).left_joins(:line_items)
          Order.placed.paid.where(total: [Money.new(1), 2])
          Order.where(id: Set[1, 2])
          order.paid?
          order.paid!
          Order.statuses
          Order.placed.statuses
          order.line_items.build(sku: "a", quantity: 1, unit_price: Money.new(1))
          order.update(note: nil)
          order.assign_attributes(total: 5)
          order.customer_id = customer.id
          order.coupon = nil
          order.build_customer(name: "x")
          customer.create_last_order!(total: 1)
          LineItem.where(order_id: customer.order_ids).sum(:quantity)
          LineItem.minimum(:unit_price)&.cents
          Customer.new(preferences: { "a" => 1 })
          GiftCoupon.where(code: "X").first&.orders
          Comment.where(commentable: order)
          Customer.find_or_create_by!(email: "a@b.example")
          Order.create_with(note: "x").find_or_initialize_by(customer_id: 1)
          customer.orders.where(status: %w[paid shipped], placed_at: ..Time.now).maximum(:placed_at)
          order.placed_at_changed? || order.saved_change_to_status?
          customer.theme = customer.theme
        end
      end
    RUBY
    assert_equal [], found.map(&:to_s)
  end

  # No database has held a record from new to its NOT NULL columns, so its
  # key and its sku can be nil, in the block too. So can its quantity,
  # which has a default in the schema: the caller of new can hand it nil.
  # A saved line item has them all, and the new record goes wherever a
  # line item does.
  def test_a_record_from_new_reads_nil_until_a_row_holds_its_columns
    found = Probe.check(<<~RUBY, rbs: PROBE_RBS).map(&:to_s)
      class Probe
        def run(customer, order)
          item = LineItem.new(sku: "A-1") { _1.sku.upcase }
          item.sku.upcase
          item.id.succ
          item.quantity.succ
          order.line_items.build.sku.upcase
          LineItem.find_or_initialize_by(sku: "A-1").sku.upcase
          LineItem.find(1).sku.upcase
          LineItem.create!(sku: "A-1").id.succ
          saved = LineItem.find(1)
          saved = item
          item = saved
        end
      end
    RUBY
    from_new = "can be nil on a record from LineItem.new until it is saved."
    assert_equal [
      "app/probe.rb:3:45: [error] LineItem#sku #{from_new} nil has no method upcase.",
      "app/probe.rb:4:13: [error] LineItem#sku #{from_new} nil has no method upcase.",
      "app/probe.rb:5:12: [error] LineItem#id #{from_new} nil has no method succ.",
      "app/probe.rb:6:18: [error] LineItem#quantity #{from_new} nil has no method succ.",
      "app/probe.rb:7:31: [error] LineItem#sku #{from_new} nil has no method upcase.",
      "app/probe.rb:8:51: [error] LineItem#sku #{from_new} nil has no method upcase.",
      "app/probe.rb:10:36: [error] LineItem#id #{from_new} nil has no method succ."
    ], found
  end

  # The shop's facts with the line item's callbacks and methods as the
  # probe's text holds them, as Reflect would write them for that text.
  def line_item_run_before_the_write(callbacks, defined)
    facts = Shop.facts
    place = ->(line) { Sigfactory::Facts::Place.new(path: "app/probe.rb", line:) }
    unsaved = Sigfactory::Facts::Unsaved.new(
      callbacks: callbacks.map do |chain, at|
        Sigfactory::Facts::Callback.new(chain:, kind: "before", condition: nil, method: (at if at.is_a?(String)), path: ("app/probe.rb" if at.is_a?(Integer)), line: (at if at.is_a?(Integer)))
      end,
      defined: defined.transform_values(&place)
    )
    facts.with(models: facts.models.map { _1.name == "LineItem" ? _1.with(unsaved:) : _1 })
  end

  # Rails runs a validate block, a before_save method, and what they call
  # before the row is written, and a writer can run then too. In that
  # code a NOT NULL column of self can be nil, and the sentence says what
  # makes the code run before the write. A method that none of them
  # reaches reads a saved record, as all code did before.
  def test_code_that_runs_before_the_write_reads_nil_from_a_column_the_row_would_hold
    facts = line_item_run_before_the_write({ "validate" => 2, "save" => "sku_known" }, "sku_known" => 6, "code" => 10, "label" => 14, "sku_text=" => 18)
    rbs = <<~RBS
      class LineItem
        def sku_known: () -> untyped
        def code: () -> ::String
        def label: () -> ::String
        def sku_text=: (::String text) -> untyped
      end
    RBS
    found = Probe.check(<<~RUBY, rbs:, facts:).map(&:to_s)
      class LineItem
        validate do
          errors.add(:sku, "is short") if sku.size < 3
        end

        def sku_known
          errors.add(:sku, "is unknown") unless code.start_with?("A") || self.sku.empty?
        end

        def code
          sku.upcase
        end

        def label
          sku.upcase
        end

        def sku_text=(text)
          self.sku = text + sku.to_s + quantity.succ.to_s
        end
      end
    RUBY
    assert_equal [
      "app/probe.rb:3:40: [error] LineItem#sku can be nil here. This validate block runs before the record is saved. nil has no method size.",
      "app/probe.rb:7:76: [error] LineItem#sku can be nil here. sku_known runs before the record is saved: it is a before_save callback. nil has no method empty?.",
      "app/probe.rb:11:8: [error] LineItem#sku can be nil here. code runs before the record is saved: the before_save callback sku_known calls it. nil has no method upcase.",
      "app/probe.rb:19:42: [error] LineItem#quantity can be nil here. The writer sku_text= can run before the record is saved. nil has no method succ."
    ], found
  end

  # The note is the checker's, so it gives every error of a value that can
  # be nil. Only a refused call on a reader says in the model's words why:
  # an argument of that value keeps the checker's words.
  def test_a_nil_value_handed_on_before_the_write_keeps_the_checkers_words
    facts = line_item_run_before_the_write({ "validate" => 2 }, {})
    found = Probe.check(<<~RUBY, facts:).map(&:to_s)
      class LineItem
        validate do
          errors.add(:sku, "is taken") if LineItem.exists?(sku: sku.itself) && Integer.sqrt(quantity) > 2
        end
      end
    RUBY
    assert_equal 1, found.size, found.inspect
    assert_match(/\Aapp\/probe\.rb:3:\d+: \[error\] Cannot pass a value of type `\(::Integer \| nil\)` as an argument of type/, found.fetch(0))
  end

  # The shop's database holds a line item to its order: the key is NOT
  # NULL and has a foreign key to the orders. So a saved line item always
  # reads an order, and the reader is nil only on a record with no row
  # yet and in code that runs before the write.
  def test_a_belongs_to_the_database_holds_reads_nil_only_before_the_row_is_written
    facts = line_item_run_before_the_write({ "validate" => 2 }, "summary" => 6)
    rbs = "class LineItem\n  def summary: () -> ::String\nend\n"
    found = Probe.check(<<~RUBY, rbs:, facts:).map(&:to_s)
      class LineItem
        validate do
          errors.add(:order, "has a note") if order.note
        end

        def summary
          order.note.to_s + LineItem.find(1).order.note.to_s + LineItem.new.order.note.to_s
        end
      end
    RUBY
    assert_equal [
      "app/probe.rb:3:46: [error] LineItem#order can be nil here. This validate block runs before the record is saved. nil has no method note.",
      "app/probe.rb:7:76: [error] LineItem#order can be nil on a record from LineItem.new until it is saved. nil has no method note."
    ], found
  end

  # A required belongs_to still returns nil when the target row is gone,
  # and nothing keeps it there: the orders have no foreign key to the
  # customers, though the key is NOT NULL.
  def test_a_required_belongs_to_reader_may_be_nil
    found = Probe.check(<<~RUBY, rbs: PROBE_RBS).map(&:to_s)
      class Probe
        def run(customer, order)
          Order.find(1).customer.name
        end
      end
    RUBY
    assert_equal [
      "app/probe.rb:3:27: [error] Type `(::Customer | nil)` does not have method `name`"
    ], found
  end

  def test_each_planted_mistake_is_reported_in_the_models_words
    found = Probe.check(<<~RUBY, rbs: PROBE_RBS)
      class Customer
        has_many :orders, -> { order(:placd_at) }
      end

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
          1 + "a"
        end
      end
    RUBY
    columns = "(columns: id, customer_id, coupon_id, status, total, placed_at, note, created_at, updated_at)"
    associations = "(associations: customer, coupon, line_items)"
    assert_equal [
      "app/probe.rb:2:31: [error] Order has no column placd_at. Did you mean placed_at? #{columns}",
      "app/probe.rb:7:16: [error] Order has no column nte. Did you mean note? #{columns}",
      "app/probe.rb:8:29: [error] Order.customer_id takes Customer::Id, Integer, or String, not Order::Id.",
      "app/probe.rb:9:19: [error] Order has no association line_itemz. Did you mean line_items? #{associations}",
      "app/probe.rb:10:28: [error] Order has no column totl. Did you mean total? #{columns}",
      "app/probe.rb:11:16: [error] Order has no column placd_at. Did you mean placed_at? #{columns}",
      "app/probe.rb:12:26: [error] LineItem.order takes Order, not Customer.",
      "app/probe.rb:13:14: [error] Order has no column totl. Did you mean total? #{columns}",
      %(app/probe.rb:14:26: [error] Order.status takes "pending", "paid", "shipped", :pending, :paid, or :shipped, not Integer.),
      "app/probe.rb:15:16: [error] Order has no column sku. #{columns}",
      "app/probe.rb:16:16: [error] Order has no association custmer. Did you mean customer? #{associations}",
      "app/probe.rb:17:29: [error] Order.placed_at takes ActiveSupport::TimeWithZone or Time, not String.",
      "app/probe.rb:18:10: [error] Type `::Order` does not have method `staus`",
      "app/probe.rb:19:4: [error] Cannot find compatible overloading of method `+` of type `::Integer`"
    ], found.map(&:to_s)
  end

  def test_a_rewritten_diagnostic_names_the_model_the_kind_and_the_suggestion
    found = Probe.check(<<~RUBY, rbs: "class Probe\n  def run: () -> untyped\nend\n")
      class Probe
        def run = Order.where(nte: "x")
      end
    RUBY
    assert_equal [{
      path: "app/probe.rb", line: 2, column: 24, severity: "error", id: "Ruby::UnresolvedOverloading",
      message: "Order has no column nte. Did you mean note? (columns: id, customer_id, coupon_id, status, total, placed_at, note, created_at, updated_at)",
      model: "Order", kind: "missing_column", name: "nte", suggestion: "note"
    }], found.map(&:to_h)
  end
  # Each call Steep checks nothing of, because its receiver is untyped,
  # comes only when asked: the shelf counts them, and an app starts with
  # too many to print.
  def test_a_call_on_an_untyped_receiver_comes_only_when_asked
    ruby = <<~PROBE
      class Probe
        def run(order)
          order.lines.each { |line| line.price }
          Order.where(note: "x")
        end
      end
    PROBE
    rbs = "class Probe\n  def run: (untyped) -> untyped\nend\n"
    assert_equal [], Probe.check(ruby, rbs: rbs)
    assert_equal [
      "app/probe.rb:3:10: [warning] Steep cannot check the call to `lines`: its receiver is untyped",
      "app/probe.rb:3:16: [warning] Steep cannot check the call to `each`: its receiver is untyped",
      "app/probe.rb:3:35: [warning] Steep cannot check the call to `price`: its receiver is untyped"
    ], Probe.check(ruby, rbs: rbs, untyped: true).map(&:to_s)
  end

  # Steep builds the writer of an operator assignment around the read it
  # rewrites, and reports both at the read's selector.
  def test_the_writer_of_an_operator_assignment_sits_at_its_read
    ruby = <<~PROBE
      class Probe
        def run(h, k)
          h[k] += 1
          h.size ||= 2
        end
      end
    PROBE
    rbs = "class Probe\n  def run: (untyped, untyped) -> untyped\nend\n"
    assert_equal [
      "app/probe.rb:3:12: [warning] Steep cannot check the call to `+`: its receiver is untyped",
      "app/probe.rb:3:5: [warning] Steep cannot check the call to `[]=`: its receiver is untyped",
      "app/probe.rb:3:5: [warning] Steep cannot check the call to `[]`: its receiver is untyped",
      "app/probe.rb:4:6: [warning] Steep cannot check the call to `size=`: its receiver is untyped",
      "app/probe.rb:4:6: [warning] Steep cannot check the call to `size`: its receiver is untyped"
    ], Probe.check(ruby, rbs: rbs, untyped: true).map(&:to_s).sort
  end

  # Steep reports code it did not check at a severity its defaults hide,
  # or not at all, so a run looks clean where nothing was checked.
  def test_code_steep_did_not_check_is_an_error_that_never_goes_on_the_shelf
    stopped = Probe.check("class Probe\n  define_method(:run) { super() }\nend\n", rbs: "class Probe\nend\n")
    assert_equal [{
      path: "app/probe.rb", line: 2, column: 24, severity: "error", id: "Sigfactory::NotChecked",
      message: "Steep stopped on this code, so it is not checked: UnexpectedError: (RuntimeError)", kind: "not_checked"
    }], stopped.map(&:to_h)
    assert_equal [], Sigfactory::Baseline.of(stopped).entries

    annotated = "class Probe\n  def run\n    # @type var x: Strin[\n    x = 1\n  end\nend\n"
    assert_equal ["app/probe.rb:1:0: [error] Steep stopped on this file, so none of it is checked"],
                 Probe.check(annotated, rbs: "class Probe\n  def run: () -> untyped\nend\n").map(&:to_s)
    assert_equal ["app/probe.rb:2:9: [error] Steep cannot parse this file, so none of it is checked: SyntaxError: unexpected end-of-input, assuming it is closing the parent top level context"],
                 Probe.check("class Probe\n  def run\n", rbs: "class Probe\nend\n").map(&:to_s)
  end
  # A call on a union of models weighs only the arms of one column at a
  # time: with every arm of every member joined, eight models took Steep
  # past a gigabyte. The answers are those of each member: a column that
  # two models read as different types gives both, and one that a member
  # lacks is refused.
  def test_a_column_method_on_a_union_of_models_answers_for_each_member
    found = Probe.check(<<~RUBY, rbs: "class Probe\n  def run: () -> untyped\nend\n").map(&:to_s)
      class Probe
        def run
          [Comment, Coupon, Customer, GiftCoupon, LineItem, Order, Tracking::Scan, Tracking::Shipment].map { |model| model.maximum(:id).sumary }
          [Comment, Customer, LineItem, Order].map { |model| model.pluck(:created_at).sumary }
          [Customer, LineItem].map { |model| model.pick(:sku) }
          [LineItem, Order].map { |model| model.minimum(:updated_at).sumary }
        end
      end
    RUBY
    assert_equal [
      "app/probe.rb:3:130: [error] Type `(::Integer | nil | ::Customer::Id | ::Order::Id)` does not have method `sumary`",
      "app/probe.rb:4:80: [error] Type `::Array[::ActiveSupport::TimeWithZone]` does not have method `sumary`",
      "app/probe.rb:5:39: [error] Cannot find compatible overloading of method `pick` of type `(singleton(::Customer) | singleton(::LineItem))`",
      "app/probe.rb:6:63: [error] Type `(::ActiveSupport::TimeWithZone | nil)` does not have method `sumary`"
    ], found
  end
end
