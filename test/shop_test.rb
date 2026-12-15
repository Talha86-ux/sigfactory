# frozen_string_literal: true

require "test_helper"

# The booted shop through exe/sigfactory, type checked with no signature of
# Rails but the ones sigfactory writes from the booted app. These skip until
# the fixture's bundle is installed; SIGFACTORY_FIXTURE=required turns the
# skip into a failure. CollectedShopTest, below, holds what an installed RBS
# collection changes.
class ShopTest < Minitest::Test
  PLANTED = <<~RUBY
    # frozen_string_literal: true

    class Planted
      def run(customer)
        Order.where(nte: "gift")
        customer.orders.where(customer_id: Order::Id[1])
        LineItem.includes(:ordr).pluck(:quantity)
        Customer.order(:nmae)
        customer.orders.create!(totl: 3)
        Order.where(id: LineItem.select(:order_id)).joins(:customer).order(customers: { name: :asc })
      end
    end
  RUBY

  PLANTED_RBS = <<~RBS
    class Planted
      def run: (Customer customer) -> untyped
    end
  RBS

  ORDER_COLUMNS = "(columns: id, customer_id, coupon_id, status, total, placed_at, note, created_at, updated_at)"

  # What Steep cannot follow in the shop. In the concern: a method defined
  # in a block that Ruby runs in another module. In Order: a method defined
  # in a scope's block, which Steep reads as the model's.
  STEEP = <<~TEXT
    app/models/concerns/labelled.rb:12:8: [warning] Method `::Labelled#label_prefix` is not declared in RBS
    app/models/order.rb:21:8: [warning] Method `::Order#newest_first` is not declared in RBS
    app/models/order.rb:21:23: [error] Type `::Order` does not have method `order`
  TEXT

  def setup = Shop.require!(self)

  def test_the_booted_shop_gives_the_committed_facts
    Shop.ruby!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      FileUtils.rm(File.join(dir, ".sigfactory/facts.json"))
      status, out, err = Shop.sigfactory(dir, "facts", "--json")
      assert_equal [0, ""], [status, err]
      assert_equal File.read(File.join(Shop::DIR, ".sigfactory/facts.json")), out
      assert_equal out, File.read(File.join(dir, ".sigfactory/facts.json"))
    end
  end

  # Reflect prepends modules of its own to Active Record and Module while it
  # reads the app. They are sigfactory's, so neither the facts nor the
  # signatures an app gets name anything of sigfactory's.
  def test_the_facts_name_nothing_of_sigfactorys_own
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      FileUtils.rm(File.join(dir, ".sigfactory/facts.json"))
      status, out, err = Shop.sigfactory(dir, "facts", "--json")
      assert_equal [0, ""], [status, err]
      assert_includes out, "ActiveRecord::Base"
      assert_empty out.scan(/"Sigfactory(?:::\w+)*"/).uniq
    end
  end

  # check reads an app with no collection twice, the second time with the
  # standard libraries the app can call declared. Both commands write the
  # facts that the files give, whichever read came first.
  def test_check_gives_the_facts_that_facts_gives
    Shop.ruby!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      FileUtils.rm(File.join(dir, ".sigfactory/facts.json"))
      assert_equal [1, STEEP, "3 diagnostics\n"], Shop.sigfactory(dir, "check")
      assert_equal File.read(File.join(Shop::DIR, ".sigfactory/facts.json")), File.read(File.join(dir, ".sigfactory/facts.json"))
    end
  end

  # A Ruby upgrade changes what the facts say and changes no input file,
  # so the facts name the Ruby that wrote them.
  def test_facts_that_another_ruby_wrote_are_read_again
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      path = File.join(dir, ".sigfactory/facts.json")
      File.write(path, File.read(path).sub(%("ruby": "#{Sigfactory::Inputs::RUBY}"), %("ruby": "3.3")))
      assert_equal "3.3", Sigfactory::Facts.load(path).ruby
      status, _out, err = Shop.sigfactory(dir, "rbs")
      assert_equal [0, ""], [status, err]
      assert_equal Sigfactory::Inputs::RUBY, Sigfactory::Facts.load(path).ruby
    end
  end

  # With no collection, sigfactory reads the signatures RBS ships for each
  # standard library the booted app loaded, so a class of one needs no line
  # in the Steepfile and nothing of it is left untyped.
  def test_a_class_of_a_standard_library_the_app_loads_needs_no_line_in_the_steepfile
    Shop.ruby!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      File.write(File.join(dir, "app/services/carrier_link.rb"), "require \"net/http\"\n\nclass CarrierLink < Net::HTTP\nend\n")
      assert_equal [0, "wrote sig/sigfactory/carrier_link.rbs\n", ""], Shop.sigfactory(dir, "rbs")
      assert_includes File.read(File.join(dir, "sig/sigfactory/carrier_link.rbs")), "class ::CarrierLink < ::Net::HTTP\n"
      status, out, err = Shop.sigfactory(dir, "untyped")
      assert_equal [0, ""], [status, err]
      refute_includes out, "CarrierLink"
    end
  end

  def test_the_signatures_validate_with_the_libraries_the_app_loaded
    Dir.mktmpdir do |dir|
      Shop.copy(dir)
      assert_equal "", Shop.validation(dir)
    end
  end

  # A new file under app/ is a new input, so the second check boots the
  # copy to read the app again.
  def test_check_reports_what_steep_cannot_follow_and_names_each_planted_mistake
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      assert_equal [1, STEEP, "3 diagnostics\n"], Shop.sigfactory(dir, "check", "--frozen")

      File.write(File.join(dir, "app/services/planted.rb"), PLANTED)
      File.write(File.join(dir, "sig/planted.rbs"), PLANTED_RBS)
      assert_equal [1, <<~TEXT, "8 diagnostics\n"], Shop.sigfactory(dir, "check")
        #{STEEP.chomp}
        app/services/planted.rb:5:16: [error] Order has no column nte. Did you mean note? #{ORDER_COLUMNS}
        app/services/planted.rb:6:39: [error] Order.customer_id takes Customer::Id, Integer, or String, not Order::Id.
        app/services/planted.rb:7:22: [error] LineItem has no association ordr. Did you mean order? (associations: order)
        app/services/planted.rb:8:19: [error] Customer has no column nmae. Did you mean name? (columns: id, name, email, preferences, settings, invite_token, created_at, updated_at)
        app/services/planted.rb:9:28: [error] Order has no column totl. Did you mean total? #{ORDER_COLUMNS}
      TEXT

      status, out, err = Shop.sigfactory(dir, "check", "--json", "app/services/planted.rb")
      assert_equal [1, ""], [status, err]
      assert_equal({ "path" => "app/services/planted.rb", "line" => 7, "column" => 22, "severity" => "error",
                     "id" => "Ruby::ArgumentTypeMismatch", "message" => "LineItem has no association ordr. Did you mean order? (associations: order)",
                     "model" => "LineItem", "kind" => "missing_association", "name" => "ordr", "suggestion" => "order" },
                   JSON.parse(out.lines[2]))
      assert_equal 5, out.lines.size
    end
  end

  # The Steepfile checks the shop's tests, which the autoloaders never
  # load: sigfactory reads their classes from source and runs a test's blocks
  # on the test, so they check clean, and a misspelled column in one is
  # named as it is in app/.
  def test_a_misspelled_column_in_a_test_is_named_in_the_models_words
    Dir.mktmpdir do |dir|
      Shop.copy(dir)
      tests = %w[test/models/order_test.rb test/support/receipt_printer.rb test/test_helper.rb]
      assert_equal [0, "", "0 diagnostics\n"], Shop.sigfactory(dir, "check", "--frozen", *tests)

      test = File.join(dir, "test/models/order_test.rb")
      File.write(test, File.read(test).sub('Order.where(status: "pending")', 'Order.where(stauts: "pending")'))
      assert_equal [1, "test/models/order_test.rb:16:29: [error] Order has no column stauts. Did you mean status? #{ORDER_COLUMNS}\n", "1 diagnostic\n"],
                   Shop.sigfactory(dir, "check", "--frozen", *tests)
    end
  end

  # What the shelf holds for the shop: the diagnostics Steep cannot
  # follow, and the calls it cannot check because their receivers are
  # untyped. With no signature of Rails, those are also the calls on what
  # Rails hands back untyped, such as `Rails.application` in ReceiptLink.
  SHELF = <<~JSON
    {
      "sigfactory": 2,
      "diagnostics": [
        {"path":"app/mailers/receipt_mailer.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `id`: its receiver is untyped","count":1},
        {"path":"app/models/concerns/labelled.rb","id":"Ruby::UndeclaredMethodDefinition","message":"Method `::Labelled#label_prefix` is not declared in RBS","count":1},
        {"path":"app/models/concerns/labelled.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `human`: its receiver is untyped","count":1},
        {"path":"app/models/current.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `name`: its receiver is untyped","count":1},
        {"path":"app/models/customer.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `downcase`: its receiver is untyped","count":1},
        {"path":"app/models/customer.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `strip`: its receiver is untyped","count":1},
        {"path":"app/models/money.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `is_a?`: its receiver is untyped","count":1},
        {"path":"app/models/money.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `nil?`: its receiver is untyped","count":1},
        {"path":"app/models/order.rb","id":"Ruby::NoMethod","message":"Type `::Order` does not have method `order`","count":1},
        {"path":"app/models/order.rb","id":"Ruby::UndeclaredMethodDefinition","message":"Method `::Order#newest_first` is not declared in RBS","count":1},
        {"path":"app/models/parcel.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `>`: its receiver is untyped","count":1},
        {"path":"app/models/typed_id.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `inspect`: its receiver is untyped","count":1},
        {"path":"app/models/typed_id.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `instance_of?`: its receiver is untyped","count":1},
        {"path":"app/models/typed_id.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `nil?`: its receiver is untyped","count":1},
        {"path":"app/models/upcase_string.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `upcase`: its receiver is untyped","count":1},
        {"path":"app/services/overrides/error_summary_override.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `join`: its receiver is untyped","count":1},
        {"path":"app/services/overrides/error_summary_override.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `uniq`: its receiver is untyped","count":1},
        {"path":"app/services/payments/card_charge.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `total`: its receiver is untyped","count":1},
        {"path":"app/services/receipt_link.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `order_path`: its receiver is untyped","count":1},
        {"path":"app/services/receipt_link.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `receipt_host`: its receiver is untyped","count":1},
        {"path":"app/services/receipt_link.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `url_helpers`: its receiver is untyped","count":2},
        {"path":"app/services/restock.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `line_items`: its receiver is untyped","count":1},
        {"path":"app/services/restock.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `orders`: its receiver is untyped","count":1},
        {"path":"app/services/restock.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `pluck`: its receiver is untyped","count":1},
        {"path":"app/services/restock.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `where`: its receiver is untyped","count":1},
        {"path":"app/services/shipping_quote.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `*`: its receiver is untyped","count":2},
        {"path":"app/services/shipping_quote.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `+`: its receiver is untyped","count":3},
        {"path":"app/services/shipping_quote.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `==`: its receiver is untyped","count":1},
        {"path":"app/services/shipping_quote.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `fetch`: its receiver is untyped","count":1},
        {"path":"app/services/shipping_quote.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `keys`: its receiver is untyped","count":1},
        {"path":"app/services/shipping_quote.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `map`: its receiver is untyped","count":1},
        {"path":"app/services/shipping_quote.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `min_by`: its receiver is untyped","count":1},
        {"path":"app/services/shipping_quote.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `price`: its receiver is untyped","count":1},
        {"path":"app/services/shipping_quote.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `zone`: its receiver is untyped","count":1},
        {"path":"test/models/order_test.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `line_items`: its receiver is untyped","count":1},
        {"path":"test/models/order_test.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `pluck`: its receiver is untyped","count":1},
        {"path":"test/support/receipt_printer.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `+`: its receiver is untyped","count":1},
        {"path":"test/support/receipt_printer.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `cents`: its receiver is untyped","count":1},
        {"path":"test/support/receipt_printer.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `count`: its receiver is untyped","count":1},
        {"path":"test/support/receipt_printer.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `customer`: its receiver is untyped","count":1},
        {"path":"test/support/receipt_printer.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `email`: its receiver is untyped","count":1},
        {"path":"test/support/receipt_printer.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `last_order`: its receiver is untyped","count":1},
        {"path":"test/support/receipt_printer.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `line_items`: its receiver is untyped","count":2},
        {"path":"test/support/receipt_printer.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `orders`: its receiver is untyped","count":1},
        {"path":"test/support/receipt_printer.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `pluck`: its receiver is untyped","count":2},
        {"path":"test/support/receipt_printer.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `to_s`: its receiver is untyped","count":1},
        {"path":"test/support/receipt_printer.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `total`: its receiver is untyped","count":1},
        {"path":"test/support/receipt_printer.rb","id":"Sigfactory::UntypedCall","message":"Steep cannot check the call to `where`: its receiver is untyped","count":2}
      ]
    }
  JSON

  # A shelved diagnostic stays hidden when its line moves, and a check
  # prints every rewritten diagnostic and every other one that is new.
  def test_the_baseline_hides_what_was_there_and_check_prints_what_is_new
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      assert_equal [0, "", "sigfactory: wrote .sigfactory/baseline.json\n0 diagnostics (55 in the baseline)\n"], Shop.sigfactory(dir, "baseline")
      assert_equal SHELF, File.read(File.join(dir, ".sigfactory/baseline.json"))
      assert_equal [0, "", "sigfactory: .sigfactory/baseline.json is up to date\n0 diagnostics (55 in the baseline)\n"], Shop.sigfactory(dir, "baseline")

      labelled = File.join(dir, "app/models/concerns/labelled.rb")
      File.write(labelled, "\n#{File.read(labelled)}")
      File.write(File.join(dir, "app/services/planted.rb"), PLANTED.sub("  end\nend\n", "    1 + \"a\"\n  end\nend\n"))
      File.write(File.join(dir, "sig/planted.rbs"), PLANTED_RBS)
      assert_equal [1, <<~TEXT, "6 diagnostics (55 in the baseline)\n"], Shop.sigfactory(dir, "check")
        app/services/planted.rb:5:16: [error] Order has no column nte. Did you mean note? #{ORDER_COLUMNS}
        app/services/planted.rb:6:39: [error] Order.customer_id takes Customer::Id, Integer, or String, not Order::Id.
        app/services/planted.rb:7:22: [error] LineItem has no association ordr. Did you mean order? (associations: order)
        app/services/planted.rb:8:19: [error] Customer has no column nmae. Did you mean name? (columns: id, name, email, preferences, settings, invite_token, created_at, updated_at)
        app/services/planted.rb:9:28: [error] Order has no column totl. Did you mean total? #{ORDER_COLUMNS}
        app/services/planted.rb:11:4: [error] Cannot find compatible overloading of method `+` of type `::Integer`
      TEXT

      # One more query on what Restock keeps untyped is one more than the
      # shelf holds, so it is printed though the call before it is not.
      restock = File.join(dir, "app/services/restock.rb")
      File.write(restock, File.read(restock).sub("\nend\n", "\n\n  def pending = @customer.orders.where(status: \"pending\")\nend\n"))
      assert_equal [1, <<~TEXT, "2 diagnostics (4 in the baseline)\n"], Shop.sigfactory(dir, "check", "app/services/restock.rb")
        app/services/restock.rb:16:26: [warning] Steep cannot check the call to `orders`: its receiver is untyped
        app/services/restock.rb:16:33: [warning] Steep cannot check the call to `where`: its receiver is untyped
      TEXT
    end
  end

  # The command takes the callbacks from the booted app, so it checks a
  # callback's block and method as code that runs before the row is
  # written, and says in the model's words why a column can be nil there.
  # The shelf holds such a read as it holds the checker's own findings,
  # because code that an app already has can hold many, and a check
  # prints the next one.
  def test_check_reads_a_callback_as_code_that_runs_before_the_row_is_written
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      item = File.join(dir, "app/models/line_item.rb")
      File.write(item, File.read(item).sub("  before_validation { self.sku = sku.to_s.strip }\n", "  before_validation do\n    self.sku = sku.strip\n  end\n"))
      in_block = "app/models/line_item.rb:15:19: [error] LineItem#sku can be nil here. This before_validation block runs before the record is saved. nil has no method strip.\n"
      assert_equal [1, in_block, "1 diagnostic\n"], Shop.sigfactory(dir, "check", "--no-baseline", "app/models/line_item.rb")
      assert_equal [0, "", "sigfactory: wrote .sigfactory/baseline.json\n0 diagnostics (56 in the baseline)\n"], Shop.sigfactory(dir, "baseline")

      File.write(item, File.read(item).sub("  def upcase_sku = self.sku = sku.to_s.upcase\n", "  def upcase_sku\n    self.sku = sku.upcase\n  end\n"))
      in_method = "app/models/line_item.rb:26:19: [error] LineItem#sku can be nil here. upcase_sku runs before the record is saved: it is a before_save callback. nil has no method upcase.\n"
      assert_equal [1, in_method, "1 diagnostic (56 in the baseline)\n"], Shop.sigfactory(dir, "check")
    end
  end

  # A method that no callback reaches is checked as a saved record's, so
  # a check says nothing in it. The check then counts what that let pass,
  # and `assumed` lists each place in the words a check would use if the
  # method ran before the row is written. A read that the check itself
  # reports, here in the before_save method, is not among them, and
  # neither is a method on one line, which can take no note.
# The lines of `assumed` on reads of a saved record, without the
# assumptions of the types the gem ships, which come first.
def saved_reads(result)
  status, out, err = result
  [status, out.lines.grep(/\Aapp\//).join, err.lines.grep_v(/ assumptions? of the types /).join]
end

def test_check_counts_the_reads_it_took_as_a_saved_records_and_assumed_lists_them
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      item = File.join(dir, "app/models/line_item.rb")
      assert_equal [0, "", "0 diagnostics\n"], Shop.sigfactory(dir, "check", "--no-baseline", "app/models/line_item.rb")
      # The types the gem ships come first, each with what it assumes; the
      # rest of this test reads the saved record lines alone.
      status, out, err = Shop.sigfactory(dir, "assumed")
      assert_equal 0, status
      assert_includes out, "ActionController::Metal#session: the controller runs inside a request that dispatch set, so flash and session reach a request; in a class body, in initialize, or on a controller made with new they raise\n"
      assert_equal "32 assumptions of the types sigfactory ships\n0 reads taken as reads of a saved record\n", err

      File.write(item, File.read(item).sub("  private\n", <<~RUBY.gsub(/^(?=.)/, "  ") + "\n  private\n"))
        def label
          sku.upcase
        end

        def short_label = sku.upcase
      RUBY
      one = "sigfactory: took 1 read as a read of a saved record; sigfactory assumed lists them\n"
      assert_equal [0, "", "0 diagnostics\n#{one}"], Shop.sigfactory(dir, "check", "--no-baseline", "app/models/line_item.rb")
      assert_equal [0, "", ""], Shop.sigfactory(dir, "check", "--no-baseline", "--json", "app/models/line_item.rb")
      row = "app/models/line_item.rb:18:8: LineItem#sku can be nil if label runs before the record is saved. nil has no method upcase.\n"
      assert_equal [0, row, "1 read taken as a read of a saved record\n"], saved_reads(Shop.sigfactory(dir, "assumed"))
      assert_equal [0, "", "0 reads taken as reads of a saved record\n"], saved_reads(Shop.sigfactory(dir, "assumed", "app/models/order.rb"))

      File.write(item, File.read(item).sub("  def upcase_sku = self.sku = sku.to_s.upcase\n", <<~RUBY.gsub(/^(?=.)/, "  ")))
        def upcase_sku
          self.sku = sku.upcase
        end

        def note_size
          Integer.sqrt(quantity) + order.note.size
        end
      RUBY
      status, out, err = Shop.sigfactory(dir, "check", "--no-baseline")
      assert_equal [1, "sigfactory: took 3 reads as reads of a saved record; sigfactory assumed lists them\n"], [status, err.lines.last]
      assert_includes out, "LineItem#sku can be nil here. upcase_sku runs before the record is saved: it is a before_save callback."
      status, out, err = Shop.sigfactory(dir, "assumed", "--json", "app/models/line_item.rb")
      rows = out.lines.map { JSON.parse(_1) }.reject { _1.key?("assumed") }
      assert_equal [0, "3 reads taken as reads of a saved record\n"], [status, err.lines.last]
      assert_equal [[18, "unsaved_read", "sku"], [34, nil, nil], [34, "unsaved_read", "order"]], rows.map { [_1["line"], _1["kind"], _1["name"]] }
      assert_equal "Cannot pass a value of type `(::Integer | nil)` as an argument of type `::int`", rows.fetch(1)["message"]
      assert_equal "LineItem#order can be nil if note_size runs before the record is saved. nil has no method note.", rows.fetch(2)["message"]
    end
  end

  # The booted app says a belongs_to is held only where its database
  # refuses a row without the target and nothing narrows the read. Each
  # association of the refund that is not held differs from a held one in
  # one way. optional: changes nothing, because it is a validation, and
  # the base class of a table that subclasses share reads every row.
  def test_a_belongs_to_is_held_where_the_database_refuses_a_row_without_its_target
    Dir.mktmpdir do |dir|
      Shop.copy(dir)
      schema = File.join(dir, "db/schema.rb")
      File.write(schema, File.read(schema).sub(/^end\n\z/, <<~RUBY))
          create_table "depots", force: :cascade do |t|
            t.boolean "open", null: false, default: true
          end

          create_table "refunds", force: :cascade do |t|
            t.integer "order_id", null: false
            t.integer "first_order_id", null: false
            t.integer "coupon_id", null: false
            t.integer "approved_order_id"
            t.integer "customer_id", null: false
            t.integer "payer_id", null: false
            t.integer "late_order_id", null: false
            t.integer "line_item_id", null: false
            t.integer "gift_coupon_id", null: false
            t.integer "depot_id", null: false
          end

          add_foreign_key "refunds", "orders"
          add_foreign_key "refunds", "orders", column: "first_order_id"
          add_foreign_key "refunds", "coupons"
          add_foreign_key "refunds", "orders", column: "approved_order_id"
          add_foreign_key "refunds", "orders", column: "payer_id"
          add_foreign_key "refunds", "orders", column: "late_order_id", deferrable: :deferred
          add_foreign_key "refunds", "line_items"
          add_foreign_key "refunds", "coupons", column: "gift_coupon_id"
          add_foreign_key "refunds", "depots"
        end
      RUBY
      File.write(File.join(dir, "app/models/depot.rb"), "class Depot < ApplicationRecord\n  default_scope { where(open: true) }\nend\n")
      File.write(File.join(dir, "app/models/refund.rb"), <<~RUBY)
        class Refund < ApplicationRecord
          belongs_to :order
          belongs_to :first_order, class_name: "Order", optional: true
          belongs_to :coupon
          # The key can be NULL.
          belongs_to :approved_order, class_name: "Order"
          # No foreign key.
          belongs_to :customer
          # A foreign key to another table than the target's.
          belongs_to :payer, class_name: "Customer"
          # The database checks the key at the end of the transaction.
          belongs_to :late_order, class_name: "Order"
          # The scope can hide the row.
          belongs_to :line_item, -> { where(quantity: 1) }
          # A subclass reads only the rows of its type.
          belongs_to :gift_coupon
          # The default scope can hide the row.
          belongs_to :depot
        end
      RUBY
      output, status = Open3.capture2e(Shop::UNBUNDLED, RbConfig.ruby, "bin/rails", "db:schema:load", chdir: dir, unsetenv_others: true)
      assert status.success?, output
      status, out, err = Shop.sigfactory(dir, "facts", "--json")
      assert_equal [0, ""], [status, err]
      refund = JSON.parse(out).fetch("models").find { _1.fetch("name") == "Refund" }
      assert_equal %w[order first_order coupon], refund.fetch("associations").select { _1.fetch("held") }.map { _1.fetch("name") }
    end
  end

  # An entry that no longer occurs is stale: check says so and passes,
  # and --frozen fails, so a shelf cannot outlive what it holds. A check
  # of some files judges only their entries.
  def test_a_stale_baseline_is_reported_and_fails_a_frozen_check
    Dir.mktmpdir do |dir|
      Shop.copy(dir)
      gone = %(    {"path":"app/models/order.rb","id":"Ruby::NoMethod","message":"Type `::Order` does not have method `staus`","count":2},\n)
      File.write(File.join(dir, ".sigfactory/baseline.json"), SHELF.sub(%(  "diagnostics": [\n), %(  "diagnostics": [\n#{gone})))
      stale = "sigfactory: .sigfactory/baseline.json holds 2 diagnostics that no longer occur; run sigfactory baseline\n"
      assert_equal [0, "", "#{stale}0 diagnostics (55 in the baseline)\n"], Shop.sigfactory(dir, "check")
      assert_equal [2, "", "#{stale}0 diagnostics (55 in the baseline)\n"], Shop.sigfactory(dir, "check", "--frozen")
      assert_equal [0, "", "#{stale}0 diagnostics (2 in the baseline)\n"], Shop.sigfactory(dir, "check", "app/models/order.rb")
      assert_equal [1, STEEP, "3 diagnostics\n"], Shop.sigfactory(dir, "check", "--no-baseline")

      File.write(File.join(dir, ".sigfactory/baseline.json"), "{")
      status, out, err = Shop.sigfactory(dir, "check")
      assert_equal [2, ""], [status, out]
      assert_match(%r{\Asigfactory: \.sigfactory/baseline\.json cannot be read \(not JSON .*\); run sigfactory baseline\n\z}, err)
    end
  end

  # Code, and a signature file that says something wrong of each kind
  # about it: what Steep compares (a def's arity, a class declared as a
  # module) and what only the booted app can answer. Order hands what it
  # does not answer to method_missing, so a method only that could answer
  # is not said to be missing.
  LIES = {
    "app/services/stockroom.rb" => <<~RUBY,
      # frozen_string_literal: true

      class Stockroom
        SHELVES = 3

        def self.open(name) = name
        private_class_method :open

        define_method(:restock) { |sku, quantity| [sku, quantity] }

        def count(sku) = sku.size

        protected

        def ledger = []
      end
    RUBY
    "app/services/stocktake.rb" => <<~RUBY,
      # frozen_string_literal: true

      module Stocktake
        module_function

        def tally(items) = items.size
      end
    RUBY
    "app/services/inventory.rb" => <<~RUBY,
      # frozen_string_literal: true

      module Inventory
      end
    RUBY
    "sig/stockroom.rbs" => <<~RBS
      class Stockroom < Checkout
        include Payments
        SHELVES: Integer
        AISLES: Integer
        def self.open: (String name) -> String
        def restock: (String sku) -> Array[String]
        def count: (String sku, ?Integer limit) -> Integer
        def ledger: () -> Array[untyped]
        def audit: () -> void
      end

      module Stocktake
        def tally: (Array[untyped] items) -> Integer
      end

      class Inventory
      end

      class Warehouse
        def stock: () -> Integer
      end

      class Order
        def wrapping: () -> String
      end
    RBS
  }.freeze

  DENIED = <<~TEXT
    sig/stockroom.rbs:1:18: [error] The signature declares class Stockroom < Checkout, but the app's Stockroom inherits from Object
    sig/stockroom.rbs:2:2: [error] The signature says Stockroom includes Payments, but the app's Stockroom does not include Payments
    sig/stockroom.rbs:4:2: [error] The signature declares the constant Stockroom::AISLES, but the app does not define Stockroom::AISLES
    sig/stockroom.rbs:5:2: [error] The signature declares Stockroom.open public, but the app's Stockroom.open is private
    sig/stockroom.rbs:6:15: [error] The signature lets Stockroom#restock take (String sku), but the app's Stockroom#restock needs 2 positional arguments
    sig/stockroom.rbs:7:13: [error] The signature lets Stockroom#count take (String sku, ?Integer limit), but the app's Stockroom#count takes at most 1 positional argument
    sig/stockroom.rbs:8:2: [error] The signature declares Stockroom#ledger public, but the app's Stockroom#ledger is protected
    sig/stockroom.rbs:9:2: [error] The signature declares Stockroom#audit, but the app's Stockroom has no instance method audit
    sig/stockroom.rbs:13:2: [error] The signature declares Stocktake#tally public, but the app's Stocktake#tally is private
    sig/stockroom.rbs:16:0: [error] The signature declares Inventory as a class, but the app's Inventory is a module
    sig/stockroom.rbs:19:0: [error] The signature declares class Warehouse, but the app defines no class or module Warehouse
  TEXT

  # The new files are new inputs, so the first check boots the copy; the
  # rest change a signature file alone and do not. A finding goes on the
  # shelf as any diagnostic sigfactory did not rewrite, and a fixed one
  # leaves the shelf stale.
  def test_check_names_what_the_apps_own_signatures_say_wrong
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      LIES.each { |path, text| File.write(File.join(dir, path), text) }
      assert_equal [1, <<~TEXT, "16 diagnostics\n"], Shop.sigfactory(dir, "check")
        #{STEEP.chomp}
        app/services/inventory.rb:3:7: [error] ::Inventory is declared as a class in RBS
        app/services/stockroom.rb:11:11: [error] Method parameters are incompatible with declaration `(::String, ?::Integer) -> ::Integer`
        #{DENIED.chomp}
      TEXT

      status, out, err = Shop.sigfactory(dir, "check", "--json", "sig/stockroom.rbs")
      assert_equal [1, ""], [status, err]
      assert_equal 11, out.lines.size
      assert_equal({ "path" => "sig/stockroom.rbs", "line" => 6, "column" => 15, "severity" => "error", "id" => "Sigfactory::FalseSignature",
                     "message" => "The signature lets Stockroom#restock take (String sku), but the app's Stockroom#restock needs 2 positional arguments" },
                   JSON.parse(out.lines.fetch(4)))

      assert_equal [0, "", "sigfactory: wrote .sigfactory/baseline.json\n0 diagnostics (68 in the baseline)\n"], Shop.sigfactory(dir, "baseline")
      signature = File.join(dir, "sig/stockroom.rbs")
      File.write(signature, File.read(signature).sub("  AISLES: Integer\n", ""))
      assert_equal [0, "", "sigfactory: .sigfactory/baseline.json holds 1 diagnostic that no longer occurs; run sigfactory baseline\n0 diagnostics (67 in the baseline)\n"],
                   Shop.sigfactory(dir, "check")
    end
  end

  # The shop's Restock keeps a customer in an instance variable and takes
  # an order as a parameter, its ReceiptPrinter takes them as parameters,
  # and no signature of the shop types any of them. What the code calls on
  # each narrows down which models it can be: ReceiptPrinter#heading's
  # customer to one, #lines's order to two, and #latest reassigns its
  # order, so nothing is said of it. The shop's own test reads a record
  # with `first!`, which no signature of Rails types here.
  def test_unchecked_names_each_query_sigfactory_could_not_check_and_why
    Dir.mktmpdir do |dir|
      Shop.copy(dir)
      assert_equal [0, <<~TEXT, "checked 21 of 28 query calls\n"], Shop.sigfactory(dir, "unchecked")
        app/services/restock.rb:10:33: where is not checked: @customer.orders is untyped; Restock declares no type for @customer; Coupon, Customer, and GiftCoupon answer orders
        app/services/restock.rb:12:37: pluck is not checked: order.line_items is untyped; order is a parameter of Restock#skus, and sigfactory's skeleton leaves it untyped; Customer, LineItem, and Order answer line_items
        test/models/order_test.rb:16:66: pluck is not checked: Order.where(status: "pending").first!.line_items is untyped; ActiveRecord::FinderMethods#first! returns untyped
        test/support/receipt_printer.rb:6:64: where is not checked: customer.orders is untyped; customer is a parameter of ReceiptPrinter#heading, and sigfactory's skeleton leaves it untyped; Customer is the only model that answers email and orders
        test/support/receipt_printer.rb:8:38: where is not checked: order.line_items is untyped; order is a parameter of ReceiptPrinter#lines, and sigfactory's skeleton leaves it untyped; LineItem and Order answer line_items and total
        test/support/receipt_printer.rb:8:57: pluck is not checked: order.line_items.where(quantity: 1) is untyped; order is a parameter of ReceiptPrinter#lines, and sigfactory's skeleton leaves it untyped; LineItem and Order answer line_items and total
        test/support/receipt_printer.rb:12:21: pluck is not checked: order.line_items is untyped; order is a local variable
      TEXT
      status, out, err = Shop.sigfactory(dir, "unchecked", "--json", "app/services/restock.rb", "test/support/receipt_printer.rb")
      assert_equal [0, "checked 2 of 8 query calls\n"], [status, err]
      assert_equal [
        { "path" => "app/services/restock.rb", "line" => 10, "column" => 33, "method" => "where", "receiver" => "@customer.orders",
          "kind" => "undeclared_instance_variable", "name" => "@customer", "owner" => "Restock",
          "calls" => ["orders"], "models" => %w[Coupon Customer GiftCoupon] },
        { "path" => "app/services/restock.rb", "line" => 12, "column" => 37, "method" => "pluck", "receiver" => "order.line_items",
          "kind" => "skeleton_parameter", "name" => "order", "owner" => "Restock#skus", "calls" => ["line_items"], "models" => %w[Customer LineItem Order] },
        { "path" => "test/support/receipt_printer.rb", "line" => 6, "column" => 64, "method" => "where", "receiver" => "customer.orders",
          "kind" => "skeleton_parameter", "name" => "customer", "owner" => "ReceiptPrinter#heading", "calls" => %w[email orders], "models" => ["Customer"] },
        { "path" => "test/support/receipt_printer.rb", "line" => 8, "column" => 38, "method" => "where", "receiver" => "order.line_items",
          "kind" => "skeleton_parameter", "name" => "order", "owner" => "ReceiptPrinter#lines", "calls" => %w[line_items total], "models" => %w[LineItem Order] },
        { "path" => "test/support/receipt_printer.rb", "line" => 8, "column" => 57, "method" => "pluck", "receiver" => "order.line_items.where(quantity: 1)",
          "kind" => "skeleton_parameter", "name" => "order", "owner" => "ReceiptPrinter#lines", "calls" => %w[line_items total], "models" => %w[LineItem Order] },
        { "path" => "test/support/receipt_printer.rb", "line" => 12, "column" => 21, "method" => "pluck", "receiver" => "order.line_items",
          "kind" => "local_variable", "name" => "order" }
      ], out.lines.map { JSON.parse(_1) }
    end
  end

  def test_a_removed_model_takes_its_facts_and_its_signature
    Shop.ruby!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      FileUtils.rm(File.join(dir, "app/models/gift_coupon.rb"))
      assert_equal [0, "removed sig/sigfactory/gift_coupon.rbs\n", ""], Shop.sigfactory(dir, "rbs")
      refute_includes Sigfactory::Facts.load(File.join(dir, ".sigfactory/facts.json")).models.map(&:name), "GiftCoupon"
      assert_equal [0, "", ""], Shop.sigfactory(dir, "rbs")
    end
  end

  def test_a_failed_boot_prints_the_apps_own_error
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      File.write(File.join(dir, "config/sigfactory.rb"), %(raise "the shop is closed"\n))
      status, out, err = Shop.sigfactory(dir, "facts")
      assert_equal [1, ""], [status, out]
      assert_includes err, "the shop is closed (RuntimeError)"
      assert err.end_with?("sigfactory: bin/rails runner failed while sigfactory read the app's models (exit 1)\n"), err
    end
  end
end

# The shop with an RBS collection installed: the same commands, type checked
# against the collection's signatures of Rails. These skip until the
# collection is installed under test/fixture/collection;
# SIGFACTORY_COLLECTION=required turns the skip into a failure.
class CollectedShopTest < Minitest::Test
  # With the collection's signatures, Steep also refuses the lambda a
  # scope of the concern runs on the including model's relation.
  STEEP = <<~TEXT
    app/models/concerns/labelled.rb:8:30: [error] Type `singleton(::ApplicationRecord)` does not have method `order`
    #{ShopTest::STEEP.chomp}
  TEXT

  def setup = Shop::Collection.require!(self)

  # The kept facts are the ones the booted shop gives once it has the
  # collection's two files and the collection installed.
  def test_the_booted_shop_with_the_collection_gives_the_kept_facts
    Shop.ruby!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      Shop::Collection.name_in(dir)
      status, out, err = Shop.sigfactory(dir, "facts", "--json")
      assert_equal [0, ""], [status, err]
      assert_equal File.read(File.join(Shop::Collection::DIR, "facts.json")), out
      # rbs reads the app with the same request, so it writes the same facts.
      FileUtils.rm(File.join(dir, ".sigfactory/facts.json"))
      assert_equal [0, ""], Shop.sigfactory(dir, "rbs").values_at(0, 2)
      assert_equal out, File.read(File.join(dir, ".sigfactory/facts.json"))
    end
  end

  def test_the_signatures_validate_against_the_collection
    Dir.mktmpdir do |dir|
      Shop.copy(dir, collection: true)
      assert_equal "", Shop.validation(dir)
    end
  end

  # An app that keeps its collection gets the same words for each planted
  # mistake, and one more diagnostic from the signatures of Rails.
  def test_check_names_each_planted_mistake_as_it_does_with_no_collection
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true, collection: true)
      assert_equal [1, STEEP, "4 diagnostics\n"], Shop.sigfactory(dir, "check", "--frozen")

      File.write(File.join(dir, "app/services/planted.rb"), ShopTest::PLANTED)
      File.write(File.join(dir, "sig/planted.rbs"), ShopTest::PLANTED_RBS)
      assert_equal [1, <<~TEXT, "9 diagnostics\n"], Shop.sigfactory(dir, "check")
        #{STEEP.chomp}
        app/services/planted.rb:5:16: [error] Order has no column nte. Did you mean note? #{ShopTest::ORDER_COLUMNS}
        app/services/planted.rb:6:39: [error] Order.customer_id takes Customer::Id, Integer, or String, not Order::Id.
        app/services/planted.rb:7:22: [error] LineItem has no association ordr. Did you mean order? (associations: order)
        app/services/planted.rb:8:19: [error] Customer has no column nmae. Did you mean name? (columns: id, name, email, preferences, settings, invite_token, created_at, updated_at)
        app/services/planted.rb:9:28: [error] Order has no column totl. Did you mean total? #{ShopTest::ORDER_COLUMNS}
      TEXT
    end
  end

  # With a collection, a class of a standard library that RBS ships
  # signatures for is the Steepfile's to name, so sigfactory writes no shape
  # for it and says which library to add.
  def test_a_class_of_a_standard_library_is_left_to_the_steepfile
    Shop.ruby!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true, collection: true)
      File.write(File.join(dir, "app/services/carrier_link.rb"), "require \"net/http\"\n\nclass CarrierLink < Net::HTTP\nend\n")
      assert_equal [0, "wrote sig/sigfactory/carrier_link.rbs\n", ""], Shop.sigfactory(dir, "rbs")
      status, out, err = Shop.sigfactory(dir, "untyped")
      assert_equal [0, ""], [status, err]
      assert_includes out, <<~TEXT
        CarrierLink superclass Net::HTTP: the signatures the app reads do not declare Net::HTTP, so sigfactory leaves it out
          fix: add library "net-http" to the Steepfile's target; RBS ships its signatures
      TEXT
    end
  end

  # Dropping the collection changes what the facts were read with, so the
  # next check boots the app again and writes the facts and the signatures
  # the shop with no collection has.
  def test_an_app_that_drops_its_collection_is_read_again
    Shop.ruby!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true, collection: true)
      [*Shop::Collection::FILES, ".gem_rbs_collection"].each { FileUtils.rm_f(File.join(dir, _1)) }
      assert_equal [1, ShopTest::STEEP, "3 diagnostics\n"], Shop.sigfactory(dir, "check")
      signatures = ->(root) { Dir.glob("sig/sigfactory/**/*.rbs", base: root).sort.to_h { [_1, File.read(File.join(root, _1))] } }
      assert_equal signatures.call(Shop::DIR), signatures.call(dir)
      assert_equal File.read(File.join(Shop::DIR, ".sigfactory/facts.json")), File.read(File.join(dir, ".sigfactory/facts.json"))
    end
  end

  def test_check_without_the_collection_says_so_and_checks_nothing
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true, collection: true)
      File.delete(File.join(dir, ".gem_rbs_collection"))
      assert_equal [2, "", "sigfactory: the RBS collection is not installed; run bundle exec rbs collection install\n"], Shop.sigfactory(dir, "check")
    end
  end

  # A gem whose own signatures declare Ractor a module, as an unfinished
  # `bundle gem` template does, keeps every signature from loading.
  def test_a_gem_that_declares_a_core_name_again_is_named_with_the_way_out
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true, collection: true)
      collection = File.join(dir, ".gem_rbs_collection")
      File.delete(collection)
      FileUtils.mkdir_p(File.join(collection, "stray/1.0"))
      Dir.children(Shop::Collection::INSTALLED).each { File.symlink(File.join(Shop::Collection::INSTALLED, _1), File.join(collection, _1)) }
      File.write(File.join(collection, "stray/1.0/stray.rbs"), "module Ractor\nend\n")
      lock = File.join(dir, "rbs_collection.lock.yaml")
      locked = YAML.load_file(lock)
      source = locked.fetch("gems").find { _1["name"] == "activesupport" }.fetch("source")
      stray = { "name" => "stray", "version" => "1.0", "source" => source.dup }
      locked["gems"] << stray
      File.write(File.join(collection, "stray/1.0/.rbs_meta.yaml"), YAML.dump(stray))
      File.write(lock, YAML.dump(locked))

      core = File.join(Gem.loaded_specs.fetch("rbs").full_gem_path, "core/ractor.rbs")
      assert_equal [2, "", "sigfactory: the gem stray and Ruby's own signatures both declare ::Ractor (#{collection}/stray/1.0/stray.rbs:1, #{core}:207), " \
                           "so the signatures cannot load; to leave stray's out, list it under gems: in rbs_collection.yaml with ignore: true and run rbs collection install\n"],
                   Shop.sigfactory(dir, "check")
    end
  end
end
