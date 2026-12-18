# frozen_string_literal: true

require "test_helper"

# Facts are parsed once, at the boundary, and a fact sigfactory cannot use is
# refused with the place it sits.
class FactsTest < Minitest::Test
  def test_reader_checks_the_requested_class_and_allows_an_absent_or_null_optional_key
    reader = Sigfactory::Facts::Reader.new({ "name" => "Shop", "id" => 1, "tags" => [], "options" => {}, "empty" => nil }, "facts")
    assert_equal "Shop", reader.fetch("name", String)
    assert_equal 1, reader.fetch("id", Integer)
    assert_equal [], reader.optional("tags", Array)
    assert_equal({}, reader.fetch("options", Hash))
    assert_nil reader.optional("absent", String)
    assert_nil reader.optional("empty", String)
    error = assert_raises(Sigfactory::Facts::Invalid) { reader.optional("id", String) }
    assert_equal "facts.id: expected string, got 1", error.message
  end

  # A free return type variable let the caller choose a different type
  # from the class the reader checks. Check the signatures a caller sees.
  def test_reader_result_types_follow_the_class_argument
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(File.expand_path("../sig", __dir__), dir)
      Probe.write(dir, "Steepfile", <<~RUBY)
        target :reader do
          library "rbs", "logger", "prism", "pathname", "digest"
          signature "sig"
          check "lib"
        end
      RUBY
      Probe.write(dir, "lib/user.rb", <<~RUBY)
        reader = Sigfactory::Facts::Reader.new({"name" => "a", "id" => 1}, "facts")
        reader.fetch("name", String).upcase
        reader.fetch("id", Integer).succ
        reader.optional("name", String)&.upcase
        reader.fetch("name", String).even?
        reader.optional("name", String).upcase
        reader.fetch("id", Integer).upcase
      RUBY
      errors = Sigfactory::Project.open(dir).diagnostics.map(&:first)
      assert_equal [5, 6, 7], errors.map(&:line).sort, errors.join("\n")
      assert_equal ["Ruby::NoMethod"], errors.map(&:id).uniq
    end
  end

  def committed = JSON.parse(File.read(File.join(Shop::DIR, Sigfactory::Workspace::FACTS)))

  def refusal(&change)
    json = committed
    change.call(json)
    error = assert_raises(Sigfactory::Facts::Invalid) { Sigfactory::Facts.parse(JSON.generate(json)) }
    error.message
  end

  def test_the_committed_facts_round_trip_through_json
    assert_equal Shop.facts, Sigfactory::Facts.parse(Shop.facts.to_json)
    assert_equal File.read(File.join(Shop::DIR, Sigfactory::Workspace::FACTS)), Shop.facts.to_json
  end

  # Reflect writes each value of an expansion in the form it checks, and
  # the facts read it back with their own table: a key that only one side
  # knows fails the read in an app that fills it, never in the shop.
  def test_the_facts_read_every_key_that_reflect_fills_in_its_form
    require "sigfactory/reflect"
    filled = Sigfactory::Reflect::EXPANSION_FILLS.values.flatten.uniq.sort
    assert_equal filled.to_h { [_1, Sigfactory::Reflect::EXPANSION_FORMS.fetch(_1)] },
      Sigfactory::Facts::EXPANSION_KEYS.slice(*filled)
  end

  # With no collection, sigfactory reads every standard library the shop
  # can call. A collection's lock names most of them, and names none that
  # the bundle has no gem for and no gem's signatures lean on, such as
  # zlib: the shop with a collection reads what the lock names.
  def test_the_shop_names_the_standard_libraries_it_can_call
    libraries = Shop.facts.libraries or flunk
    some = %w[abbrev bigdecimal date json logger minitest pty tmpdir zlib]
    assert_equal Sigfactory::Signatures::STANDARD_LIBRARIES.sort, libraries.asked
    assert_equal %w[bigdecimal date json logger minitest tmpdir zlib], libraries.loaded & some
    assert_equal libraries.loaded, libraries.read
    collected = Shop::Collection.facts.libraries or flunk
    assert_equal libraries.loaded, collected.loaded
    assert_equal %w[bigdecimal date json logger minitest tmpdir], collected.read & some
    assert_empty collected.read - collected.loaded
    assert_equal "facts.libraries.loaded[0]: expected string, got 1", refusal { _1["libraries"]["loaded"] = [1] }
  end

  def test_the_shop_reads_as_its_models_say
    order = Shop.facts.model("Order")
    assert_equal %w[Comment Coupon Customer GiftCoupon LineItem Order Tracking::Scan Tracking::Shipment], Shop.facts.models.map(&:name)
    assert_equal [["id", "::Order::Id", "::Order::Id | ::Integer | ::String"],
                  ["status", %("pending" | "paid" | "shipped"), %("pending" | "paid" | "shipped" | :pending | :paid | :shipped)],
                  ["placed_at", "::ActiveSupport::TimeWithZone", "::ActiveSupport::TimeWithZone | ::Time"]],
                 order.attributes.values_at(0, 3, 5).map { [_1.name, _1.reads, _1.writes] }
    assert_equal [false, true], order.attributes.values_at(0, 5).map(&:null)
    assert_equal ["placed", "printable"], order.scopes
    assert_equal [%w[customer belongs_to Customer], %w[coupon belongs_to Coupon], %w[line_items has_many LineItem]],
                 order.associations.map { [_1.name, _1.macro, _1.model] }
    assert_equal "Coupon", Shop.facts.model("GiftCoupon")&.superclass
  end

  # Every class and module the app's autoloaded files define, models among
  # them, and the directory that defines no file of its own. So is each
  # module a file under those directories defines at the top that the
  # autoloaders do not expect, such as the overrides the shop loads itself.
  def test_the_shop_names_each_class_and_module_its_own_files_define
    assert_equal %w[Address ApplicationCable ApplicationCable::Channel ApplicationCable::Connection ApplicationRecord BlankErrors Checkout Comment Coupon Coupon::OrdersAssociationExtension Current
                    Customer Customer::Id DeliveryStatus Dimensions DistinctMessages ErrorSummary GiftCoupon Labelled Labelled::ClassMethods LineItem ListSentence Money Money::Type MoneyHelper Order Order::Id Order::Printable
                    Order::Printable::ClassMethods OrderChannel OrderListing OrderMention Parcel ParcelLabel
                    Payments Payments::CardCharge Payments::Declined ReceiptFooter ReceiptLink ReceiptMailer ReceiptMailer::HelperMethods ReceiptStamp ReceiptsHelper Report Restock RoundedPrice ShippingQuote SupportNote
                    Tracking Tracking::Route TypedId TypedId::Type UpcaseString],
                 Shop.facts.namespaces.map(&:name)
    assert_equal ["app/services/overrides/blank_errors_override.rb", "app/services/overrides/error_summary_override.rb", "app/services/overrides/list_sentence_override.rb", "app/services/overrides/receipt_footer_override.rb", "app/services/overrides/support_note_override.rb"], Shop.facts.unloaded
    # A class of Rails that the shop's files change is a class outside
    # the app where no signature declares it, and a patch where the
    # collection's signatures do.
    mixed = { "name" => "ActiveModel::Errors", "includes" => ["Enumerable", "ErrorSummary"], "extends" => ["BlankErrors"], "prepends" => ["DistinctMessages"] }
    count_text = [Sigfactory::Facts::Method.new(name: "count_text", singleton: false, visibility: "public", parameters: [])]
    errors = (Shop.facts.outside || []).find { _1.namespace.name == "ActiveModel::Errors" } or flunk
    assert_equal ["activemodel", mixed, count_text], [errors.library, errors.namespace.to_h.slice(:name, :includes, :extends, :prepends).transform_keys(&:to_s), errors.app_methods]
    assert_nil Shop.facts.patches.find { _1.name == "ActiveModel::Errors" }
    assert_equal mixed.merge("defined_methods" => count_text), Shop::Collection.facts.patches.find { _1.name == "ActiveModel::Errors" }&.to_h&.slice(:name, :includes, :extends, :prepends, :defined_methods)&.transform_keys(&:to_s)
    helper = Shop.facts.namespace("ReceiptsHelper") or flunk
    assert_equal ["ActionView::Base", "paths"], [helper.self_type, helper.url_helpers]
    payments = Shop.facts.namespace("Payments") or flunk
    assert_equal ["module", [], []], [payments.kind, payments.defined_methods, payments.constants]
    assert_equal "KeyError", Shop.facts.namespace("Payments::Declined")&.superclass
    # The shop opens the library's Tracking for a class of its own: the
    # module keeps the library's methods, and the library's classes and
    # modules in it, such as the Carrier the shop names only through a
    # constant, are read from outside.
    assert_equal %w[tracking_number], Shop.facts.namespace("Tracking")&.defined_methods&.map(&:name)
    assert_equal %w[RoundedPrice], Shop.facts.namespace("ShippingQuote")&.prepends
    assert_equal %w[Tracking::Carrier Tracking::Page], (Shop.facts.outside || []).map { _1.namespace.name }.grep(/\ATracking::(Carrier|Page)\z/).sort
  end

  # A class outside the app's code names the methods that a file of the
  # app defines on it, which the checker may read: the shop's file defines
  # one on the errors of Active Model. No file of the shop defines one on
  # a class that its collection does not declare.
  def test_a_class_outside_the_app_names_the_methods_the_apps_files_define_on_it
    assert_equal [["ActiveModel::Errors", %w[count_text]]], (Shop.facts.outside || []).reject { _1.app_methods.empty? }.map { [_1.namespace.name, _1.app_methods.map(&:name)] }
    assert_empty (Shop::Collection.facts.outside || []).flat_map(&:app_methods)
    json = committed
    json["outside"][0]["app_methods"] = [{ "name" => "rows", "singleton" => false, "visibility" => "public", "parameters" => [] }]
    first = Sigfactory::Facts.parse(JSON.generate(json)).outside&.first or flunk
    assert_equal [true, false, false], [first.app_method?(false, "rows"), first.app_method?(true, "rows"), first.app_method?(false, "columns")]
    assert_equal "facts.outside[0].app_methods[0]: expected hash, got 1", refusal { _1["outside"][0]["app_methods"] = [1] }
  end

  # The library adds to Ruby's own classes too, and so does Active
  # Support. Reflect reports what a file outside Ruby defines on each, and
  # nothing Ruby itself defines there.
  def test_a_class_of_rubys_is_reported_with_what_libraries_add_to_it
    patches = Shop.facts.patches.to_h { [_1.name, _1] }
    collected = Shop::Collection.facts.patches.to_h { [_1.name, _1] }
    string = patches.fetch("String")
    assert_equal ["class", nil, true], [string.kind, string.library, string.ruby]
    assert_includes string.library_methods.map(&:name), "tracking_number?"
    assert_includes string.library_methods.map(&:name), "squish"
    # Another name the library gave a method Ruby wrote in C has no file.
    assert_includes string.library_methods.map(&:name), "begins_with?"
    assert_empty string.library_methods.map(&:name) & %w[upcase unicode_normalize pretty_print]
    assert_includes patches.fetch("Integer").includes, "Tracking::Weight"
    assert_equal [["next_pickup", true]], patches.fetch("Time").library_methods.map { [_1.name, _1.singleton] }.select { _1.first == "next_pickup" }
    # A module of Ruby's is reported as a module, and what Ruby mixes
    # into its own classes is not a patch.
    assert_equal ["module", true], [patches.fetch("Kernel").kind, patches.fetch("Kernel").ruby]
    assert_empty patches.fetch("Object").includes & %w[Kernel PP::ObjectMixin]
    refute patches.key?("KeyError")
    # A class of a library is a patch only where a signature declares it.
    refute patches.key?("ActiveRecord::Base")
    assert_equal ["class", "activerecord", false], collected.fetch("ActiveRecord::Base").then { [_1.kind, _1.library, _1.ruby] }
    # The module the library mixed into Integer is asked about, as any
    # module a patch mixes in is.
    assert_includes (Shop.facts.outside || []).map { _1.namespace.name }, "Tracking::Weight"
  end

  def test_a_method_keeps_its_visibility_and_parameters_as_ruby_gives_them
    quote = Shop.facts.namespace("ShippingQuote") or flunk
    assert_equal ["RATES"], quote.constants
    assert_equal [
      ["carrier", false, "public", []],
      ["initialize", false, "private", [%w[req parcel], %w[opt carrier], %w[key express]]],
      ["price", false, "public", [%w[rest extras], %w[keyreq zone], %w[key insured], %w[keyrest surcharges], %w[block adjust]]],
      ["rate", false, "private", [%w[req zone]]],
      ["cheapest", true, "public", [%w[req parcel], %w[opt carriers]]]
    ], quote.defined_methods.map { [_1.name, _1.singleton, _1.visibility, _1.parameters.map { |p| [p.kind, p.name] }] }
  end

  def test_a_concern_reaches_its_includers_and_their_classes
    labelled = Shop.facts.namespace("Labelled") or flunk
    assert_equal [["ActiveSupport::Concern"], "ApplicationRecord"], [labelled.extends, labelled.self_type]
    customer = Shop.facts.namespace("Customer") or flunk
    assert_equal [["Labelled"], ["Labelled::ClassMethods"]], [customer.includes, customer.extends]
  end

  def test_a_data_or_struct_class_keeps_its_members
    assert_equal ["Data", "data", %w[weight zone], nil],
                 Shop.facts.namespace("Parcel")&.then { [_1.superclass, _1.record&.kind, _1.record&.fields, _1.record&.keyword_init] }
    assert_equal ["Struct", "struct", %w[width height], nil],
                 Shop.facts.namespace("Dimensions")&.then { [_1.superclass, _1.record&.kind, _1.record&.fields, _1.record&.keyword_init] }
  end

  # Only the methods the record does not answer itself reach method_missing.
  def test_a_model_names_what_it_hands_to_its_missing_target
    names = Shop.facts.model("LineItem")&.generated_methods&.map(&:name) || []
    assert_includes names, "summary"
    assert_includes names, "paid?"
    refute_includes names, "sku"
    refute_includes names, "save"
  end

  def test_what_stays_untyped_says_why
    entries = Shop.facts.models.flat_map { |model| model.untyped.map { "#{model.name} #{_1.subject}: #{_1.reason}" } }
    assert_equal [
      "Comment association commentable: a polymorphic association can hold a record of any model",
      "Comment delegate_missing_to commentable: the target is not an association to one model, so sigfactory cannot know the methods the model hands it, and a call to one is an error",
      "Coupon attribute code: UpcaseString is a type sigfactory does not know",
      "Customer attribute preferences: a JSON column has no declared shape",
      "Customer attribute settings: a serialized column holds whatever its coder loads",
      "Customer store accessor theme: the store settings declares no type for its keys",
      "GiftCoupon attribute code: UpcaseString is a type sigfactory does not know"
    ], entries
  end

  # The app answers about the names its own signature files declare, and
  # the names asked about stay as the keys, so the answers say what they
  # answer.
  # The mailer's views mix in both helpers it names, the helper a library
  # adds to every mailer through a module with no name, and answer its
  # helper_method, so each helper may call the others' methods.
  # ActionMailer::Base's own views, which the library's templates use, are
  # not among them. The helper Action Mailer gives every mailer is, where
  # no signature declares it. The helpers are in the order Ruby looks them
  # up, nearest first.
  def test_the_mailers_views_name_its_helpers_and_its_helper_methods
    assert_equal 1, Shop.facts.views.size
    view = Shop.facts.views.find { _1.helpers.include?("ReceiptsHelper") } || flunk
    assert_equal ["::ReceiptMailer", %w[ReceiptMailer::HelperMethods MoneyHelper ReceiptsHelper Tracking::LinkHelper ActionMailer::MailHelper], true],
                 [view.owner, view.helpers, view.helper_methods.map(&:name).include?("store_name")]
    assert_equal [%w[ReceiptMailer::HelperMethods MoneyHelper ReceiptsHelper Tracking::LinkHelper]], Shop::Collection.facts.views.map(&:helpers)
    assert_includes File.read(File.join(Shop::DIR, "sig/sigfactory/receipts_helper.rbs")), <<~RBS
      interface ::ReceiptsHelper::_View
        def attachments: () ?{ (?) -> untyped } -> untyped
        def block_format: (untyped text) ?{ (?) -> untyped } -> untyped
        def format_paragraph: (untyped text, ?untyped len, ?untyped indent) ?{ (?) -> untyped } -> untyped
        def mailer: () ?{ (?) -> untyped } -> untyped
        def message: () ?{ (?) -> untyped } -> untyped
        def amount: (untyped cents) ?{ (?) -> untyped } -> untyped
        def store_name: (*untyped, **untyped) ?{ (?) -> untyped } -> untyped
        def tracking_link: (untyped number) ?{ (?) -> untyped } -> untyped
    RBS
  end

  # Rails gives each mailer class the route helpers, not ActionMailer::Base,
  # so a module that every including mailer has them in may call them.
  def test_a_module_whose_includers_all_answer_the_route_helpers_answers_them
    assert_equal "urls", Shop.facts.namespace("OrderMention")&.url_helpers
    assert_includes File.read(File.join(Shop::DIR, "sig/sigfactory/order_mention.rbs")), <<~RBS
      module ::OrderMention : ::ActionMailer::Base
        include ::Sigfactory::RouteUrlHelpers
    RBS
  end

  def test_the_app_answers_about_what_its_own_signatures_name
    assert_equal %w[Checkout Customer::Id Money Money::Type Order Order::Id Report ShippingQuote TypedId TypedId::Type UpcaseString],
                 Shop.facts.answers.map(&:name)
    order = Shop.facts.answers.find { _1.name == "Order" } or flunk
    assert_equal ["class", "ApplicationRecord", nil, true, true, false], [order.kind, order.superclass, order.ancestors, order.method_missing,
                                                                          order.singleton_method_missing, order.descendants]
    typed = Shop.facts.answers.find { _1.name == "TypedId" } or flunk
    assert_equal [true, %w[[] type]], [typed.descendants, typed.singleton_methods.keys]
    price = Shop.facts.answers.find { _1.name == "ShippingQuote" }&.instance_methods&.fetch("price")
    assert_equal ["public", [%w[rest extras], %w[keyreq zone], %w[key insured], %w[keyrest surcharges], %w[block adjust]]],
                 price.is_a?(Sigfactory::Facts::Method) ? [price.visibility, price.parameters.map { [_1.kind, _1.name] }] : flunk
  end

# The code that runs before a row is written: what each callback calls,
# a block by its place, and the model's own methods with theirs.
def test_a_model_names_what_runs_before_its_row_is_written
  item = Shop.facts.models.find { _1.name == "LineItem" } or flunk
  callbacks = item.unsaved.callbacks.map { [_1.chain, _1.kind, _1.method || "#{_1.path}:#{_1.line}"] }
  assert_includes callbacks, ["validation", "before", "app/models/line_item.rb:14"]
  assert_includes callbacks, ["save", "before", "upcase_sku"]
  assert_equal({ "quantity_text=" => "app/models/line_item.rb:19", "upcase_sku" => "app/models/line_item.rb:23" },
               item.unsaved.defined.transform_values { "#{_1.path}:#{_1.line}" })
end

  def test_a_fact_sigfactory_cannot_use_is_refused_with_its_place
    assert_equal "facts.sigfactory: format 1, but this sigfactory reads format 68", refusal { _1["sigfactory"] = 1 }
    assert_equal %(facts.namespaces[42].defined_methods[1].parameters[0][0]: "block!" is not a parameter kind),
                 refusal { _1["namespaces"][42]["defined_methods"][1]["parameters"][0] = ["block!", "x"] }
    assert_equal %(facts.namespaces[0].kind: expected one of class, module, got "struct"),
                 refusal { _1["namespaces"][0]["kind"] = "struct" }
    assert_equal "facts.models[0].associations[0].macro: missing", refusal { _1["models"][0]["associations"][0].delete("macro") }
    assert_equal "facts.ruby: missing", refusal { _1.delete("ruby") }
    assert_equal "facts.models[0].name: expected string, got 3", refusal { _1["models"][0]["name"] = 3 }
    assert_match(/\Afacts\.models\[1\]\.attributes\[0\]\.reads: "::Money \|" is not an RBS type/,
                 refusal { _1["models"][1]["attributes"][0]["reads"] = "::Money |" })
    assert_equal %(facts.answers[0].kind: expected one of class, module, missing, unloadable, got "gone"),
                 refusal { _1["answers"][0]["kind"] = "gone" }
    assert_equal %(facts.answers[0].instance_methods["place"].visibility: expected one of public, protected, private, got "hidden"),
                 refusal { _1["answers"][0]["instance_methods"]["place"]["visibility"] = "hidden" }
    assert_equal "facts.models[4].unsaved.callbacks[2]: expected a method or a path and a line",
                 refusal { _1["models"][4]["unsaved"]["callbacks"][2]["method"] = "strip_sku" }
    assert_equal %(facts.models[4].unsaved.callbacks[0].condition: expected if or unless, got "when"),
                 refusal { _1["models"][4]["unsaved"]["callbacks"][0]["condition"] = "when" }
    assert_match(/\Afacts: not JSON/, assert_raises(Sigfactory::Facts::Invalid) { Sigfactory::Facts.parse("{") }.message)
  end
end
