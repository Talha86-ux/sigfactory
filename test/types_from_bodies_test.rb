# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# With types from bodies on, sigfactory rbs writes the signatures, asks the
# checker what type it gives each body of the app's own methods and each
# value written to an instance variable, and writes again until nothing
# changes. The classes here are invented; the shop boots with them. The
# test passes with each checker: CI runs scarp, and SIGFACTORY_CHECKER=steep
# runs Steep.
class TypesFromBodiesTest < Minitest::Test
  TAGS = <<~RUBY
    class ShelfTag
      # Each method of the chain gets its type one round after the one it
      # calls.
      def first = second
      def second = third
      def third = "tag"

      def size = @size ||= 3

      def label = "tag"

      def kind = "shelf"

      # The checker picks the first overload of Array that an untyped
      # argument fits, the one for nil.
      def names(value) = Array(value)

      def untagged? = third.nil?

      # The checker joins an untyped branch and nil into nil.
      def size_of(value) = (value.size if value)
    end
  RUBY

  GIFT = <<~RUBY
    class GiftTag < ShelfTag
      def label = :gift

      def kind = "gift"
    end
  RUBY

  # A test of a delegate, and the read after it, with and without a call
  # between that can change the order.
  NOTE = <<~RUBY
    class OrderNote
      def self.shout
        order = Order.find(1) #: Order
        order.buyer_email.upcase if order.buyer_email
      end

      def self.after_save
        order = Order.find(1) #: Order
        return unless order.buyer_email
        order.save
        order.buyer_email.upcase
      end
    end
  RUBY

  # The text of the signature line that sigfactory writes for the method.
  def line_of(text, name) = text.lines.find { _1.match?(/\A\s*(?:%a\{[^}]*\} )*def #{Regexp.escape(name)}: /) }.to_s.strip

  def test_the_rounds_type_the_bodies_until_nothing_changes
    Shop.require!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      Probe.write(dir, "app/models/shelf_tag.rb", TAGS)
      Probe.write(dir, "app/models/gift_tag.rb", GIFT)
      File.write(File.join(dir, Sigfactory::Init::CONFIG), "\nSigfactory.types_from_bodies = true\n", mode: "a")

      status, out, err = Shop.sigfactory(dir, "rbs")
      assert_equal 0, status, err
      # The chain settles in three rounds that change a type, and a fourth
      # that changes none.
      assert_includes out, "from their calls, in 4 rounds"

      shelf = File.read(File.join(dir, "sig/sigfactory/shelf_tag.rbs"))
      %w[first second third].each { assert_match(/-> ::String\z/, line_of(shelf, _1)) }
      assert_match(/-> ::Integer\z/, line_of(shelf, "size"))
      # The first call finds nil, but `||=` stores the integer over it and
      # hands nil to no one.
      assert_includes shelf, "  @size: ::Integer\n"
      # The family agrees on kind and not on label.
      assert_match(/-> ::String\z/, line_of(shelf, "kind"))
      assert_match(/-> untyped\z/, line_of(shelf, "names"))
      assert_match(/-> bool\z/, line_of(shelf, "untagged?"))
      assert_match(/-> untyped\z/, line_of(shelf, "size_of"))
      assert_match(/-> untyped\z/, line_of(shelf, "label"))
      gift = File.read(File.join(dir, "sig/sigfactory/gift_tag.rbs"))
      assert_match(/-> ::String\z/, line_of(gift, "kind"))
      assert_match(/-> untyped\z/, line_of(gift, "label"))

      results = File.read(File.join(dir, Sigfactory::Workspace::RESULTS))
      status, out, err = Shop.sigfactory(dir, "rbs")
      assert_equal [0, ""], [status, out], err
      assert_equal results, File.read(File.join(dir, Sigfactory::Workspace::RESULTS)), "a run with nothing changed asks the checker nothing"

      status, out, err = Shop.sigfactory(dir, "untyped")
      assert_equal 0, status, err
      assert_includes out, "ShelfTag method label: the methods of its family (::GiftTag, ::ShelfTag) do not all get one result type, so sigfactory leaves its result untyped"

      # A change to a checked file asks again.
      Probe.write(dir, "app/models/shelf_tag.rb", TAGS.sub('def third = "tag"', "def third = 3"))
      status, out, err = Shop.sigfactory(dir, "rbs")
      assert_equal 0, status, err
      assert_includes out, "from their calls, in 4 rounds"
      assert_match(/-> ::Integer\z/, line_of(File.read(File.join(dir, "sig/sigfactory/shelf_tag.rbs")), "first"))
    end
  end

  # The section of the signature text that declares the class or module
  # named, up to the next declaration.
  def section_of(text, head) = text[/^#{Regexp.escape(head)}.*?(?=^(?:class|module|interface) |\z)/m].to_s

  # A model's class method and a def of a concern's `class_methods do`
  # each take the type of their body: Concern runs that block once. A
  # relation and an association proxy of the model answer the name by
  # calling the model's method, so they give the same type.
  def test_a_class_method_types_its_copy_on_the_relation_and_the_proxy
    Shop.require!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      customer = File.read(File.join(dir, "app/models/customer.rb"))
      Probe.write(dir, "app/models/customer.rb", customer.sub(/^end\n\z/, "\n  def self.greeting = \"hello\"\nend\n"))
      labelled = File.read(File.join(dir, "app/models/concerns/labelled.rb"))
      # The checker takes the defs of the block as the module's only when
      # each can take a note at the end of its line, so none is endless.
      Probe.write(dir, "app/models/concerns/labelled.rb", labelled.sub("    def label_prefix = model_name.human\n", "    def label_prefix\n      model_name.human\n    end\n\n    def label_word\n      \"label\"\n    end\n"))
      File.write(File.join(dir, Sigfactory::Init::CONFIG), "\nSigfactory.types_from_bodies = true\n", mode: "a")

      status, _out, err = Shop.sigfactory(dir, "rbs")
      assert_equal 0, status, err

      text = File.read(File.join(dir, "sig/sigfactory/customer.rbs"))
      assert_match(/-> ::String\z/, line_of(section_of(text, "class ::Customer < "), "self.greeting"))
      %w[ActiveRecord_Relation ActiveRecord_Associations_CollectionProxy].each do |copy|
        found = section_of(text, "class ::Customer::#{copy} ")
        assert_match(/-> ::String\z/, line_of(found, "greeting"), copy)
        assert_match(/-> ::String\z/, line_of(found, "label_word"), copy)
      end
      concern = File.read(File.join(dir, "sig/sigfactory/labelled/class_methods.rbs"))
      assert_match(/-> ::String\z/, line_of(concern, "label_word"))

      # Without the switch, the copies stay untyped as the class methods do.
      File.write(File.join(dir, Sigfactory::Init::CONFIG), File.read(File.join(dir, Sigfactory::Init::CONFIG)).sub("Sigfactory.types_from_bodies = true", ""))
      status, _out, err = Shop.sigfactory(dir, "rbs")
      assert_equal 0, status, err
      found = section_of(File.read(File.join(dir, "sig/sigfactory/customer.rbs")), "class ::Customer::ActiveRecord_Relation ")
      assert_match(/-> untyped\z/, line_of(found, "greeting"))
    end
  end

  CARD = <<~RUBY
    class ShelfCard
      attr_reader :title, :note
      alias_method :heading, :title

      def initialize
        @title = "card"
        @note = nil
      end
    end
  RUBY

  BOX = <<~RUBY
    class ShelfBox
      delegate :title, to: :card
      delegate :title, to: :spare, prefix: true, allow_nil: true

      def card = ShelfCard.new
      def spare = (ShelfCard.new if Time.now.to_i.odd?)
    end
  RUBY

  # Ruby's attribute reader has no def for the checker, and returns its
  # variable. An element method of the tag builder is Rails', not the
  # app's, so the rounds decide nothing for it.
  def test_an_attribute_reader_takes_its_variable_and_a_tag_element_is_not_the_apps
    Shop.require!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      Probe.write(dir, "app/models/shelf_card.rb", CARD)
      Probe.write(dir, "app/models/shelf_box.rb", BOX)
      order = File.join(dir, "app/models/order.rb")
      File.write(order, File.read(order).sub(/^  belongs_to :customer\n/, "\\0  delegate :name, to: :customer, prefix: true\n  delegate :email, to: :customer, prefix: :buyer, allow_nil: true\n"))
      Probe.write(dir, "app/helpers/shelf_cards_helper.rb", "module ShelfCardsHelper\n  def shelf_card = tag.section(\"card\")\nend\n")
      Probe.write(dir, "app/models/order_note.rb", NOTE)
      current = File.join(dir, "app/models/current.rb")
      File.write(current, File.read(current).sub(/^  def customer_name.*\n/) { "#{_1}\n  def region = \"north\"\n" })
      File.write(File.join(dir, Sigfactory::Init::CONFIG), "\nSigfactory.types_from_bodies = true\n", mode: "a")

      status, _out, err = Shop.sigfactory(dir, "rbs")
      assert_equal 0, status, err
      card = File.read(File.join(dir, "sig/sigfactory/shelf_card.rbs"))
      assert_match(/-> ::String\z/, line_of(card, "title"))
      assert_match(/-> ::String\z/, line_of(card, "heading"))
      assert_match(/-> nil\z/, line_of(card, "note"))

      # A delegate returns what its target's method returns, with nil only
      # where allow_nil meets a target that can be nil.
      box = File.read(File.join(dir, "sig/sigfactory/shelf_box.rbs"))
      assert_match(/-> ::String\z/, line_of(box, "title"))
      assert_match(/-> \(?::String \| nil\)?\z|-> ::String\?\z/, line_of(box, "spare_title"))

      # A delegate to an association reads the type written for the
      # association and for the column of its target. The customer can be
      # nil: without allow_nil the delegate raises then, with it it gives nil.
      placed = File.read(File.join(dir, "sig/sigfactory/order.rbs"))
      assert_match(/def customer_name: .*-> ::String\z/, line_of(placed, "customer_name"))
      assert_match(/def buyer_email: .*-> ::String\?\z/, line_of(placed, "buyer_email"))
      # Both read through readers that change nothing, so a second call
      # gives what the first gave: the checker keeps a test of the first.
      assert_match(/\A%a\{pure\} def buyer_email: /, line_of(placed, "buyer_email"))
      assert_match(/\A%a\{pure\} def customer_name: /, line_of(placed, "customer_name"))

      # helper_method writes a forward to the mailer's own method into its
      # HelperMethods module.
      helpers = File.read(File.join(dir, "sig/sigfactory/receipt_mailer/helper_methods.rbs"))
      assert_match(/-> ::String\z/, line_of(helpers, "store_name"))

      # Active Support answers a CurrentAttributes subclass's instance
      # methods on the class, by a def that calls the instance's method.
      current = File.read(File.join(dir, "sig/sigfactory/current.rbs"))
      assert_match(/-> ::String\z/, line_of(current, "region"))
      assert_match(/-> ::String\z/, line_of(current, "self.region"))

      # A test of a pure delegate holds for the read after it, unless a
      # call that can change the record comes between.
      status, out, = Shop.sigfactory(dir, "check", "app/models/order_note.rb")
      lines = out.lines.grep(%r{order_note\.rb})
      refute(lines.any? { _1.include?("order_note.rb:4") }, out)
      assert(lines.any? { _1.include?("order_note.rb:11") }, out)
      assert_equal 1, status, out

      status, out, err = Shop.sigfactory(dir, "untyped")
      assert_equal 0, status, err
      refute_match(/TagBuilder method section/, out)
      refute_match(/HelperMethods method store_name/, out)
      # The app opens the gem's Tracking module, whose tracking_number the
      # gem defines: the skeleton declares it, and the rounds leave it be.
      refute_match(/Tracking method tracking_number/, out)
      assert_includes out, "Tracking methods from its library: the app opens Tracking, and its library defines 1 of its methods, which sigfactory writes untyped, as the booted app reports them"
    end
  end

SHELVES = {
  "app/models/shelf_row.rb" => "class ShelfRow\n  def mark = @mark = 1\nend\n",
  "app/models/top_row.rb" => "class TopRow < ShelfRow\n  def lift = @mark = 2\nend\n",
  "app/models/shelf_bin.rb" => "class ShelfBin\n  def fill = @level = 1\nend\n",
  "app/models/deep_bin.rb" => "class DeepBin < ShelfBin\n  def flood = @level = 2.5\nend\n"
}.freeze

# A class and its subclass hold one variable on the same object, so the
# class that writes it highest declares the type of every write, and the
# subclass declares none.
def test_a_variable_a_class_and_its_subclass_write_takes_one_type_on_the_class
  Shop.require!(self)
  Dir.mktmpdir do |dir|
    Shop.copy(dir, database: true)
    SHELVES.each { Probe.write(dir, _1, _2) }
    File.write(File.join(dir, Sigfactory::Init::CONFIG), "\nSigfactory.types_from_bodies = true\n", mode: "a")

    status, _out, err = Shop.sigfactory(dir, "rbs")
    assert_equal 0, status, err
    read = ->(name) { File.read(File.join(dir, "sig/sigfactory/#{name}.rbs")) }
    assert_includes read.("shelf_row"), "  @mark: ::Integer | nil\n"
    refute_includes read.("top_row"), "@mark"
    assert_includes read.("shelf_bin"), "  @level: ::Float | ::Integer | nil\n"
    refute_includes read.("deep_bin"), "@level"
  end
end

  CYCLES = {
    "app/models/shelf_pair.rb" => "class ShelfPair\n  def load = @first = 1\n  def copy = @second = @first.dup\n  def back = @first = @second\nend\n",
    "app/models/shelf_loose.rb" => "class ShelfLoose\n  def load = @first = 1\n  def copy(value) = @second = (value || @first)\n  def back = @first = @second\nend\n",
    "app/models/shelf_grow.rb" => "class ShelfGrow\n  def grow = @count = @count.dup\nend\n"
  }.freeze

  # Variables whose writes read each other start from what their other
  # writes give, not from untyped, and settle where nothing new comes in.
  def test_a_cycle_of_variables_takes_what_comes_in_from_outside_it
    Shop.require!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      CYCLES.each { Probe.write(dir, _1, _2) }
      File.write(File.join(dir, Sigfactory::Init::CONFIG), "\nSigfactory.types_from_bodies = true\n", mode: "a")

      status, _out, err = Shop.sigfactory(dir, "rbs")
      assert_equal 0, status, err
      read = ->(name) { File.read(File.join(dir, "sig/sigfactory/#{name}.rbs")) }
      pair = read.("shelf_pair")
      assert_includes pair, "  @first: ::Integer | nil\n"
      assert_includes pair, "  @second: ::Integer | nil\n"
      # One untyped write keeps the whole cycle untyped.
      loose = read.("shelf_loose")
      refute_match(/@first|@second/, loose)
      refute_match(/@count/, read.("shelf_grow"))

      status, out, err = Shop.sigfactory(dir, "untyped")
      assert_equal 0, status, err
      assert_includes out, "ShelfGrow instance variable @count: #{Sigfactory::Results::NO_WRITE_TYPED}"
      assert_match(/ShelfLoose instance variable @second: the value written at app\/models\/shelf_loose.rb:3 is untyped/, out)
      assert_match(/ShelfLoose instance variable @first: the value written at app\/models\/shelf_loose.rb:4 is untyped/, out)
    end
  end

  def test_with_types_from_bodies_off_the_signatures_stay_as_the_skeleton_writes_them
    Shop.require!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      Probe.write(dir, "app/models/shelf_tag.rb", TAGS)
      status, out, err = Shop.sigfactory(dir, "rbs")
      assert_equal 0, status, err
      refute_includes out, "from their bodies"
      assert_match(/-> untyped\z/, line_of(File.read(File.join(dir, "sig/sigfactory/shelf_tag.rbs")), "third"))
      refute File.exist?(File.join(dir, Sigfactory::Workspace::RESULTS))
    end
  end

  # A custom attribute type overrides methods of Active Model's value
  # type, which no signature declares here, so only the untyped skeleton
  # sigfactory writes answers them and the body decides. Its to_s
  # overrides Object#to_s, whose result Ruby's own signature gives, so
  # that one stays untyped: the body's type is not checked against it.
  SHELF_TYPE = <<~RUBY
    class ShelfType < ActiveModel::Type::Value
      def type = :shelf

      def to_s = "shelf"
    end
  RUBY

  def test_an_override_of_a_skeleton_takes_its_body_and_one_of_a_signature_does_not
    Shop.require!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      Probe.write(dir, "app/models/shelf_type.rb", SHELF_TYPE)
      File.write(File.join(dir, Sigfactory::Init::CONFIG), "\nSigfactory.types_from_bodies = true\n", mode: "a")
      status, _, err = Shop.sigfactory(dir, "rbs")
      assert_equal 0, status, err
      shelf = File.read(File.join(dir, "sig/sigfactory/shelf_type.rbs"))
      assert_match(/-> ::Symbol\z/, line_of(shelf, "type"))
      assert_match(/-> untyped\z/, line_of(shelf, "to_s"))

      status, out, err = Shop.sigfactory(dir, "untyped")
      assert_equal 0, status, err
      assert_includes out, "ShelfType method to_s: it overrides Object#to_s, whose result a signature or a shipped contract gives, so sigfactory leaves its result untyped"
      refute_includes out, "ShelfType method type:"
    end
  end

  # A mailer that writes a variable before `mail` hands it to the
  # template `mail` renders, so the view of the mailer reads the type the
  # rounds decide for it; one written after `mail` stays untyped there.
  MAILER = <<~MAIL
    # frozen_string_literal: true

    class ReceiptMailer < ActionMailer::Base
      include OrderMention

      helper ReceiptsHelper, MoneyHelper
      helper_method :store_name

      def receipt(order, copy: false)
        @copies = copy ? 2 : 1
        mail(to: copy ? "copies@example.com" : "customer@example.com", subject: "Receipt \#{order.id}")
        @note = "sent"
      end

      private

      def store_name = "Shop"
    end
  MAIL

  def test_a_template_reads_the_type_its_mailer_wrote_before_mail
    Shop.require!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      Probe.write(dir, "app/mailers/receipt_mailer.rb", MAILER)
      Probe.write(dir, "app/views/receipt_mailer/receipt.html.erb", "<p><%= @copies.succ %> <%= @note %></p>\n")
      File.write(File.join(dir, Sigfactory::Init::CONFIG), "\nSigfactory.types_from_bodies = true\n", mode: "a")

      status, _out, err = Shop.sigfactory(dir, "rbs")
      assert_equal 0, status, err
      views = section_of(File.read(File.join(dir, "sig/sigfactory/_views.rbs")), "class ::Sigfactory::Views::ReceiptMailer")
      assert_includes views, "  @copies: ::Integer\n"
      refute_includes views, "@note"

      status, out, err = Shop.sigfactory(dir, "untyped")
      assert_equal 0, status, err
      assert_includes out, "Sigfactory::Views::ReceiptMailer instance variable @note: app/mailers/receipt_mailer.rb:11 renders before ReceiptMailer#receipt writes @note, so sigfactory leaves it untyped"
    end
  end
end
