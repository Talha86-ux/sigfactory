# frozen_string_literal: true

require "test_helper"
require "sigfactory/assigned"

# Whether each read of an instance variable is reached only after a
# write, on a made-up parcels controller, a subclass of it, a courier
# class, and a concern: a write earlier in the same action, a
# before_action that writes on every path that goes on, a private method
# the class calls after a write, initialize, and each case the text does
# not settle.
class AssignedTest < Minitest::Test
  APPLICATION = <<~RUBY
    class ApplicationController < ActionController::Base
      before_action :find_courier

      private

      def find_courier
        @courier = Courier.first
      end
    end
  RUBY

  PARCELS = <<~RUBY
    class ParcelsController < ApplicationController
      before_action :find_parcel, only: [:show, :update, :destroy]
      before_action :find_label, if: :labelled?
      helper_method :weight_text

      def index
        @parcels = Parcel.all
        @parcels.size
        @courier.name
      end

      def show
        weigh
        @label.upcase
      end

      def update = @parcel.update(weight: 1)
      def destroy = @parcel.destroy
      def new = @draft.title

      def report
        @total = 0
        [1, 2].each { @total += _1 }
        @total
      end

      private

      def find_parcel
        if params[:id]
          @parcel = Parcel.find(params[:id])
        else
          redirect_to root_path
        end
      end

      def find_label
        @label = "parcel"
      end

      def labelled? = true

      def weigh = @parcel.weight
      def weight_text = @parcel.weight.to_s

      def draft
        @draft = Parcel.new
      end
    end
  RUBY

  RETURNS = <<~RUBY
    class ReturnsController < ParcelsController
      def show = @parcel.weight
    end
  RUBY

  COURIER = <<~RUBY
    class Courier
      def initialize
        @route = []
      end

      def route = @route

      def stops
        @stops ||= []
        @stops.size
      end

      def leg = @leg

      def plan
        @leg = 1
      end
    end
  RUBY

  STAMPED = <<~RUBY
    module Stamped
      def stamp = @stamp
    end
  RUBY

  DEPOT = <<~RUBY
    class Depot
      def stamp
        @stamp = 1
      end
    end
  RUBY

  FILES = {
    "app/controllers/application_controller.rb" => APPLICATION,
    "app/controllers/parcels_controller.rb" => PARCELS,
    "app/controllers/returns_controller.rb" => RETURNS,
    "app/models/courier.rb" => COURIER,
    "app/models/concerns/stamped.rb" => STAMPED,
    "app/models/depot.rb" => DEPOT
  }.freeze

  ACTIONS = %w[destroy index new report show update].freeze

  # Each name where Ruby's source_location would put it: the line of its
  # def, in the first of the files that defines it.
  def place(files, path, name)
    line = files.fetch(path).lines.index { _1.match?(/\A\s*def #{Regexp.escape(name)}(\b|\z| |\()/) } or raise "no def #{name} in #{path}"
    Sigfactory::Facts::Place.new(path:, line: line + 1)
  end

  def defined(files, names)
    names.filter_map do |name|
      path = files.keys.find { files.fetch(_1).match?(/^\s*def #{Regexp.escape(name)}(\b|\z| |\()/) } or next
      [name, place(files, path, name)]
    end.to_h
  end

  def callback(method, only: nil, except: [], conditional: false)
    Sigfactory::Facts::ActionCallback.new(method:, only:, except:, conditional:)
  end

  def parcels_callbacks
    [callback("find_courier"), callback("find_parcel", only: %w[destroy show update]), callback("find_label", conditional: true)]
  end

  def controllers(files = PLAIN, parcels: parcels_callbacks)
    methods = ACTIONS + %w[find_courier find_parcel find_label labelled? weigh weight_text draft]
    parcels_place = defined(files, methods)
    returns_place = parcels_place.merge("show" => place(files, "app/controllers/returns_controller.rb", "show"))
    [
      Sigfactory::Facts::Controller.new(name: "::ApplicationController", actions: [], callbacks: [callback("find_courier")], defined: defined(files, %w[find_courier])),
      Sigfactory::Facts::Controller.new(name: "::ParcelsController", actions: ACTIONS, callbacks: parcels, defined: parcels_place),
      Sigfactory::Facts::Controller.new(name: "::ReturnsController", actions: ACTIONS, callbacks: parcels, defined: returns_place)
    ]
  end

  # The parcels controller without the helper method, so no symbol names
  # a method that reads the parcel and no private method goes uncalled.
  PLAIN = FILES.merge("app/controllers/parcels_controller.rb" => PARCELS.sub("  helper_method :weight_text\n", "").sub("  def weight_text = @parcel.weight.to_s\n", "")).freeze

  #: (String) -> Array[String]
  def settled_in_basket(methods)
    text = "class Basket\n  #{methods}\nend\n"
    Sigfactory::Assigned.variables({ "lib/basket.rb" => text }, [], plain: true).select(&:settled?).map(&:name)
  end

  def verdicts(files: PLAIN, controllers: self.controllers(files))
    Sigfactory::Assigned.variables(files, controllers).to_h { ["#{_1.owner} #{_1.name}", _1] }
  end

  def test_a_write_earlier_in_the_same_action_settles_the_reads_after_it
    assert verdicts.fetch("::ParcelsController @parcels").settled?
  end

  def test_a_before_action_that_writes_on_every_path_that_goes_on_settles_the_actions_it_runs_for
    found = verdicts
    assert found.fetch("::ApplicationController @courier").settled?
    assert found.fetch("::ParcelsController @parcel").settled?
  end

  def test_an_action_the_callback_does_not_run_for_keeps_nil
    found = verdicts(controllers: controllers(PLAIN, parcels: parcels_callbacks.map { _1.method == "find_parcel" ? _1.with(only: %w[show update]) : _1 }))
    parcel = found.fetch("::ParcelsController @parcel")
    refute parcel.settled?
    assert_equal ["app/controllers/parcels_controller.rb", 17], [parcel.path, parcel.line]
    assert_equal "::ParcelsController#destroy is an action that no before_action writes it for", parcel.reason
  end

  def test_a_callback_another_condition_decides_settles_nothing
    label = verdicts.fetch("::ParcelsController @label")
    refute label.settled?
    assert_equal 13, label.line
  end

  def test_a_private_method_counts_where_every_call_of_it_follows_a_write
    assert verdicts.fetch("::ParcelsController @parcel").settled?
    files = PLAIN.merge("app/controllers/parcels_controller.rb" => PLAIN.fetch("app/controllers/parcels_controller.rb").sub("    weigh\n", "    @label.upcase\n"))
    parcel = verdicts(files:).fetch("::ParcelsController @parcel")
    refute parcel.settled?
    assert_equal "::ParcelsController#weigh is called before a write, or nothing in the class calls it", parcel.reason
  end

  def test_a_method_a_symbol_names_can_run_before_a_write
    parcel = verdicts(files: FILES).fetch("::ParcelsController @parcel")
    refute parcel.settled?
    assert_equal "::ParcelsController#weight_text is named by a symbol, so Rails or a send can run it before a write", parcel.reason
  end

  def test_a_private_method_called_before_the_write_keeps_nil
    draft = verdicts.fetch("::ParcelsController @draft")
    refute draft.settled?
    assert_equal "::ParcelsController#new is an action that no before_action writes it for", draft.reason
  end

  def test_a_subclass_reads_the_variable_too
    found = verdicts(controllers: controllers(PLAIN).map { _1.name == "::ReturnsController" ? _1.with(callbacks: [callback("find_courier"), callback("find_parcel", only: %w[destroy update])]) : _1 })
    parcel = found.fetch("::ParcelsController @parcel")
    refute parcel.settled?
    assert_equal ["app/controllers/returns_controller.rb", 2], [parcel.path, parcel.line]
  end

  def test_a_plain_class_needs_a_write_on_every_path_through_initialize
    text = <<~RUBY
      class Basket
        def initialize(empty)
          @count = 0
          @label ||= "new"
          return if empty
          @item = "plum"
        end

        def fill = @price = 3
      end
    RUBY
    variables = Sigfactory::Assigned.variables({ "lib/basket.rb" => text }, [], plain: true)
    assert_equal ["@count", "@label"], variables.select(&:settled?).map(&:name)
  end

  # Active Record makes a record it reads with allocate and init_with, so
  # `User.first.cache` is nil even though initialize writes @cache.
  def test_initialize_does_not_settle_a_record_that_active_record_loads
    text = <<~RUBY
      class ApplicationRecord < ActiveRecord::Base
      end
      class User < ApplicationRecord
        def initialize(*)
          super
          @cache = {}
        end
        def cache = @cache
      end
      class Tag
        def initialize = @cache = {}
        def cache = @cache
      end
    RUBY
    [{}, { models: ["User"] }].each do |models|
      found = Sigfactory::Assigned.variables({ "app/models/user.rb" => text }, [], **models)
      refute found.find { _1.owner == "::User" }.settled?
      assert found.find { _1.owner == "::Tag" }.settled?
    end
    found = Sigfactory::Assigned.variables({ "app/models/user.rb" => text.sub(" < ApplicationRecord", "") }, [], models: ["User"])
    refute found.find { _1.owner == "::User" }.settled?
    # A gem's abstract class the texts do not define, and a class of the
    # app between it and the model.
    layered = "class Layer < Gem::Record\n  def initialize(*)\n    super\n    @cache = {}\n  end\n  def cache = @cache\nend\nclass User < Layer\nend\n"
    found = Sigfactory::Assigned.variables({ "app/models/user.rb" => layered }, [], models: ["User"])
    refute found.find { _1.owner == "::Layer" }.settled?
  end

  # `@stops ||= []` reads an unset @stops only to write over it.
  def test_initialize_settles_a_read_and_so_does_a_first_read_by_or_assignment
    found = verdicts
    assert found.fetch("::Courier @route").settled?
    assert found.fetch("::Courier @stops").settled?
    leg = found.fetch("::Courier @leg")
    refute leg.settled?
    assert_equal "::Courier#leg reads it before a write", leg.reason
  end

  # A memo that only `@x ||= v` takes has no nil: the nil of the unset
  # variable is never handed on, since v takes its place at once.
  def test_a_plain_memo_that_only_or_assignment_takes_has_no_nil
    assert_equal ["@price"], settled_in_basket("def price = @price ||= 1")
  end

  # `&&=` and `+=` hand on the old value, nil included.
  def test_and_assignment_and_operator_assignment_still_read_the_old_value
    assert_empty settled_in_basket("def price = @price ||= 1\n  def double = @price &&= 2")
    assert_empty settled_in_basket("def price = @price ||= 1\n  def bump = @price += 1")
  end

  # A bare read in another method, defined?, or instance_variable_get can
  # come before the first `||=`, and sees nil.
  def test_another_read_of_a_memo_keeps_nil
    assert_empty settled_in_basket("def price = @price ||= 1\n  def show = @price.to_s")
    assert_empty settled_in_basket("def price = @price ||= 1\n  def set? = defined?(@price)")
    assert_empty settled_in_basket("def price = @price ||= 1\n  def peek = instance_variable_get(:@price)")
    assert_empty settled_in_basket("def price = @price ||= 1\n  def peek(name) = instance_variable_get(name)")
  end

  # v runs while the variable is still unset.
  def test_a_read_in_the_value_of_or_assignment_keeps_nil
    assert_empty settled_in_basket("def price = @price ||= @price.to_i")
    assert_empty settled_in_basket("def price = @price ||= base\n  def base = @price.to_i")
  end

  # The same holds in an app, where every way into a method counts.
  def test_an_app_memo_keeps_nil_where_a_text_fetches_it
    files = PLAIN.merge("lib/peek.rb" => "class Peek\n  def peek(courier) = courier.instance_variable_get(:@stops)\nend\n")
    refute verdicts(files:).fetch("::Courier @stops").settled?
  end

  def test_a_write_in_a_block_does_not_count_after_the_block
    total = verdicts.fetch("::ParcelsController @total")
    assert total.settled?
    found = verdicts(files: FILES.merge("app/controllers/parcels_controller.rb" => PARCELS.sub("    @total = 0\n", "")))
    refute found.fetch("::ParcelsController @total").settled?
  end

  def test_a_read_in_a_module_settles_nothing
    stamp = verdicts.fetch("::Depot @stamp")
    refute stamp.settled?
    assert_equal "a module reads it", stamp.reason
  end

# raise and fail end a path only as Kernel defines them: a def of the
# name in the app may return, and then the read after it can find nil.
def test_a_fail_the_app_defines_does_not_end_the_path
  text = "class Tray\n  def fail = nil\n\n  def initialize(full)\n    if full\n      @x = 1\n    else\n      fail\n    end\n  end\n\n  def value = @x\nend\n"
  refute Sigfactory::Assigned.variables({ "lib/tray.rb" => text }, [], plain: true).first.settled?
  kernel = text.sub("  def fail = nil\n\n", "")
  assert Sigfactory::Assigned.variables({ "lib/tray.rb" => kernel }, [], plain: true).first.settled?
end

  # define_method and alias_method with a string, the attribute macros,
  # and a name the text does not spell define fail as surely as a def.
  def test_a_fail_defined_without_a_def_does_not_end_the_path
    text = "class Tray\n  DEFINE\n\n  def initialize(full)\n    if full\n      @x = 1\n    else\n      fail\n    end\n  end\n\n  def value = @x\nend\n"
    ["define_method(\"fail\") { nil }", "attr_reader :fail", "attr :fail", "attr_accessor \"fail\"", "alias_method \"fail\", :to_s",
     "define_method(name) { nil }", "attr_reader name"].each do |line|
      refute Sigfactory::Assigned.variables({ "lib/tray.rb" => text.sub("DEFINE", line) }, [], plain: true).first.settled?, line
    end
    assert Sigfactory::Assigned.variables({ "lib/tray.rb" => text.sub("DEFINE", "attr_writer :fail") }, [], plain: true).first.settled?
  end

  def test_a_generated_reader_can_run_before_the_first_write
    ["attr_reader :label", "self.attr_accessor 'label'", "attr :label", "private attr_reader :label",
     "attr_reader :other, :label", "attr_reader key", "attr_reader :label if enabled"].each do |declaration|
      src = "class C; #{declaration}; def put; @label = 1; end; end"
      refute Sigfactory::Assigned.variables({ "c.rb" => src }, []).fetch(0).settled?, declaration
    end
    ["alias title label", "alias_method :title, :label"].each do |rename|
      src = "class C; attr_reader :label; #{rename}; def initialize; title; @label = 1; end; end"
      refute Sigfactory::Assigned.variables({ "c.rb" => src }, []).fetch(0).settled?, rename
    end
    early = "class C; attr_reader :label; def initialize; label; @label = 1; end; end"
    refute Sigfactory::Assigned.variables({ "c.rb" => early }, []).fetch(0).settled?
    ["def initialize; inspect_label; @label = 1; end; def inspect_label = label",
     "def initialize(value = label); @label = 1; end",
     "def initialize; hand_off(self); @label = 1; end",
     "def initialize; super; @label = 1; end"].each do |init|
      src = "class C; attr_reader :label; #{init}; end"
      refute Sigfactory::Assigned.variables({ "c.rb" => src }, []).fetch(0).settled?, init
    end
    child = "class C; attr_reader :label; def initialize; @label = 1; end; end; class D < C; def initialize; end; end"
    refute Sigfactory::Assigned.variables({ "c.rb" => child }, []).fetch(0).settled?
    ["class Child < C; attr_reader :label; end", "module M; attr_reader :label; end"].each do |extra|
      src = "class C; def put; @label = 1; end; end; #{extra}"
      refute Sigfactory::Assigned.variables({ "c.rb" => src }, []).fetch(0).settled?
    end
  end

  # A def that initialize runs before its write sees nil there, whatever
  # way it is reached: directly, in a block, by a name, through super, or
  # on self handed on. Only a reader of another variable leaves it settled.
  def test_a_method_initialize_runs_before_the_write_can_read_nil
    box = "class Box\n  def initialize\n    @y = %s\n    @x = 1\n  end\n  def peek = @x\n  def y = @y\nend\n"
    x = ->(src) { Sigfactory::Assigned.variables({ "box.rb" => src }, []).find { _1.name == "@x" } }
    ["peek", "self.peek", "instance_exec { peek }", "tap { break peek }", "send(:peek)", "method(:peek).call",
     "instance_variable_get(:@x)", "Helper.new(self)", "instance_exec(&HOOK)",
     "self.tap { $seen = _1.peek }", "then { _1.peek }", "self.itself.peek", "self.then(&:peek)", "dup.peek"].each do |expr|
      refute x.(format(box, expr)).settled?, expr
    end
    # Kernel methods that neither yield self nor return it keep it settled.
    ["2", "puts 1", "raise ArgumentError if $stop", "format(\"%d\", 1)"].each { assert x.(format(box, _1)).settled?, _1 }
    assert x.(box.sub("@x\n", "@y\n").then { format(_1, "peek") }).settled?
    sub = "class Base\n  def initialize\n    @y = peek\n  end\nend\nclass Box < Base\n  def initialize\n    super\n    @x = 1\n  end\n  def peek = @x\nend\n"
    refute x.(sub).settled?
    # A Kernel name that a text gives a method of its own is not Kernel's.
    [["puts.peek", "alias puts tap"], ["srand { _1.peek }", "module Kernel\n  def srand(*) = yield(self)\nend"],
     ["rand.peek", "class Object\n  def rand = self\nend"], ["raise.peek", "Object.send(:define_method, :raise) { |*| self }"]].each do |expr, extra|
      refute x.(format(box, expr) + extra).settled?, extra
    end
    nested = "class Box\n  def initialize\n    prepare\n    @x = 1\n  end\n  def prepare = @y = peek\n  def peek = @x\nend\n"
    refute x.(nested).settled?
    # An override in a class derived from the owner runs in its objects.
    child = "class Box\n  def initialize\n    @y = peek\n    @x = 1\n  end\n  def peek = 0\n  def x = @x\nend\nclass Lid < Box\n  def peek = @x\nend\n"
    refute x.(child).settled?
  end

  def test_a_generated_reader_keeps_an_initialized_or_unrelated_field_settled
    ["class C; attr_reader :label; def initialize; @label = 1; end; end",
     "class C; attr_reader :label; def initialize(value); @label = value; label; end; end",
     "class C; attr_writer :label; def put; @label = 1; end; end",
     "class C; def put; @label = 1; end; end; class D; attr_reader :label; end"].each do |src|
      assert Sigfactory::Assigned.variables({ "c.rb" => src }, []).fetch(0).settled?
    end
  end

  def test_allocate_can_skip_the_constructor_write
    src = 'class Hidden; attr_reader :label; def initialize; @label = "ok"; end; def read = @label; end'
    ["class Hidden; def self.blank = allocate; end", "Hidden.allocate", "Hidden.send(:allocate)",
     "class Hidden; def self.blank = public_method(:allocate).call; end",
     "class Hidden; def self.blank = Class.instance_method(:allocate).bind_call(self); end",
     "class Hidden; def self.blank = method('allocate').call; end",
     "class Hidden; class << self; alias blank allocate; end; end",
     "[Hidden].map(&:allocate)",
     "class Child < Hidden; end; Child.allocate", "klass.allocate"].each do |path|
      [true, false].each do |plain|
        refute Sigfactory::Assigned.variables({ "c.rb" => src + "; " + path }, [], plain:).fetch(0).settled?, path
      end
    end
    other = "class Other; def self.blank = allocate; end"
    assert Sigfactory::Assigned.variables({ "c.rb" => src + "; " + other }, []).fetch(0).settled?
  end

  # Psych.safe_load with the class permitted, YAML.unsafe_load, and
  # Marshal.load build an object with allocate inside the library, so the
  # text names no allocate; a reflection or an eval can do the same.
  # Only a program that names none of them settles a read by initialize.
  def test_a_loader_or_reflection_can_skip_the_constructor_write
    src = "class Box; def initialize; @x = 1; end; def v = @x; end"
    assert Sigfactory::Assigned.variables({ "box.rb" => src }, [], plain: true).fetch(0).settled?
    ['Psych.safe_load("--- !ruby/object:Box {}", permitted_classes: [Box])',
     'YAML.unsafe_load(text)', "Marshal.load(bytes)", "::Psych.load(text)", "Oj.load(text)",
     "box.remove_instance_variable(:@x)",
     "eval(code)", "Box.class_eval(code)", "Other.class_eval('def self.make = Box.allocate')",
     "Box.define_method(:reset) { @x = nil }", "Box.prepend(mod)", "Box.include(mod)",
     "Box.send(name)", "Box.public_send(name, :x)", "Box.method(name).call", "class Other; def self.go(name) = send(name); end", "class Other; def go(name) = [1].each { send(name) }; end",
     "class Box; def init_with(coder) = nil; end", "class Box; def marshal_load(data) = nil; end",
     "Box.class_eval { def initialize = nil }", "Box.singleton_class.prepend(Mod)",
     "module M; def self.included(base) = nil; end; class Box; include M; end",
     "module M; included { attr_reader :y }; end; class Box; include M; end",
     "module M; def initialize = nil; end; class Box; include M; end",
     "class Box; include Rails.application.routes.url_helpers; end",
     "class Box; prepend Comparable; end", "klass.class_eval { }", "class Box; alias_method :initialize, :v; end",
     "class Box; alias initialize v; end", "class Box; remove_method(name); end",
     "class Box; def"].each do |line|
      [true, false].each do |plain|
        found = Sigfactory::Assigned.variables({ "box.rb" => src, "use.rb" => line }, [], plain:)
        refute found.find { _1.owner == "::Box" }.settled?, line
      end
    end
    # A write by reflection is for the variable-set analysis to type. A
    # library class reopened, a module of the texts with no initialize or
    # hook, and Comparable reach no Box built without initialize.
    ["Box.new.v", "Box.send(:new).v", "JSON.parse(text)", "Object.const_get(:Box)", "box.instance_exec { @y = 2 }", "box.instance_eval('@y = 2')", "class Other; def go(name) = send(name); end",
     "Other.class_eval { def initialize = nil }", "Other.singleton_class.prepend(Mod)",
     "module M; def helper = 1; end; class Box; include M; end", "class Box; include Comparable; end",
     "class Other; def marshal_load(data) = nil; end", "class Box; alias_method :heading, :v; alias label v; end"].each do |line|
      assert Sigfactory::Assigned.variables({ "box.rb" => src, "use.rb" => line }, [], plain: true).find { _1.owner == "::Box" }.settled?, line
    end
  end
end
