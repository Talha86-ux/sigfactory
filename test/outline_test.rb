# frozen_string_literal: true

require "test_helper"
require "sigfactory/outline"

# What Outline reads from a Ruby text: each class and module with the
# methods Ruby would report once the text is loaded, its constants, and its
# superclass and mixins as written. Where the text does not settle
# something, it reads nothing for it.
class OutlineTest < Minitest::Test
  def outline(text) = Sigfactory::Outline.of(text).to_h { [_1.name, _1] }

  # Each method as "visibility name parameters", the parameters as
  # Method#parameters gives them, a class method with self. in front.
  def methods_of(text, name)
    outline(text).fetch(name).defined_methods.map do |method|
      parameters = method.parameters.map { [_1.kind, _1.name].compact }
      "#{method.visibility} #{"self." if method.singleton}#{method.name} #{parameters.inspect}"
    end
  end

  def test_written_requires_a_name_after_the_separator
    node = ->(text) { Prism.parse(text).value.statements.body.first }
    assert_nil Sigfactory::Outline.written(node.call("Shop::"))
    assert_nil Sigfactory::Outline.written(node.call("::"))
    assert_equal "::Shop::Order", Sigfactory::Outline.written(node.call("::Shop::Order"))
    assert_equal "Shop::Order", Sigfactory::Outline.written(node.call("Shop::Order"))
  end

  # Ruby makes a def at the top of a file a private method of Object;
  # `def self.x` there is the main object's own, and a def in a block or
  # under a condition is not settled by the text.
  def test_a_def_at_the_top_is_a_private_method_of_object
    text = <<~RUBY
      def sign_in_as(user, password: "secret")
        user
      end

      def self.only_main = 1

      if ENV["CI"]
        def maybe = 1
      end

      [1].each do
        def in_block = 1
      end
    RUBY
    assert_equal [%(private sign_in_as [["req", "user"], ["key", "password"]])], methods_of(text, "Object")
    assert_equal "class", outline(text).fetch("Object").kind
    refute outline("x = 1\n").key?("Object")
  end

  def test_a_name_comes_from_the_nesting_it_is_written_in
    found = outline(<<~RUBY)
      module Shop
        class Receipt
          class Line
          end
        end
        class ::Ledger
        end
        class Admin::Report
          class Page
          end
        end
      end
      class Shop::Refund
      end
      Shop::Note = 1
    RUBY
    # Admin::Report inside Shop is Shop::Admin::Report or Admin::Report,
    # depending on which Admin another file defines.
    assert_equal %w[Shop Shop::Receipt Shop::Receipt::Line Ledger Shop::Refund], found.keys
    assert_equal %w[module class class class class], found.values.map(&:kind)
  end

  def test_a_superclass_and_mixins_are_kept_as_written_with_their_nesting
    found = outline(<<~RUBY).fetch("Shop::OrderTest")
      module Shop
        class OrderTest < ActiveSupport::TestCase
          include Helpers, ::Fixtures
          include Helpers
          extend Macros
          class << self
            include Probes
          end
        end
      end
    RUBY
    reference = Sigfactory::Outline::Reference
    assert_equal reference.new(path: "ActiveSupport::TestCase", nesting: ["Shop"]), found.superclass
    # include A, B puts A first among the ancestors, so B is mixed in first.
    assert_equal [reference.new(path: "::Fixtures", nesting: %w[Shop::OrderTest Shop]), reference.new(path: "Helpers", nesting: %w[Shop::OrderTest Shop])],
                 found.includes
    assert_equal %w[Macros Probes], found.extends.map(&:path)
  end

  def test_extend_self_names_the_module_itself
    assert_equal ["::Shop::Pricing"], outline("module Shop\n  module Pricing\n    extend self\n  end\nend\n").fetch("Shop::Pricing").extends.map(&:path)
  end

  def test_constants_keep_private_ones_apart_and_leave_out_classes
    found = outline(<<~RUBY).fetch("Shop")
      module Shop
        RATES = { domestic: 5 }.freeze
        LIMIT ||= 3
        SECRET = "x"
        private_constant :SECRET
        class Receipt; end
        Point = Struct.new(:x)
      end
    RUBY
    assert_equal %w[LIMIT RATES], found.constants
    assert_equal %w[SECRET], found.private_constants
  end

  def test_parameters_read_as_method_parameters_gives_them
    assert_equal [
      %(public all [["req", "a"], ["req"], ["opt", "b"], ["rest", "c"], ["req", "d"], ["keyreq", "e"], ["key", "f"], ["keyrest", "g"], ["block", "h"]]),
      %(public anonymous [["rest", "*"], ["keyrest", "**"], ["block", "&"]]),
      %(public endless [])
    ], methods_of(<<~RUBY, "Shop")
      module Shop
        def all(a, (x, y), b = 1, *c, d, e:, f: 2, **g, &h); end
        def anonymous(*, **, &); end
        def endless = 1
      end
    RUBY
    assert_equal [
      %(public forward [["rest", "*"], ["keyrest", "**"], ["block", "&"]]),
      %(public lead [["req", "a"], ["rest", "*"], ["keyrest", "**"], ["block", "&"]]),
      %(public none [["nokey"]])
    ], methods_of(<<~RUBY, "Shop")
      module Shop
        def forward(...) = nil
        def lead(a, ...) = nil
        def none(**nil); end
      end
    RUBY
  end

  def test_visibility_follows_each_form_ruby_has
    assert_equal [
      "private a1 []", "private a2 []", "private b1 []", "private b2 []", "public c1 []", "private c2 []", "private c3 []",
      "protected d1 []", "private e1 []", "public e2 []", "private initialize []", "private initialize_copy [[\"req\", \"other\"]]",
      "public self.f1 []", "private self.f2 []"
    ], methods_of(<<~RUBY, "Shop::Receipt")
      module Shop
        class Receipt
          def a1; end
          def a2; end
          private :a1, "a2"
          def b1; end
          def b2; end
          private [:b1, :b2]
          def c1; end
          private def c2; end
          private
          def c3; end
          def initialize_copy(other); end
          def self.f1; end
          protected
          def d1; end
          public
          def initialize; end
          private def e1; end
          def e2; end
          def self.f2; end
          private_class_method :f2
        end
      end
    RUBY
  end

  def test_private_def_self_names_the_instance_method_as_ruby_does
    assert_equal ["private x []", "public self.x []"], methods_of(<<~RUBY, "Shop")
      class Shop
        def x; end
        private def self.x; end
      end
    RUBY
  end

  def test_initialize_is_private_until_made_public
    assert_equal ["public initialize []"], methods_of("class Shop\n  def initialize; end\n  public :initialize\nend\n", "Shop")
  end

  def test_class_methods_come_from_def_self_and_class_shovel_self
    assert_equal [
      "public self.build [[\"rest\", \"args\"]]", "public self.count []", "public self.count= [[\"req\"]]",
      "private self.hidden []", "private self.made []", "public self.reset []"
    ], methods_of(<<~RUBY, "Shop")
      class Shop
        private
        def self.build(*args); end
        class << self
          attr_accessor :count
          def reset; end
          private
          def hidden; end
        end
        private_class_method def self.made; end
      end
    RUBY
  end

  def test_only_instance_attribute_writers_can_change_an_instance_variable
    text = <<~RUBY
      class Shop
        attr_accessor :count
        attr_reader :label
        private attr_writer "price"
        class << self
          attr_accessor :total
        end
      end
    RUBY
    assert_equal [["::Shop", "@count"], ["::Shop", "@price"]], Sigfactory::Outline.attribute_writers(text)
  end

  def test_an_alias_names_the_def_it_copies_while_the_def_holds_its_name
    text = <<~RUBY
      class Crate
        def weight = 1
        alias mass weight
        alias_method :load, :weight
        def label = "a"
        alias tag label
        def label = :b
        alias heavy? missing
        class << self
          def make = new
          alias build make
        end
      end
      module Packing
        def wrap = 1
        alias cover wrap
        def cover = 2
      end
    RUBY
    assert_equal [["::Crate", "build", true, "make"], ["::Crate", "load", false, "weight"], ["::Crate", "mass", false, "weight"]],
                 Sigfactory::Outline.aliases(text)
  end

  def test_the_delegate_lines_a_text_leaves_in_place
    text = <<~RUBY
      class Shop
        delegate :label, :weigh, to: :box
        delegate :label, to: :@box, prefix: :held, allow_nil: true
        delegate :code, to: :box, allow_nil: maybe?
        delegate :name, to: :box
        def name = "shop"
        class << self
          delegate :count, to: :all
        end
      end
    RUBY
    assert_equal [["::Shop", "code", "code", "box", nil], ["::Shop", "held_label", "label", "@box", true], ["::Shop", "label", "label", "box", false],
                  ["::Shop", "weigh", "weigh", "box", false]],
                 Sigfactory::Outline.delegations(text)
  end

  def test_the_attribute_readers_a_text_leaves_in_place
    text = <<~RUBY
      class Shop
        attr_accessor :count
        attr_reader :label, "size"
        attr_reader :total
        def total = 0
        attr_reader :code
        alias_method :code, :label
        class << self
          attr_reader :open
        end
      end
    RUBY
    assert_equal [["::Shop", "code", "@label"], ["::Shop", "count", "@count"], ["::Shop", "label", "@label"], ["::Shop", "size", "@size"]],
                 Sigfactory::Outline.attribute_readers(text)
  end

  def test_attributes_take_the_visibility_around_them
    assert_equal [
      "public a []", "public a= [[\"req\"]]", "public b []", "private c []", "private c= [[\"req\"]]", "public d= [[\"req\"]]", "private e []"
    ], methods_of(<<~RUBY, "Shop")
      class Shop
        attr_accessor :a
        attr :b
        private attr_accessor :c
        attr_writer "d"
        private
        attr_reader :e
        attr_reader name_of_something
      end
    RUBY
  end

  def test_module_function_makes_a_private_copy_and_a_public_class_method
    assert_equal [
      "private quote [[\"req\", \"parcel\"]]", "private rate []", "public tax []",
      "public self.quote [[\"req\", \"parcel\"]]", "public self.rate []"
    ], methods_of(<<~RUBY, "Pricing")
      module Pricing
        def rate; end
        module_function :rate
        module_function
        def quote(parcel); end
        public
        def tax; end
      end
    RUBY
  end

  def test_an_alias_copies_the_method_with_its_visibility
    assert_equal [
      "public cost [[\"req\", \"parcel\"]]", "private fee [[\"req\", \"parcel\"]]", "private price [[\"req\", \"parcel\"]]",
      "private rate [[\"req\", \"parcel\"]]", "public total [[\"req\", \"parcel\"]]"
    ], methods_of(<<~RUBY, "Quote")
      class Quote
        def rate(parcel); end
        alias cost rate
        private :rate
        alias_method :price, :rate
        alias fee rate
        alias_method :total, :cost
        alias to_s inspect
        alias_method :name, some_name
      end
    RUBY
  end

  def test_undef_and_remove_method_take_a_method_away
    assert_equal ["public kept []"], methods_of(<<~RUBY, "Shop")
      class Shop
        def a; end
        def b; end
        def c; end
        def kept; end
        undef a
        remove_method :b
        undef_method "c"
      end
    RUBY
  end

  def test_a_later_def_replaces_an_earlier_one
    assert_equal ["public total [[\"req\", \"tax\"]]"], methods_of(<<~RUBY, "Shop")
      class Shop
        def total; end
        private :total
        def total(tax); end
      end
    RUBY
  end

  def test_struct_and_data_make_classes_with_their_members
    found = outline(<<~RUBY)
      module Shop
        Dimensions = Struct.new(:width, :height, keyword_init: true) do
          def area = width * height
        end
        Parcel = Data.define(:weight) do
          include Measured
        end
        class Box < Struct.new(:size)
          def big? = size > 3
        end
        Loose = Struct.new(*FIELDS)
        Named = Struct.new("Named", :a)
        Odd = Data.define(:a, keyword_init: true)
      end
    RUBY
    record = Sigfactory::Facts::Record
    assert_equal record.new(kind: "struct", fields: %w[width height], keyword_init: true), found.fetch("Shop::Dimensions").record
    assert_equal record.new(kind: "data", fields: %w[weight], keyword_init: nil), found.fetch("Shop::Parcel").record
    assert_equal record.new(kind: "struct", fields: %w[size], keyword_init: nil), found.fetch("Shop::Box").record
    assert_equal ["Struct", ["Shop"]], found.fetch("Shop::Dimensions").superclass.deconstruct
    # The block's constants are the ones around the call, not the class's.
    assert_equal [Sigfactory::Outline::Reference.new(path: "Measured", nesting: ["Shop"])], found.fetch("Shop::Parcel").includes
    assert_equal ["public area []"], methods_of(<<~RUBY, "Shop::Dimensions")
      module Shop
        Dimensions = Struct.new(:width, keyword_init: true) do
          def area = width
        end
      end
    RUBY
    assert_equal %w[Loose Named Odd], found.fetch("Shop").constants
  end

  # define_method's name and parameters are values, a def in a block runs
  # when the block does, and a def under a condition may not run at all.
  def test_what_the_text_does_not_settle_is_left_out
    assert_equal ["public plain []"], methods_of(<<~RUBY, "Shop")
      class Shop
        define_method(:made) { |x| x }
        included do
          def in_block; end
        end
        if ENV["FAST"]
          def conditional; end
        end
        def other.x; end
        def plain; end
      end
    RUBY
  end

  # The methods are held to what Active Support's delegate defines when
  # the text is loaded, in the shop's bundle, which has Active Support.
  def test_delegate_defines_what_active_support_defines
    Shop.require!(self)
    text = <<~RUBY
      class Probe
        private

        attr_reader :content
        delegate :fragment, :title=, to: :content
        delegate :size, to: :content, prefix: true
        delegate :kind, to: :content, prefix: :item, private: true
        class << self
          delegate :store, to: :itself
        end
      end
    RUBY
    report = <<~'RUBY'
      require "active_support"
      require "active_support/core_ext/module/delegation"
      eval($stdin.read)
      %i[public private].each do |visibility|
        [Probe, Probe.singleton_class].each do |owner|
          owner.send(:"#{visibility}_instance_methods", false).sort.each do |name|
            puts "#{visibility} #{"self." if owner.singleton_class?}#{name} #{owner.instance_method(name).parameters.map { _1.map(&:to_s) }.inspect}"
          end
        end
      end
    RUBY
    output, status = Open3.capture2e(Shop::UNBUNDLED, RbConfig.ruby, "-rbundler/setup", "-e", report, stdin_data: text, chdir: Shop::DIR, unsetenv_others: true)
    assert status.success?, output
    assert_equal output.lines(chomp: true).sort, methods_of(text, "Probe").sort
    assert_equal [], methods_of("class Probe\n  delegate :skipped, to: target\nend\n", "Probe")
  end

  def test_a_hook_block_defines_its_classes_and_constants_where_it_is_written
    hooked = <<~RUBY
      module Shop
        ActiveSupport.on_load(:action_text_content) do
          class Embed
            KIND = "embed"
            def kind = KIND
          end
          LIMIT = 3
          def on_the_hook_base; end
        end
        Other.on_load(:x) do
          class Skipped; end
        end
      end
      Rails.application.config.to_prepare do
        module Shop::Prepared; end
      end
      Rails.application.config(1).to_prepare do
        class Shop::NotHooked; end
      end
    RUBY
    found = Sigfactory::Outline.of(hooked, hooks: %w[ActiveSupport.on_load Rails.application.config.to_prepare]).to_h { [_1.name, _1] }
    assert_equal %w[Shop Shop::Embed Shop::Prepared], found.keys.sort
    assert_equal [%w[LIMIT], []], [found.fetch("Shop").constants, found.fetch("Shop").defined_methods]
    assert_equal [%w[KIND], %w[kind]], [found.fetch("Shop::Embed").constants, found.fetch("Shop::Embed").defined_methods.map(&:name)]
    assert_equal %w[Shop], outline(hooked).keys
  end

  def test_references_are_the_constants_named_with_their_nesting
    found = Sigfactory::Outline.references(<<~RUBY).map { [_1.path, _1.nesting] }
      module Shop
        class Label < Base
          LIMIT = Tracking::Page.url_for(::Net::HTTP)
          def run = record::Field
        end
        class Admin::Report; Rows; end
      end
    RUBY
    assert_equal [
      ["Base", ["Shop"]], ["Tracking::Page", ["Shop::Label", "Shop"]], ["::Net::HTTP", ["Shop::Label", "Shop"]],
      ["Rows", ["Shop::Admin::Report", "Shop"]]
    ], found
    assert_equal [], Sigfactory::Outline.references("class Shop\n  def broken(\nend\n")
  end

  # Only the booted app can say which class `Migration[8.1]` gives, so the
  # call is kept as written, with the number, for Reflect to make. Any
  # other argument may run code of its own, and is no reference.
  def test_a_constant_called_with_one_number_is_a_reference_and_a_superclass
    text = <<~RUBY
      module Shop
        class AddNotes < ActiveRecord::Migration[ 8.1 ]
        end
        class Other < Base[version]
        end
        class Plain < Versions[8, 1]
        end
      end
    RUBY
    assert_equal ["ActiveRecord::Migration[8.1]", ["Shop"]], Sigfactory::Outline.references(text).map { [_1.path, _1.nesting] }.find { _1.first.end_with?("]") }
    found = outline(text)
    assert_equal "ActiveRecord::Migration[8.1]", found.fetch("Shop::AddNotes").superclass.path
    assert_equal ["Base[version]", "Versions[8, 1]"], [found.fetch("Shop::Other").superclass.path, found.fetch("Shop::Plain").superclass.path]
    assert_equal 1, Sigfactory::Outline.references(text).count { _1.path.end_with?("]") }
  end

  def test_tags_are_the_names_called_on_the_tag_builder
    text = <<~RUBY
      module Badges
        def badge(label)
          tag.status_badge(label, class: "badge") { tag.span(label) }
          view.tag.ignored
          tag(:div).ignored
          tag.Upper
        end
      end
    RUBY
    assert_equal %w[span status_badge], Sigfactory::Outline.tags(text)
    assert_equal [], Sigfactory::Outline.tags("tag.broken(\n")
  end

  def test_a_text_that_does_not_parse_defines_nothing
    assert_equal({}, outline("class Shop\n  def broken(\nend\n"))
  end
  # A write whose value reads the same variable on the same self, and an
  # operator write. A read of another variable, a read in a def of the
  # value, and `||=` are none.
  def test_self_writes_are_the_writes_whose_value_reads_the_variable
    text = <<~RUBY
      class Shelf
        def sort(other)
          @rows = @rows.where(kept: true)
          @rows = other.rows
          @count += 1
          @mark ||= :new
          @box = Class.new { def box = @box }
          @tags = [@tags, @rows].compact
        end
      end
    RUBY
    assert_equal [[3, "@rows"], [5, "@count"], [8, "@tags"]], Sigfactory::Outline.self_writes(text)
    assert_equal [[3, "@rows", "@rows"], [4, "@rows", "@rows"], [5, "@count", "@count"], [8, "@tags", "@rows"], [8, "@tags", "@tags"]].reject { _1 == [4, "@rows", "@rows"] },
                 Sigfactory::Outline.variable_reads(text)
  end

  # A write of a variable is any assignment of it, a target of several, or
  # instance_variable_set with its name as a literal. A read, another
  # variable, and a computed name are no write of it. A write on self in a
  # class is on that class's object; one on another receiver is on none.
  def test_writes_are_the_named_variables_the_text_assigns
    text = <<~RUBY
      class Stamp
        def press(other, name)
          @_seal = :wax
          @_ink ||= :red
          @_count += 1
          @_left, @_right = 1, 2
          other.instance_variable_set(:@_page, 3)
          instance_variable_set("@_sheet", 4)
          instance_variable_set(name, 5)
          @_read
        end
      end
    RUBY
    names = %w[@_seal @_ink @_count @_left @_right @_page @_sheet @_read @_gone]
    assert_equal [["@_count", "Stamp"], ["@_ink", "Stamp"], ["@_left", "Stamp"], ["@_page", nil], ["@_right", "Stamp"], ["@_seal", "Stamp"], ["@_sheet", "Stamp"]],
                 Sigfactory::Outline.writes_on(text, names).sort_by(&:first)
    assert_empty Sigfactory::Outline.writes_on(text, %w[@_read])
    assert_empty Sigfactory::Outline.writes_on("@_seal = (", %w[@_seal])
  end

  # A write in a module, at the top, in class << self, or in a block
  # that can run on another object is on no class's object. A class
  # nested in another is named with its nesting.
  def test_a_write_on_another_self_has_no_class
    text = <<~RUBY
      @_ink = 0
      module Ledger
        def keep = @_ink = 1
        class Page
          def turn = @_ink = 2
          class << self
            def tear = @_ink = 3
          end
          def copy = Page.class_eval { @_ink = 4 }
          def make = Class.new { def ink = @_ink = 5 }
          def each_line = [1].each { @_ink = 6 }
        end
      end
    RUBY
    # Seven writes: at the top, in the module, in class << self, in the
    # blocks of class_eval and Class.new, and two on a Page.
    assert_equal({ nil => 5, "Ledger::Page" => 2 }, Sigfactory::Outline.writes_on(text, %w[@_ink]).map(&:last).tally)
  end

  # An alias copies what Ruby finds first, a prepended module included.
  def test_prepended_names_the_classes_a_module_may_be_prepended_to
    text = <<~RUBY
      class Own
        prepend Marked
      end
      class Lonely
        class << self
          prepend Marked
        end
      end
      class Single
        singleton_class.prepend(Marked)
      end
      class Included
        include Marked
      end
      Outside.prepend(Marked)
      Opened.class_eval { def x = 1 }
      Sent.send(:prepend, Marked)
    RUBY
    assert_equal %w[Lonely Opened Outside Own Sent Single], Sigfactory::Outline.prepended(text)
  assert_empty Sigfactory::Outline.prepended("class Plain\n  include Marked\nend\n")
  assert_equal %w[Plated], Sigfactory::Outline.prepended("module Plated\n  prepend Marked\nend\n")
  # A hook prepends to whichever class includes the module.
  [
    "module Hooked\n  def self.included(base) = base.prepend(Marked)\nend\n",
    "module Hooked\n  included do\n    prepend Marked\n  end\nend\n",
    "module Hooked\n  def self.included(base)\n    base.send(:prepend, Marked)\n  end\nend\n",
    "prepend Marked\n"
  ].each { assert_equal [Sigfactory::Outline::ANY_CLASS], Sigfactory::Outline.prepended(_1), _1 }
  assert_empty Sigfactory::Outline.prepended("class Box\n  def call(other) = other.send(:width)\nend\n")
end

  # A class is mixed where its statement names a superclass, a body or a
  # def of it calls include, extend, or prepend on self, another class
  # names it as a superclass, or the text mixes a module into it, or may,
  # from outside.
  def test_mixed_names_the_classes_that_are_not_plain
    text = <<~RUBY
      class Plain
        def initialize = @_ink = 1
      end
      class Child < Base
      end
      class Extended
        def initialize = extend(Inks)
      end
      class Included
        include Inks
      end
      class Opened
        class << self
          include Inks
        end
      end
      Outside.include(Inks)
      Reopened.class_eval { }
      Sent.send(:include, Inks)
      Made = Class.new(Maker)
      module Inks
        include Ink
      end
    RUBY
    assert_equal %w[Base Child Extended Included Maker Opened Outside Reopened Sent], Sigfactory::Outline.mixed(text)
    assert_empty Sigfactory::Outline.mixed("class Plain < Object\nend\n")
    assert_empty Sigfactory::Outline.mixed("class Plain (\n")
  end

  # A call of a method is a call by its name on any receiver, a write of
  # an attribute, or send, public_send, __send__, or method with the name
  # as a literal. A def of the name, a symbol, and a computed name are no call.
  def test_calls_are_the_named_methods_the_text_calls
    text = <<~RUBY
      class Hand
        def press!(stamp) = stamp
        def over(stamp, other, name)
          stamp.set_seal!(other)
          self.seal = other
          stamp.public_send(:ink!, other)
          stamp.send("count!", 1)
          stamp.method(:dab!)
          stamp.send(name, 2)
          [:wipe!]
        end
      end
    RUBY
    names = %w[set_seal! seal= ink! count! dab! press! wipe! gone!]
    assert_equal %w[set_seal! seal= ink! count! dab!], Sigfactory::Outline.calls(text, names)
    assert_empty Sigfactory::Outline.calls("stamp.set_seal!(", %w[set_seal!])
  end

  # bare_outside: false leaves out a call with no receiver written outside
  # every class and module body, as a test's block holds one; a call with a
  # receiver, and one in a class or module body, still count.
  def test_calls_can_leave_out_bare_calls_outside_every_body
    text = <<~RUBY
      describe "a crate" do
        it { process(box) }
        it { mailer.flush(box) }
      end
      module Helpers
        def again = process(box)
      end
    RUBY
    assert_equal %w[process flush], Sigfactory::Outline.calls(text, %w[process flush])
    assert_equal %w[process flush], Sigfactory::Outline.calls(text, %w[process flush], bare_outside: false)
    assert_equal %w[flush], Sigfactory::Outline.calls(text.sub(/module Helpers.*end\n/m, ""), %w[process flush], bare_outside: false)
  end

  # A block that runs on another self, a FactoryBot definition, whose
  # blocks hand a name on to the record they build, and a def outside
  # every block, which every object answers, still count a bare call.
  def test_calls_count_a_bare_call_whose_self_may_be_a_record
    ["it { crate.instance_eval { process } }", "FactoryBot.define do\n  factory :crate do\n    after(:build) { process }\n  end\nend",
     "Class.new(Crate) do\n  def again = process\nend", "def again = process", "describe Crate do\n  Crate.class_eval { process }\nend"].each do |text|
      assert_equal %w[process], Sigfactory::Outline.calls(text, %w[process], bare_outside: false), text
    end
    assert_empty Sigfactory::Outline.calls("describe Crate do\n  def again = process\n  it { again }\nend", %w[process], bare_outside: false)
  end

  # A module can call on its self what its body calls, writes, defines,
  # or spells as a symbol, on any receiver, over every place it is
  # opened; one that sends a name it does not spell may call any.
  def test_module_calls_are_what_each_module_can_call_on_its_self
    text = <<~RUBY
      module Stamped
        module Inked
          def dab = ink(self.color ||= 1)
          before_save :dry
        end
      end
      class Desk
        module Drawer
          def open(name) = public_send(name)
        end
      end
      module Stamped::Inked
        def wipe; end
      end
    RUBY
    found = Sigfactory::Outline.module_calls(text)
    assert_equal %w[before_save color color= dab dry ink wipe], found.fetch("Stamped::Inked").sort
    assert_equal %w[before_save color color= dab dry ink], found.fetch("Stamped").sort
    assert_nil found.fetch("Desk::Drawer")
    assert_equal({}, Sigfactory::Outline.module_calls("class Desk\nend\n"))
  end
  # A def straight in a block that the caller names as run once is no
  # def in a block; one in a block inside it, one in another block, and
  # one in a module that does not extend the named module still are.
  def test_block_defs_leave_out_the_defs_of_a_block_that_runs_once
    text = <<~RUBY
      module Stamped
        extend ActiveSupport::Concern
        class_methods do
          def latest = 1
          def each_stamp
            [1].each { def inner = 2 }
          end
        end
        included do
          def hooked = 3
        end
      end
      module Plain
        class_methods do
          def other = 1
        end
      end
    RUBY
    assert_equal [4, 5, 6, 10, 15], Sigfactory::Outline.block_defs(text)
    assert_equal [6, 10, 15], Sigfactory::Outline.block_defs(text, once: ["ActiveSupport::Concern#class_methods"])
    assert_equal [4, 5, 6, 10, 15], Sigfactory::Outline.block_defs(text.sub("extend ActiveSupport::Concern", "extend Stamping"), once: ["ActiveSupport::Concern#class_methods"])
  end

  # The statements a class body runs with literal arguments, and the
  # files the text requires at its top, which every class of the text
  # notes as run where it is written.
  def test_a_class_notes_the_literal_statements_it_runs_and_the_requires_of_its_file
    text = "require \"rails/test_help\"\n\nclass Stamp\n  fixtures :all\n  fixtures name\n  helper(:a, \"b\", 1) { nil }\n  self.fixture_paths = [\"x\"]\n  setup :prepare\nend\n"
    assert_equal ["fixtures :all", "require \"rails/test_help\"", "setup :prepare"], outline(text).fetch("Stamp").ran.sort
  end
end
