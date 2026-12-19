# frozen_string_literal: true

require "test_helper"

# The RBS the shop's facts give: the committed files are exactly what
# Signatures writes, and they validate. The shop has no RBS collection, so
# its signatures hold every class of Rails it leans on; `collected` is
# what the same shop gets with a collection, where the Rails signatures
# declare those classes and sigfactory writes around them.
class SignaturesTest < Minitest::Test
  def written = @written ||= Sigfactory::Signatures.of(Shop.facts, Shop.declarations, Shop.outlines)
  def collected = @collected ||= Sigfactory::Signatures.of(Shop::Collection.facts, Shop::Collection.declarations, Shop.outlines)
  def order = written.fetch("order.rbs")

  # What the signatures would be if the app's own files were these.
  def written_with(app, outlines: Shop.outlines, collection: false, facts: nil, contracts: [], untyped: false)
    Dir.mktmpdir do |dir|
      app.each { Probe.write(dir, _1, _2) }
      shop, library = collection ? [Shop::Collection.facts, Shop::Collection.library] : [Shop.facts, Shop.library]
      declared = Sigfactory::Declarations.read(dir, [library])
      next Sigfactory::Signatures.untyped(facts || shop, declared, outlines, contracts) if untyped

      Sigfactory::Signatures.of(facts || shop, declared, outlines, contracts)
    end
  end

  # What the signatures would be if the shop's test folder held only these
  # files.
  def written_from(*sources) = Sigfactory::Signatures.of(Shop.facts, Shop.declarations, sources.flat_map { Sigfactory::Outline.of(_1) })

  # The same for the shop with a collection.
  def collected_from(*sources) = Sigfactory::Signatures.of(Shop::Collection.facts, Shop::Collection.declarations, sources.flat_map { Sigfactory::Outline.of(_1) })

  # What the shop's own signature files declare over the core signatures
  # alone, as in an app with no RBS collection.
  def bare
    loader = RBS::EnvironmentLoader.new
    %w[date bigdecimal].each { loader.add(library: _1, version: nil) }
    Sigfactory::Declarations.read(Shop::DIR, [loader])
  end

  # In an app with no RBS collection, nothing declares the generic modules
  # and the alias that the Rails signatures have. A name that nothing
  # declares stops the checker at the signature, before it reads a line of
  # the app, so a model's signature names none of them. The columns stay
  # closed: where the alias stood, the classes it stands for are written.
  def test_a_model_names_nothing_of_rails_that_no_signature_declares
    order = Sigfactory::Signatures.of(Shop.facts, bare, Shop.outlines).fetch("order.rbs")
    refute_match(/ClassMethods\[|Relation::Methods|Arel::Nodes::t\b|HashWithIndifferentAccess\[/, order)
    assert_includes order, "  def self.statuses: () -> ::ActiveSupport::HashWithIndifferentAccess\n"
    assert_includes order, "class ::Order::ActiveRecord_Relation < ::ActiveRecord::Relation\n  include ::Enumerable[::Order]\n\n"
    assert_includes order, "  def self.sum: (:id | :customer_id | :coupon_id | :status | :total | :placed_at | :note | :created_at | :updated_at | :remark " \
                           "| ::String | ::Arel::Nodes::Node | ::Arel::Attributes::Attribute column) -> untyped\n"
    RBS::Parser.parse_signature(order)
  end

  # An app that names a collection and has not installed it yet gets the
  # signatures the collection fits, so the install rewrites none of them.
  # The facts of such an app hold no class outside it.
  def test_a_collection_that_is_named_and_not_there_is_written_for
    order = Sigfactory::Signatures.of(Shop.facts.with(outside: nil), bare, Shop.outlines).fetch("order.rbs")
    assert_includes order, "  extend ::ActiveRecord::Base::ClassMethods[::Order, (::Order::ActiveRecord_Relation | ::Order::ActiveRecord_AssociationRelation), ::Order::Id]\n"
    assert_includes order, "  def self.statuses: () -> ::ActiveSupport::HashWithIndifferentAccess[::String, untyped]\n"
    assert_includes order, "  include ::ActiveRecord::Relation::Methods[::Order, ::Order::Id]\n"
    assert_includes order, "| ::String | ::Arel::Nodes::t column) -> untyped\n"
  end

  def test_the_committed_signatures_are_what_the_facts_give
    committed = Dir.glob("**/*.rbs", base: File.join(Shop::DIR, "sig/sigfactory")).sort.to_h do |path|
      [path, File.read(File.join(Shop::DIR, "sig/sigfactory", path))]
    end
    # The shop runs the contracts the gem ships, as `sigfactory rbs` does.
    assert_equal committed, Sigfactory::Signatures.of(Shop.facts, Shop.declarations, Shop.outlines, Sigfactory::Contracts.shipped, calls: Shop.module_calls)
  end

  # With no collection, the signatures stand on Ruby's own alone: the core
  # and the standard libraries the booted shop said it can call.
  def test_the_signatures_validate_with_no_signature_of_rails
    Dir.mktmpdir do |dir|
      written.each { Probe.write(dir, File.join("sigfactory", _1), _2) }
      Shop.app_signatures.each { Probe.write(dir, File.join("app", File.basename(_1)), _2) }
      libraries = (Shop.facts.libraries&.loaded || []).flat_map { ["-r", _1] }
      out, status = Open3.capture2e(RbConfig.ruby, Gem.bin_path("rbs", "rbs"), *libraries, "-I", dir, "validate")
      assert status.success?, out
    end
  end

  def test_the_signatures_validate_against_the_rails_signatures
    Dir.mktmpdir do |dir|
      collected.each { Probe.write(dir, File.join("sigfactory", _1), _2) }
      Shop.app_signatures.each { Probe.write(dir, File.join("app", File.basename(_1)), _2) }
      FileUtils.cp(Shop::Collection::STUB, dir)
      out, status = Open3.capture2e(RbConfig.ruby, Gem.bin_path("rbs", "rbs"), "-r", "date", "-r", "bigdecimal", "-I", dir, "validate")
      assert status.success?, out
    end
  end

  def test_a_plain_class_is_written_as_its_files_define_it_without_what_the_app_declares
    assert_equal <<~RBS, written.fetch("shipping_quote.rbs")
      #{Sigfactory::Signatures::HEADER.chomp}
      class ::ShippingQuote
        prepend ::RoundedPrice

        RATES: untyped
        def carrier: () ?{ (?) -> untyped } -> untyped
        def initialize: (untyped parcel, ?untyped carrier, ?express: untyped) ?{ (?) -> untyped } -> void
        private def rate: (untyped zone) ?{ (?) -> untyped } -> untyped
        def self.cheapest: (untyped parcel, ?untyped carriers) ?{ (?) -> untyped } -> untyped
      end
    RBS
  end

  def test_a_data_class_takes_its_members_as_its_own_initialize_allows
    assert_equal <<~RBS, written.fetch("parcel.rbs")
      #{Sigfactory::Signatures::HEADER.chomp}
      class ::Parcel < ::Data
        def weight: () ?{ (?) -> untyped } -> untyped
        def zone: () ?{ (?) -> untyped } -> untyped
        def self.new: (untyped weight, ?untyped zone) ?{ (?) -> untyped } -> instance
                    | (weight: untyped, ?zone: untyped) ?{ (?) -> untyped } -> instance
        def self.`[]`: (untyped weight, ?untyped zone) ?{ (?) -> untyped } -> instance
                     | (weight: untyped, ?zone: untyped) ?{ (?) -> untyped } -> instance
        def self.members: () -> ::Array[::Symbol]
        def heavy?: () ?{ (?) -> untyped } -> untyped
        def initialize: (weight: untyped, ?zone: untyped) ?{ (?) -> untyped } -> void
      end
    RBS
  end

  # A class that prepends a module says so, and a concern that a class
  # prepends runs its prepended block on that class.
  def test_a_concern_runs_its_prepended_block_on_the_class_that_prepends_it
    assert_equal "class ::ShippingQuote\n  prepend ::RoundedPrice\n", written.fetch("shipping_quote.rbs").lines[1, 2].join
    assert_equal <<~RBS, written.fetch("rounded_price.rbs")
      #{Sigfactory::Signatures::HEADER.chomp}
      module ::RoundedPrice
        extend ::ActiveSupport::Concern

        def self.included: (?untyped base) ?{ () [self: singleton(::ShippingQuote)] -> untyped } -> untyped
        def self.prepended: (?untyped base) ?{ () [self: singleton(::ShippingQuote)] -> untyped } -> untyped
      end
    RBS
  end

  def test_a_concern_runs_its_included_block_on_the_class_that_includes_it
    assert_equal <<~RBS, written.fetch("labelled.rbs")
      #{Sigfactory::Signatures::HEADER.chomp}
      module ::Labelled : ::ApplicationRecord, ::Labelled::_Shared
        extend ::ActiveSupport::Concern

        def self.included: (?untyped base) ?{ () [self: singleton(::ApplicationRecord)] -> untyped } -> untyped
        def class: () -> (singleton(::ApplicationRecord) & ::Labelled::ClassMethods)
        def label: () ?{ (?) -> untyped } -> untyped
      end

      %a{implemented_by: ::Coupon, ::Customer}
      interface ::Labelled::_Shared
        def clear_id_change: () -> void
        def id?: () -> bool
        def id_before_type_cast: () -> untyped
        def id_for_database: () -> untyped
        def id_will_change!: () -> void
        def order_ids: () -> ::Array[::Order::Id]
        def order_ids=: (::Array[(::Order::Id | ::Integer | ::String)]) -> ::Array[::Order]?
        def orders=: (::Order::ActiveRecord_Associations_CollectionProxy | ::Order::ActiveRecord_Relation | ::Order::ActiveRecord_AssociationRelation | ::Array[::Order]) -> (::Order::ActiveRecord_Associations_CollectionProxy | ::Order::ActiveRecord_Relation | ::Order::ActiveRecord_AssociationRelation | ::Array[::Order])?
        def restore_id!: () -> void
      end
    RBS
    assert_includes written.fetch("customer.rbs"), "  include ::Labelled\n  extend ::Labelled::ClassMethods\n"
  end

  def test_a_superclass_generic_in_rbs_takes_untyped_parameters
    assert_includes written.fetch("payments/declined.rbs"), "class ::Payments::Declined < ::KeyError[untyped, untyped]\n"
    assert_includes written.fetch("dimensions.rbs"), "class ::Dimensions < ::Struct[untyped]\n"
    assert_equal "#{Sigfactory::Signatures::HEADER}module ::Payments\nend\n", written.fetch("payments.rbs")
  end

  # A method one of the app's own files declares is left out, and nothing
  # else is: taking the declaration away puts back that method alone.
  def test_what_the_app_declares_is_left_out_and_nothing_else
    without = written_with(Shop.app_signatures.except("sig/order.rbs", "sig/shipping_quote.rbs"))
    assert_equal ["  def summary: () ?{ (?) -> untyped } -> untyped\n"], without.fetch("order.rbs").lines - order.lines
    assert_equal [], order.lines - without.fetch("order.rbs").lines
    assert_equal ["  def price: (*untyped extras, zone: untyped, ?insured: untyped, **untyped surcharges) ?{ (?) -> untyped } -> untyped\n"],
                 without.fetch("shipping_quote.rbs").lines - written.fetch("shipping_quote.rbs").lines
    assert_equal written.keys, without.keys
  end

  # A class the app declares in full needs no file of sigfactory's.
  def test_a_class_the_app_declares_whole_gets_no_file
    refute written.key?("checkout.rbs")
    assert_includes written_with(Shop.app_signatures.except("sig/checkout.rbs")).fetch("checkout.rbs"),
                    "  def place: (untyped sku, untyped quantity, untyped price) ?{ (?) -> untyped } -> untyped\n"
  end

  def test_an_attribute_reads_one_type_and_takes_another
    # An enum reads nil for a value the database holds that it does not name.
    assert_includes order, "  %a{pure} def status: () -> (\"pending\" | \"paid\" | \"shipped\")?\n"
    assert_includes order, "  def status=: ((\"pending\" | \"paid\" | \"shipped\" | :pending | :paid | :shipped)) -> " \
                           "(\"pending\" | \"paid\" | \"shipped\" | :pending | :paid | :shipped)\n"
    assert_includes order, "  %a{pure} def placed_at: () -> ::ActiveSupport::TimeWithZone?\n"
    assert_includes order, "  %a{pure} def coupon_id: () -> ::Integer?\n"
    assert_includes order, "  def self.find: ((::Order::Id | ::Integer | ::String) id) -> ::Order\n"
  end

  # The database holds a NOT NULL column to a value once the row is
  # written. A record from new has no row yet, so it is the model with an
  # interface where each such reader can be nil. A column that can be
  # null reads the same either way and is not in it, and so is an enum's,
  # which reads nil for a value it does not name. One with a default, such
  # as the total, is in it: the default is what a new order reads until
  # something assigns, and new takes nil from its caller.
  def test_a_record_from_new_reads_nil_where_a_saved_one_does_not
    assert_includes order, "  def customer_id: () -> ::Customer::Id\n"
    assert_includes order, <<~RBS
      %a{implemented_by: ::Order}
      interface ::Order::_Unsaved
        %a{pure} def id: () -> ::Order::Id?
        %a{pure} def customer_id: () -> ::Customer::Id?
        %a{pure} def total: () -> ::Money?
        %a{pure} def created_at: () -> ::ActiveSupport::TimeWithZone?
        %a{pure} def updated_at: () -> ::ActiveSupport::TimeWithZone?
      end
    RBS
    assert_match(/^  def self\.new: .* -> \(::Order & ::Order::_Unsaved\)$/, order)
    assert_match(/^  def self\.find_or_initialize_by: .* -> \(::Order & ::Order::_Unsaved\)$/, order)
    assert_match(/^  def build: .* -> \(::Order & ::Order::_Unsaved\)$/, order)
  end

  # first_or_initialize gives new's record when the query finds none, and
  # first_or_create gives create's, which save may not have written, so
  # both may be unsaved. So may first_or_create!: create! raises when save
  # fails, but an after_create that raises ActiveRecord::Rollback ends the
  # save without an error, and the record stays unsaved.
  def test_first_or_initialize_and_first_or_create_may_give_an_unsaved_record
    unsaved = ->(name) { /^  def #{Regexp.escape(name)}: .*\n(?:\s+\|.*\n)*?\s+\|.* -> \(::Order & ::Order::_Unsaved\)\n/ }
    %w[self.first_or_initialize self.first_or_create self.first_or_create! first_or_initialize first_or_create].each do |name|
      assert_match unsaved.(name), order
    end
  end

  # The database refuses a line item whose order_id is NULL or names no
  # order, so a saved line item reads an order, and the record that may
  # not be saved reads one or nil. Assigning still takes nil. The orders
  # have no foreign key to the customers, so that reader keeps its nil.
  def test_a_belongs_to_the_database_holds_reads_its_record_once_saved
    item = written.fetch("line_item.rbs")
    assert_includes item, "  def order: () -> ::Order\n  def order=: (::Order?) -> ::Order?\n"
    assert_match(/^interface ::LineItem::_Unsaved\n(  .*def .*\n)*  %a\{pure\} def order: \(\) -> ::Order\?\n/, item)
    assert_includes order, "  %a{pure} def customer: () -> ::Customer?\n"
    refute_match(/^interface ::Order::_Unsaved\n(  .*def .*\n)*  .*def customer:/, order)
  end

  # create saves, and its block still runs before the row is written. The
  # record create! gives may be unsaved too, where an after_create raises
  # ActiveRecord::Rollback.
  def test_a_block_takes_the_record_before_its_row_is_written
    assert_match(/^  def self\.create!: .*\n +\| \(\{ .* \} attributes\) \?\{ \(::Order & ::Order::_Unsaved\) -> void \} -> \(::Order & ::Order::_Unsaved\)\n +\| \(::Hash\[::String, untyped\] attributes\) \?\{ \(::Order & ::Order::_Unsaved\) -> void \} -> \(::Order & ::Order::_Unsaved\)$/, order)
  end

  # A braced Hash literal is one positional argument to the checker, and the
  # same call as keywords to these methods: a record names the same keys.
  def test_a_braced_hash_meets_a_record_of_the_keyword_arm
    either = "(::Order::ActiveRecord_Relation | ::Order::ActiveRecord_AssociationRelation)"
    keywords = order[/^  def self\.where: .*\n +\| \((\?id: .*)\) -> #{Regexp.escape(either)}$/, 1]
    assert_includes order, "\n                | ({ #{keywords} } conditions) -> #{either}\n"
  end

  # A collection with disable_joins reads through a relation of the
  # target's own class for it, never the association relation, so its
  # queries and the target's class queries are untyped; the plain relation
  # keeps its type.
  def test_a_collection_with_disable_joins_leaves_the_target_queries_untyped
    facts = Shop.facts.then do |shop|
      shop.with(models: shop.models.map { |model| model.with(associations: model.associations.map { _1.name == "line_items" ? _1.with(disable_joins: true) : _1 }) })
    end
    line_item = Sigfactory::Signatures.of(facts, Shop.declarations, Shop.outlines).fetch("line_item.rbs")
    proxy = line_item[/^class ::LineItem::ActiveRecord_Associations_CollectionProxy .*?^end$/m]
    relation = line_item[/^class ::LineItem::ActiveRecord_Relation .*?^end$/m]
    assert_includes proxy, "  def none: () -> untyped\n"
    assert_includes proxy, "| (::String sql, *untyped binds) -> untyped\n"
    assert_includes line_item, "  def self.where: () -> (::Object & ::LineItem::_WhereChain)\n"
    assert_match(/^ +\| \(::String sql, \*untyped binds\) -> untyped$/, line_item[/^  def self\.where: .*?^  def /m])
    assert_includes relation, "| (::String sql, *untyped binds) -> ::LineItem::ActiveRecord_Relation\n"
    assert_includes written.fetch("line_item.rbs")[/^class ::LineItem::ActiveRecord_Associations_CollectionProxy .*?^end$/m], "| (::String sql, *untyped binds) -> ::LineItem::ActiveRecord_AssociationRelation\n"
    # The class's in_batches yields the relation in scope, which a shipped
    # contract names; with disable_joins it is another class.
    shipped = Sigfactory::Contracts.shipped
    assert_match(/^  def self\.in_batches: .*ActiveRecord_AssociationRelation/, Sigfactory::Signatures.of(Shop.facts, Shop.declarations, Shop.outlines, shipped).fetch("line_item.rbs"))
    assert_includes Sigfactory::Signatures.of(facts, Shop.declarations, Shop.outlines, shipped).fetch("line_item.rbs"),
                    "  def self.in_batches: (*untyped, **untyped) #{Sigfactory::Signatures::LIBRARY_BLOCK} -> untyped\n"
  end

  # A sentence the app withdraws takes its contract's types away, and the
  # registry's types of the same methods with them: they stand on the
  # same bodies, so the methods stay untyped, with the sentence.
  def test_a_withdrawn_contract_leaves_its_methods_untyped
    shipped = Sigfactory::Contracts.shipped
    sentence = shipped.find { _1.name.start_with?("activerecord/record_finders") }.assumed.first
    withdrawn, unknown = Sigfactory::Contracts.withdraw(shipped, [sentence])
    assert_empty unknown
    relation = ->(files) { files.fetch("order.rbs")[/^class ::Order::ActiveRecord_Relation .*?^end$/m] }
    assert_includes relation.(Sigfactory::Signatures.of(Shop.facts, Shop.declarations, Shop.outlines, shipped)), "  def first: () -> ::Order? | (::Integer) -> ::Array[::Order]\n"
    files = Sigfactory::Signatures.of(Shop.facts, Shop.declarations, Shop.outlines, withdrawn)
    assert_includes relation.(files), "  def first: (*untyped, **untyped) #{Sigfactory::Signatures::LIBRARY_BLOCK} -> untyped\n"
    assert_match(/^  def self\.first: \(\*untyped, \*\*untyped\) .* -> untyped$/, files.fetch("order.rbs"))
    refute_match(/^  def (self\.)?first: \(\) -> ::Order\?/, files.fetch("order.rbs"))
    left = Sigfactory::Signatures.untyped(Shop.facts, Shop.declarations, Shop.outlines, withdrawn)
    reason = left.find { _1 == "Order::ActiveRecord_Relation" && _2.subject == "method first" }&.last&.reason
    assert_equal "sigfactory types it only on assumptions, and config/sigfactory.rb says that #{sentence.inspect} does not hold, so it stays untyped", reason
  end

  def test_a_scoped_association_runs_its_lambda_on_the_target_relation
    customer = written.fetch("customer.rbs")
    # The orders extend a module, so the macro takes a block too.
    assert_includes customer, "  def self.has_many: (:orders, ^() [self: ::Order::ActiveRecord_Relation] -> untyped, **untyped) ?{ () -> untyped } -> void\n" \
                              "                   | ...\n"
    assert_includes customer, "  def self.has_one: (:last_order, ^() [self: ::Order::ActiveRecord_Relation] -> untyped, **untyped) -> void\n"
  end

  # The generic module of the Rails signatures is named only where a
  # collection declares it.
  def test_each_model_has_a_relation_and_a_collection_proxy
    assert_includes order, "class ::Order::ActiveRecord_Relation < ::ActiveRecord::Relation\n  include ::Enumerable[::Order]\n\n"
    assert_includes order, "class ::Order::ActiveRecord_Associations_CollectionProxy < ::ActiveRecord::Associations::CollectionProxy\n"
    assert_includes collected.fetch("order.rbs"), "class ::Order::ActiveRecord_Relation < ::ActiveRecord::Relation\n" \
                                                  "  include ::Enumerable[::Order]\n" \
                                                  "  include ::ActiveRecord::Relation::Methods[::Order, ::Order::Id]\n"
    assert_includes collected.fetch("order.rbs"), "class ::Order::ActiveRecord_Associations_CollectionProxy < ::ActiveRecord::Associations::CollectionProxy\n"
  end

  def test_reflect_records_what_the_keyword_lists_leave_out
    require "sigfactory/reflect"
    assert_equal Sigfactory::Signatures::KEYWORD, Sigfactory::Reflect::KEYWORD
  end

  def test_a_class_of_single_table_inheritance_stands_on_its_parent
    assert_includes written.fetch("gift_coupon.rbs"), "class ::GiftCoupon < ::Coupon\n  def class: () -> singleton(::GiftCoupon)\n"
    assert_includes collected.fetch("gift_coupon.rbs"), "class ::GiftCoupon < ::Coupon\n" \
                                                        "  extend ::ActiveRecord::Base::ClassMethods[::GiftCoupon, (::GiftCoupon::ActiveRecord_Relation | ::GiftCoupon::ActiveRecord_AssociationRelation), ::Integer]\n"
  end

  # The shop's test folder is checked, and the autoloaders never load it,
  # so its classes come from its source.
  def test_a_class_the_autoloaders_do_not_load_is_written_from_its_source
    assert_equal <<~RBS, written.fetch("receipt_printer.rbs")
      #{Sigfactory::Signatures::HEADER.chomp}
      class ::ReceiptPrinter
        def heading: (untyped customer) ?{ (?) -> untyped } -> untyped
        def latest: (untyped order) ?{ (?) -> untyped } -> untyped
        def lines: (untyped order) ?{ (?) -> untyped } -> untyped
      end
    RBS
    assert_equal "#{Sigfactory::Signatures::HEADER}class ::OrderTest < ::ActiveSupport::TestCase\nend\n", written.fetch("order_test.rbs")
  end

  # The Rails signatures give a test's blocks no self, so Steep would read
  # every assertion in them as a call on the class. With no collection the
  # test case is written whole, with the same three lines in it.
  def test_the_blocks_of_a_test_run_on_the_test
    blocks = <<~RBS.gsub(/^/, "  ")
      def self.test: (untyped name) ?{ () [self: instance] -> untyped } -> untyped
      def self.setup: (*untyped) ?{ () [self: instance] -> untyped } -> untyped
      def self.teardown: (*untyped) ?{ () [self: instance] -> untyped } -> untyped
    RBS
    assert_equal <<~RBS, collected.fetch("active_support/test_case.rbs")
      #{Sigfactory::Signatures::HEADER.chomp}
      class ::ActiveSupport::TestCase
      #{blocks.chomp}
        def regular: (?untyped name) ?{ (?) -> untyped } -> untyped
      end
    RBS
    assert_includes collected_from("class CartTest < ActiveSupport::TestCase\nend\n").fetch("active_support/test_case.rbs"),
                    "  def self.test: (untyped name) ?{ () [self: instance] -> untyped } -> untyped\n"
    whole = written.fetch("active_support/test_case.rbs")
    assert_includes whole, "class ::ActiveSupport::TestCase < ::Minitest::Test\n"
    assert_includes whole, blocks
    assert_includes whole, "  def regular: (?untyped name) ?{ (?) -> untyped } -> untyped\n"
    assert_includes written_from("class CartTest < ActiveSupport::TestCase\nend\n").fetch("active_support/test_case.rbs"), blocks
  end

  # Code that neither reopens the test case nor subclasses it runs no test
  # block, and a block method the app declares keeps the app's type. The
  # shop with a collection shows it: there the test case is the Rails
  # signatures' to declare.
  def test_the_blocks_are_left_as_they_are_where_no_test_needs_them
    refute collected_from("class Printer\nend\n").key?("active_support/test_case.rbs")
    declared = written_with({ "sig/test_case.rbs" => "class ActiveSupport::TestCase\n  def self.test: (String name) { () -> void } -> void\nend\n" },
                            outlines: Sigfactory::Outline.of("class CartTest < ActiveSupport::TestCase\nend\n"), collection: true)
    assert_equal <<~RBS, declared.fetch("active_support/test_case.rbs")
      #{Sigfactory::Signatures::HEADER.chomp}
      class ::ActiveSupport::TestCase
        def self.setup: (*untyped) ?{ () [self: instance] -> untyped } -> untyped
        def self.teardown: (*untyped) ?{ () [self: instance] -> untyped } -> untyped
      end
    RBS
  end

  # An integration test answers the route helpers through its session and a
  # system test through a proxy, and neither includes them, so no fact says
  # so. A test of the app's that subclasses one inherits them.
  ROUTED_TESTS = { "sig/tests.rbs" => "class ActionDispatch::IntegrationTest < ActiveSupport::TestCase\nend\nclass ActionDispatch::SystemTestCase < ActiveSupport::TestCase\nend\n" }.freeze
  ROUTED_OUTLINES = <<~RUBY
    class CheckoutTest < ActionDispatch::IntegrationTest
    end
    class BrowserTest < ActionDispatch::SystemTestCase
    end
    class CartBrowserTest < BrowserTest
    end
    class CartTest < ActiveSupport::TestCase
    end
  RUBY

  # The shop's facts, as an app answers that has loaded the system test
  # case with the bodies sigfactory checked.
  def with_system_tests
    Shop.facts.with(bodies: Shop.facts.bodies.map { _1.key.start_with?("ActionDispatch::SystemTestCase#") ? _1.with(state: "active", detail: nil) : _1 })
  end

  def test_an_integration_test_and_a_system_test_answer_the_route_helpers
    files = written_with(ROUTED_TESTS, outlines: Sigfactory::Outline.of(ROUTED_OUTLINES), facts: with_system_tests, contracts: Sigfactory::Contracts.shipped)
    helpers = "  include ::Sigfactory::RoutePathHelpers\n  include ::Sigfactory::RouteUrlHelpers\n  include ::Sigfactory::RoutePolymorphicHelpers\n  include ::Sigfactory::RouteMountedHelpers\n"
    assert_equal "#{Sigfactory::Signatures::HEADER}class ::CheckoutTest < ::ActionDispatch::IntegrationTest\n#{helpers}end\n", files.fetch("checkout_test.rbs")
    assert_equal "#{Sigfactory::Signatures::HEADER}class ::BrowserTest < ::ActionDispatch::SystemTestCase\n#{helpers}end\n", files.fetch("browser_test.rbs")
    assert_equal "#{Sigfactory::Signatures::HEADER}class ::CartBrowserTest < ::BrowserTest\nend\n", files.fetch("cart_browser_test.rbs")
    assert_equal "#{Sigfactory::Signatures::HEADER}class ::CartTest < ::ActiveSupport::TestCase\nend\n", files.fetch("cart_test.rbs")
  end

  # A class that mixes in the integration runner, itself or through a
  # module, answers the route helpers through its session, as a request
  # spec group does; one that mixes in another module does not.
  def test_a_class_that_mixes_in_the_integration_runner_answers_the_route_helpers
    outlines = Sigfactory::Outline.of(<<~RUBY)
      module Steps
        include ActionDispatch::Integration::Runner
      end
      class CheckoutSteps < Object
        include ActionDispatch::Integration::Runner
      end
      class CartSteps < Object
        include Steps
      end
      class PlainSteps < Object
        include Comparable
      end
    RUBY
    runner = { "sig/runner.rbs" => "module ActionDispatch\n  module Integration\n    module Runner\n    end\n  end\nend\n" }
    files = written_with(runner, outlines:, contracts: Sigfactory::Contracts.shipped)
    assert_includes files.fetch("checkout_steps.rbs"), "include ::Sigfactory::RoutePathHelpers"
    assert_includes files.fetch("cart_steps.rbs"), "include ::Sigfactory::RoutePathHelpers"
    refute_includes files.fetch("plain_steps.rbs"), "RoutePathHelpers"
    files = written_with(runner, outlines:)
    refute_includes files.fetch("checkout_steps.rbs"), "RoutePathHelpers"
  end

  # Where the app holds another body of a method on the way, or none of
  # the contract, a test answers no route helper, and the reason says why.
  def test_a_test_answers_the_route_helpers_only_where_its_contract_stands
    outlines = Sigfactory::Outline.of(ROUTED_OUTLINES)
    changed = with_system_tests.then { |facts| facts.with(bodies: facts.bodies.map { _1.key == "ActionDispatch::SystemTestCase#url_helpers@0" ? _1.with(digest: "0" * 64) : _1 }) }
    files = written_with(ROUTED_TESTS, outlines:, facts: changed, contracts: Sigfactory::Contracts.shipped)
    assert_includes files.fetch("checkout_test.rbs"), "include ::Sigfactory::RoutePathHelpers"
    assert_equal "#{Sigfactory::Signatures::HEADER}class ::BrowserTest < ::ActionDispatch::SystemTestCase\nend\n", files.fetch("browser_test.rbs")
    left = written_with(ROUTED_TESTS, outlines:, facts: changed, contracts: Sigfactory::Contracts.shipped, untyped: true)
    reason = left.find { _1 == "BrowserTest" && _2.subject == "route helpers" }&.last&.reason
    assert_equal "sigfactory gives the route helpers to a test below ActionDispatch::SystemTestCase only while " \
                 "ActionDispatch::SystemTestCase#url_helpers of actionpack is the method it checked, " \
                 "and here the app's actionpack 8.1.4.1 has a body of that method that sigfactory has not checked", reason
    files = written_with(ROUTED_TESTS, outlines:, facts: with_system_tests)
    refute_includes files.fetch("checkout_test.rbs"), "include ::Sigfactory::RoutePathHelpers"
  end

  # A declared module that a library mixes into its own class is written
  # where the signatures leave the mixin out, but not where they write it,
  # even through a module they mix in, and not where its self type might
  # not hold.
  def test_a_declared_module_the_signatures_do_not_mix_in_is_mixed_in
    base = ->(files) { written_with(files, collection: true).fetch("active_record/base.rbs") }
    mixin = "  include ::GlobalID::Identification\n"
    assert_includes base.({ "sig/gid.rbs" => "module GlobalID\n  module Identification\n  end\nend\n" }), mixin
    refute_includes base.({ "sig/gid.rbs" => "module GlobalID\n  module Identification\n  end\nend\nmodule Ids\n  include GlobalID::Identification\nend\nclass ActiveRecord::Base\n  include Ids\nend\n" }), mixin
    refute_includes base.({ "sig/gid.rbs" => "module GlobalID\n  module Identification : BasicObject\n  end\nend\n" }), mixin
  end

  # Reflect read a class the autoloaders load from Ruby itself, so its shape
  # stays, and a test that reopens it adds what the class did not have.
  def test_a_class_the_facts_hold_keeps_its_shape_and_gains_what_only_the_source_defines
    quote = written_from(<<~RUBY).fetch("shipping_quote.rbs")
      class ShippingQuote
        RETRIES = 3
        def carrier(fast) = fast
        def stub_rate(zone) = zone
      end
    RUBY
    assert_equal ["  RETRIES: untyped\n", "  def stub_rate: (untyped zone) ?{ (?) -> untyped } -> untyped\n"],
                 quote.lines - written.fetch("shipping_quote.rbs").lines
    assert_equal [], written.fetch("shipping_quote.rbs").lines - quote.lines
  end

  # A name means the innermost class or module around it that exists, as
  # Ruby looks it up, and one that no signature knows is left out.
  def test_a_written_name_means_the_innermost_class_that_exists
    files = written_from(<<~RUBY)
      module Payments
        class TestCharge < CardCharge
          include Labelled
        end
      end

      class StubQuote < Unknown::Quote
      end
    RUBY
    assert_equal "#{Sigfactory::Signatures::HEADER}class ::Payments::TestCharge < ::Payments::CardCharge\n  include ::Labelled\nend\n",
                 files.fetch("payments/test_charge.rbs")
    assert_equal "#{Sigfactory::Signatures::HEADER}class ::StubQuote\nend\n", files.fetch("stub_quote.rbs")
    assert_equal [["StubQuote", Sigfactory::Facts::Untyped.new(
      subject: "superclass Unknown::Quote", reason: "the signatures the app reads do not declare Unknown::Quote, so sigfactory leaves it out",
      fix: "declare it in a signature file under sig/", library: nil
    )]], Sigfactory::Signatures.untyped(Shop.facts, Shop.declarations, Sigfactory::Outline.of("class StubQuote < Unknown::Quote\nend\n"))
      .select { _1.first == "StubQuote" }
  end

  # A signature of a library may declare a class of the library as a module.
  # RBS refuses a class that inherits from a module, and the checker then
  # reads nothing, so the class is written with no superclass.
  def test_a_superclass_that_a_signature_declares_as_a_module_is_left_out
    outlines = Sigfactory::Outline.of("class StubQuote < Unknown::Quote\nend\n")
    Dir.mktmpdir do |dir|
      Shop.app_signatures.merge("sig/unknown.rbs" => "module Unknown\n  module Quote\n  end\nend\n").each { Probe.write(dir, _1, _2) }
      declared = Sigfactory::Declarations.read(dir, [Shop.library])
      assert_equal "#{Sigfactory::Signatures::HEADER}class ::StubQuote\nend\n", Sigfactory::Signatures.of(Shop.facts, declared, outlines).fetch("stub_quote.rbs")
      assert_equal [["StubQuote", Sigfactory::Facts::Untyped.new(
        subject: "superclass Unknown::Quote",
        reason: "a signature the app reads declares Unknown::Quote as a module, and a class cannot inherit from a module in RBS, so sigfactory leaves it out",
        fix: nil, library: nil
      )]], Sigfactory::Signatures.untyped(Shop.facts, declared, outlines).select { _1.first == "StubQuote" }
    end
  end

  # Two files that define one method in two ways leave which one wins to
  # the order they load in, which the text does not say.
  def test_a_method_two_files_define_differently_takes_anything
    files = written_from(<<~RUBY, <<~SECOND)
      class Ledger
        def total(year) = year
        def rows = []
      end
    RUBY
      class Ledger
        private

        def total(year, month) = month
        def rows = []
      end
    SECOND
    assert_equal <<~RBS, files.fetch("ledger.rbs")
      #{Sigfactory::Signatures::HEADER.chomp}
      class ::Ledger
        def rows: () ?{ (?) -> untyped } -> untyped
        def total: (*untyped, **untyped) ?{ (?) -> untyped } -> untyped
      end
    RBS
  end

  # Rails picks a view test's helper as ConstantLookup does: the test's
  # name with "Test" cut off, then each part dropped from the end, the
  # first that is a module; or the module `tests` names, and none where
  # `tests` names it in a way the text does not settle.
  def test_a_view_test_takes_the_helper_rails_picks
    modules = %w[Admin::MoneyHelper MoneyHelper Admin]
    known = ->(name) { modules.include?(name) || name == "Admin::Order" }
    module_named = ->(name) { modules.include?(name) }
    helper = lambda do |text|
      outline = Sigfactory::Outline.of(text).find { _1.superclass } or flunk text
      Sigfactory::Signatures.helper_under_test(outline, known, module_named)
    end
    assert_equal "Admin::MoneyHelper", helper.call("module Admin\n  class MoneyHelperTest < ActionView::TestCase\n  end\nend\n")
    assert_equal "MoneyHelper", helper.call("class MoneyHelperTest < ActionView::TestCase\nend\n")
    assert_equal "Admin", helper.call("class Admin::OrderTest < ActionView::TestCase\nend\n")
    assert_nil helper.call("class ReceiptsTest < ActionView::TestCase\nend\n")
    assert_equal "MoneyHelper", helper.call("class PricesTest < ActionView::TestCase\n  tests MoneyHelper\nend\n")
    assert_nil helper.call("class PricesTest < ActionView::TestCase\n  tests :money\nend\n")
    assert_nil helper.call("class PricesTest < ActionView::TestCase\n  tests Admin::Order\nend\n")
  end

  def test_an_empty_reference_has_no_constant_to_look_up
    reference = Sigfactory::Outline::Reference.new(path: "", nesting: ["Store"])
    assert_equal "", Sigfactory::Signatures.resolve(reference, ->(name) { flunk "looked up #{name.inspect}" })
  end

  # The facts name a model's nearest superclass that is the app's or that
  # a signature declares, so they skip a library's class that no signature
  # declares. Once the booted app described that class as one outside the
  # app, the model stands on it, as its file says: a concern the model
  # includes may be written for that class.
  def test_a_model_stands_on_a_library_class_the_booted_app_described
    shelf = Shop.facts.outside.find { _1.library.nil? }.namespace.with(name: "Ledger::Record", kind: "class", superclass: "ApplicationRecord")
    under = ->(facts) { facts.with(namespaces: facts.namespaces.map { _1.name == "Comment" ? _1.with(superclass: "Ledger::Record") : _1 }) }
    skipped = Sigfactory::Signatures.of(under.(Shop.facts), Shop.declarations, Shop.outlines)
    assert_includes skipped.fetch("comment.rbs"), "class ::Comment < ::ApplicationRecord\n"

    described = under.(Shop.facts.with(outside: Shop.facts.outside + [Sigfactory::Facts::Outside.new(library: "ledger", namespace: shelf)]))
    written = Sigfactory::Signatures.of(described, Shop.declarations, Shop.outlines)
    assert_includes written.fetch("comment.rbs"), "class ::Comment < ::Ledger::Record\n"
    assert_includes written.fetch("ledger/record.rbs"), "class ::Ledger::Record < ::ApplicationRecord\n"
  end

  def test_only_a_standard_library_warrants_a_steepfile_entry
    namespace = Shop.facts.outside.find { _1.library.nil? }.namespace
    facts = Shop.facts.with(outside: [
      Sigfactory::Facts::Outside.new(library: nil, namespace: namespace.with(name: "RemoteService")),
      Sigfactory::Facts::Outside.new(library: "net-http", namespace: namespace.with(name: "Net::HTTP"))
    ])
    assert_equal ["net-http"], Sigfactory::Signatures.standard_libraries(facts, Shop.declarations)
    reports = Sigfactory::Signatures.untyped(facts, Shop.declarations).to_h
    assert_equal "methods", reports.fetch("RemoteService").subject
    standard = reports.fetch("Net::HTTP")
    assert_equal "library net-http", standard.subject
    assert_equal %(add library "net-http" to the Steepfile's target; RBS ships its signatures), standard.fix
  end

  def test_a_mounted_helper_declared_by_the_app_is_left_to_the_app
    routes = written.fetch("_route_helpers.rbs")
    assert_includes routes, "module ::Sigfactory::RouteMountedHelpers\n  def main_app: () -> (::Sigfactory::RoutePathHelpers & ::Sigfactory::RouteUrlHelpers)\nend"
    app = { "sig/receipt_link.rbs" => "class ReceiptLink\n  def main_app: () -> ReceiptLink\nend\n" }
    routes = written_with(app).fetch("_route_helpers.rbs")
    assert_includes routes, "module ::Sigfactory::RouteMountedHelpers\nend"
    refute_includes routes, "def main_app:"
    RBS::Parser.parse_signature(routes)
  end

  # The route interfaces are shared by every class that includes them, so
  # a method of the same name on a class that does not include them takes
  # no helper from the others. Where the helpers meet the app's method, in
  # the including class or in an interface it includes, RBS would refuse
  # the two definitions, and the app's declaration wins.
  def test_a_route_helper_stays_unless_the_app_declares_it_where_the_helpers_meet_it
    unrelated = { "sig/ledger.rbs" => "class Ledger\n  def order_path: () -> Integer\n  def main_app: () -> Ledger\n  def polymorphic_url: () -> Integer\nend\n" }
    routes = written_with(unrelated).fetch("_route_helpers.rbs")
    assert_includes routes, "  def order_path: (*untyped, **untyped) -> ::String\n"
    assert_includes routes, "  def main_app: () -> (::Sigfactory::RoutePathHelpers & ::Sigfactory::RouteUrlHelpers)\n"
    assert_includes routes, "  def polymorphic_url: (untyped record_or_hash_or_array, ?untyped options) -> ::String\n"

    met = { "sig/receipt_link.rbs" => "interface _Linked\n  def order_path: () -> Integer\nend\nclass ReceiptLink\n  include _Linked\nend\n" }
    routes = written_with(met).fetch("_route_helpers.rbs")
    refute_includes routes, "def order_path:"
    assert_includes routes, "  def order_url: (*untyped, **untyped) -> ::String\n"
    RBS::Parser.parse_signature(routes)
  end

  # Ruby's order of parameters that RBS has no spelling for takes anything
  # in that place, never a narrower list.
  def test_parameters_ruby_orders_and_rbs_cannot_spell_take_anything
    parameter = ->(kind, name = nil) { Sigfactory::Facts::Parameter.new(kind: kind, name: name) }
    assert_equal "(*untyped, **untyped)", Sigfactory::Signatures.parameters([parameter.("rest"), parameter.("keyrest")])
    assert_equal "(*untyped items, **untyped opts)", Sigfactory::Signatures.parameters([parameter.("rest", "items"), parameter.("keyrest", "opts")])
    assert_equal "(*untyped)", Sigfactory::Signatures.parameters([parameter.("opt", "a"), parameter.("req", "b")])
    assert_equal "(*untyped, **untyped)", Sigfactory::Signatures.parameters([parameter.("rest", "*"), parameter.("keyrest", "**"), parameter.("block", "&")])
    assert_equal "(untyped a, **untyped)", Sigfactory::Signatures.parameters([parameter.("req", "a"), parameter.("keyreq", "not a name")])
    assert_equal "(untyped, ?untyped end)", Sigfactory::Signatures.parameters([parameter.("req"), parameter.("opt", "end")])
  end
end
