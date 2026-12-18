# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "sigfactory/contracts"
require "sigfactory/definitions"

# What Definitions says of a def in a file once Ruby has loaded it: the
# digest of its body, and whether its owner answers the name with it.
class DefinitionsTest < Minitest::Test
  SHEET = <<~RUBY
    module DefinitionsProbe
      class Sheet
        def fold(times) = times * 2

        def crease(at)
          at
        end

        def crease(at, deep = 1)
          [at, deep]
        end

        def tear = :torn

        def press = :flat

        def roll = :rolled
        undef_method :roll

        def self.blank = new

        class << self
          def ruled(lines) = lines
        end

        [1].each do
          def stamp = :stamped
        end
      end

      module Folding
        def halve = 1
      end

      class Card < Sheet
        include Folding
      end
    end
  RUBY

  OTHER = <<~RUBY
    module DefinitionsProbe
      module Loud
        def tear = super
      end

      class Sheet
        prepend Loud
        prepend(Module.new { def blank = super })

        def press = :pressed
      end
    end
  RUBY

  # What stands between a class and Sheet when Sheet's method is asked for.
  AHEAD = <<~RUBY
    module DefinitionsProbe
      class Card
        def fold(times) = super + 1
      end

      module Thick
        def tear = :thick
      end

      class Board < Sheet
        include Thick
      end

      class Scrap < Sheet
        undef_method :press
      end

      Sheet.attr_reader :weight
    end
  RUBY

  def setup
    @dir = File.realpath(Dir.mktmpdir)
    @file = File.join(@dir, "sheet.rb")
    File.write(@file, SHEET)
    File.write(File.join(@dir, "other.rb"), OTHER)
    Object.send(:remove_const, :DefinitionsProbe) if Object.const_defined?(:DefinitionsProbe)
    load @file
    load File.join(@dir, "other.rb")
  end

  def teardown = FileUtils.remove_entry(@dir)

  def running(key) = Sigfactory::Definitions.running(key, @file, SHEET, @dir)

  def test_the_def_the_owner_answers_with_is_active
    assert_equal ["active", nil], running("DefinitionsProbe::Sheet#fold@0")
    assert_equal ["active", nil], running("DefinitionsProbe::Sheet#crease@1")
    assert_equal ["active", nil], running("DefinitionsProbe::Sheet::<<self#ruled@0")
    assert_equal ["active", nil], running("DefinitionsProbe::Folding#halve@0")
  end

  def test_ownership_is_independent_of_module_hooks
    sheet = DefinitionsProbe::Sheet
    initial = sheet.instance_method(:fold)
    sheet.define_method(:fold) { |_| :changed }
    sheet.define_singleton_method(:instance_method) { |_| initial }
    assert_equal :changed, sheet.new.fold(1)
    assert_equal "displaced", running("DefinitionsProbe::Sheet#fold@0").first

    child = Class.new(sheet)
    wrapper = Module.new { def fold(_) = :wrapper }
    def wrapper.equal?(_) = true
    child.prepend(wrapper)
    assert_nil Sigfactory::Definitions.own_method(child, :fold)
    assert_equal sheet, Sigfactory::Definitions.answered(child, :fold, sheet).owner
  end

  def test_a_private_target_cannot_claim_public_visibility
    sheet = DefinitionsProbe::Sheet
    sheet.send(:private, :fold)
    def sheet.public_method_defined?(_) = true
    assert_nil Sigfactory::Definitions.public_target(sheet, :fold)
  end

  def test_an_earlier_def_of_the_name_in_the_file_does_not_run
    assert_equal ["displaced", "DefinitionsProbe::Sheet#crease@1 answers"], running("DefinitionsProbe::Sheet#crease@0")
  end

  def test_a_prepended_module_answers_first
    assert_equal ["displaced", "DefinitionsProbe::Loud is prepended and answers first"], running("DefinitionsProbe::Sheet#tear@0")
  end

  # The answer goes into the facts, which must be the same on each boot.
  def test_a_prepended_module_with_no_name_puts_no_address_in_the_answer
    DefinitionsProbe::Sheet.singleton_class.prepend(Module.new { def blank = super })
    assert_equal ["displaced", "a module with no name is prepended and answers first"], running("DefinitionsProbe::Sheet.blank@0")
  end

  def test_a_def_of_another_file_is_named_from_the_apps_folder
    assert_equal ["displaced", "defined again in other.rb"], running("DefinitionsProbe::Sheet#press@0")
  end

  def test_a_name_the_owner_no_longer_answers_is_displaced
    assert_equal ["displaced", "DefinitionsProbe::Sheet does not answer the name"], running("DefinitionsProbe::Sheet#roll@0")
  end

  def test_an_owner_the_app_cannot_load_is_unloaded
    assert_equal ["unloaded", "the app cannot load DefinitionsProbe::Scroll"], running("DefinitionsProbe::Scroll#fold@0")
  end

  def test_a_key_that_names_no_owner_is_unsettled
    assert_equal ["unsettled", "the nesting names no class or module"], running("<<self#fold@0")
    assert_equal ["unsettled", "DefinitionsProbe::Card does not define the name itself"], running("DefinitionsProbe::Card#fold@0")
  end

  def typed(owner, name)
    File.write(File.join(@dir, "ahead.rb"), AHEAD)
    load File.join(@dir, "ahead.rb") unless DefinitionsProbe.const_defined?(:Board)
    Sigfactory::Definitions.typed([{ "owner" => "DefinitionsProbe::#{owner}", "name" => name }], @dir).fetch(0).except(:owner, :name)
  end

  def test_ahead_does_not_dispatch_to_the_modules_it_checks
    base = Class.new { def sample = :base }
    child = Class.new(base)
    layer = Module.new { def sample = :other }
    child.prepend(layer)
    child.define_singleton_method(:instance_method) { |name| base.instance_method(name) }
    def layer.equal?(_) = true
    def layer.hash = raise("called hash")
    def layer.singleton_class? = raise("called singleton_class?")
    def layer.is_a?(_) = raise("called is_a?")
    assert_equal :other, child.new.sample
    assert_equal [{ name: nil, kind: "module" }], Sigfactory::Definitions.ahead(base, :sample)
  end

  def test_a_method_a_contract_types_is_named_by_its_file
    assert_equal({ state: "defined", gem: nil, path: "sheet.rb", defined_as: "def", defined_by: nil, reads: nil, ahead: [] }, typed("Sheet", "crease"))
    # A reader that a call defines is named by the digest of that call.
    weight = typed("Sheet", "weight")
    call = Prism.parse(AHEAD).value.statements.body.first.body.body.last
    assert_equal({ state: "defined", gem: nil, path: "ahead.rb", defined_as: "statement", defined_by: Sigfactory::TreeDigest.of(call, Encoding::UTF_8), reads: "@weight", ahead: [] }, weight)
    assert_equal({ state: "defined", gem: nil, path: "sheet.rb", defined_as: "def", defined_by: nil, reads: nil, ahead: [] }, typed("Folding", "halve"))
    found = Sigfactory::Definitions.typed([{ "owner" => "Minitest::Test", "name" => "run" }], @dir).fetch(0)
    assert_equal ["Minitest::Test", "run", "defined", "minitest", "lib/minitest/test.rb"], found.values_at(:owner, :name, :state, :gem, :path)
  end

  # A library that makes a method when one of its defs runs, as Devise's
  # define_helpers does for each mapping with class_eval and __FILE__ and
  # __LINE__: Ruby names a line inside that def, and the answer names the
  # def by its key.
  MAKER = <<~'RUBY'
    module DefinitionsProbe
      module Desk
        def self.seat(name)
          class_eval <<-METHODS, __FILE__, __LINE__ + 1
            def current_#{name}
              @current_#{name} ||= name
            end
          METHODS
          define_method("#{name}_seated?") { !!public_send("current_#{name}") }
        end

        seat(:clerk)
      end
    end
  RUBY

  def test_a_method_a_def_of_the_library_makes_is_named_by_that_def
    File.write(File.join(@dir, "desk.rb"), MAKER)
    load File.join(@dir, "desk.rb")
    asked = [{ "owner" => "DefinitionsProbe::Desk", "name" => "current_clerk" }, { "owner" => "DefinitionsProbe::Desk", "name" => "clerk_seated?" }]
    made = { state: "defined", gem: nil, path: "desk.rb", defined_as: "generated", defined_by: "DefinitionsProbe::Desk.seat@0", reads: nil, ahead: [] }
    assert_equal [made, made], Sigfactory::Definitions.typed(asked, @dir).map { _1.except(:owner, :name) }
    # The same method written as a def of its own is a def.
    assert_equal "def", typed("Sheet", "fold").fetch(:defined_as)
  end

  def test_what_answers_the_name_ahead_of_the_owner_is_listed
    assert_equal({ state: "defined", gem: nil, path: "sheet.rb", defined_as: "def", defined_by: nil, reads: nil, ahead: [{ name: "DefinitionsProbe::Card", kind: "class" }] }, typed("Sheet", "fold"))
    # A module prepended to the owner and one included in a subclass
    # both stand before the owner's own def.
    assert_equal [{ name: "DefinitionsProbe::Loud", kind: "module" }, { name: "DefinitionsProbe::Thick", kind: "module" }], typed("Sheet", "tear").fetch(:ahead)
    # A class that removed the name answers with nothing.
    assert_equal({ state: "defined", gem: nil, path: "other.rb", defined_as: "def", defined_by: nil, reads: nil, ahead: [{ name: "DefinitionsProbe::Scrap", kind: "class" }] }, typed("Sheet", "press"))
  end

  def test_one_with_no_name_is_listed_by_its_kind
    card = DefinitionsProbe::Card.new
    card.singleton_class.define_method(:halve) { 2 }
    assert_equal [{ name: nil, kind: "singleton" }], typed("Folding", "halve").fetch(:ahead)
    DefinitionsProbe::Card.prepend(Module.new { def halve = 3 })
    assert_equal [{ name: nil, kind: "module" }, { name: nil, kind: "singleton" }], typed("Folding", "halve").fetch(:ahead)
    assert card
  end

  # The singleton of a class or module is named by it, so the signatures
  # can say whether that one declares the method itself.
  def test_the_singleton_of_a_class_is_named_by_the_class
    stamping = DefinitionsProbe.const_set(:Stamping, Module.new { def stamp_all = 1 })
    DefinitionsProbe.const_set(:Press, Class.new { extend stamping })
    assert_equal [], typed("Stamping", "stamp_all").fetch(:ahead)
    DefinitionsProbe::Press.define_singleton_method(:stamp_all) { 2 }
    assert_equal [{ name: "DefinitionsProbe::Press", kind: "singleton" }], typed("Stamping", "stamp_all").fetch(:ahead)
  end

  # Ruby says which methods are its own readers of a variable. The same
  # name made any other way reads as no reader, the alias of a reader as
  # attr_internal leaves one reads the attribute's variable, and a method
  # written in C reads as none.
  def test_only_rubys_own_attribute_reader_reads_a_variable
    kinds = {
      "reader" => ->(c) { c.attr_reader :page },
      "internal" => ->(c) { c.attr_reader :_page; c.alias_method :page, :_page; c.remove_method :_page },
      "def" => ->(c) { c.class_eval "def page = @page", __FILE__, __LINE__ },
      "evaluated" => ->(c) { c.class_eval "def page; @page; end", __FILE__, __LINE__ },
      "defined" => ->(c) { c.define_method(:page) { @page } },
      "aliased def" => ->(c) { c.class_eval "def _page = @_page", __FILE__, __LINE__; c.alias_method :page, :_page },
      "aliased defined" => ->(c) { c.define_method(:_page) { @_page }; c.alias_method :page, :_page },
      "writer" => ->(c) { c.attr_writer :page; c.alias_method :page, :page= }
    }
    found = kinds.to_h do |kind, make|
      holder = Class.new.tap { make.(_1) }
      [kind, Sigfactory::Definitions.reads(holder.instance_method(:page))]
    end
    assert_equal({ "reader" => "@page", "internal" => "@_page", "def" => nil, "evaluated" => nil, "defined" => nil,
                   "aliased def" => nil, "aliased defined" => nil, "writer" => nil }, found)
    assert_nil Sigfactory::Definitions.reads(Struct.new(:page).instance_method(:page))
    assert_nil Sigfactory::Definitions.reads(Data.define(:page).instance_method(:page))
    assert_nil Sigfactory::Definitions.reads(String.instance_method(:size))
    assert_nil Sigfactory::Definitions.reads(Class.new(String) { alias_method :page, :size }.instance_method(:page))
  end

  def test_a_name_the_owner_does_not_define_itself_is_absent
    assert_equal({ state: "absent", gem: nil, path: nil, defined_as: "none", defined_by: nil, reads: nil, ahead: [] }, typed("Card", "crease"))
    assert_equal({ state: "absent", gem: nil, path: nil, defined_as: "none", defined_by: nil, reads: nil, ahead: [] }, typed("Sheet", "blank"))
    assert_equal({ state: "absent", gem: nil, path: nil, defined_as: "none", defined_by: nil, reads: nil, ahead: [] }, typed("Sheet", "roll"))
    assert_equal({ state: "unloaded", gem: nil, path: nil, defined_as: "none", defined_by: nil, reads: nil, ahead: [] }, typed("Scroll", "fold"))
  end

  def test_each_asked_method_gets_one_answer_with_the_digest_of_the_file
    spec = Struct.new(:full_gem_path, :version).new(@dir, Gem::Version.new("1.2.0"))
    asked = [{ "gem" => "paper", "path" => "sheet.rb", "keys" => ["DefinitionsProbe::Sheet#fold@0", "DefinitionsProbe::Sheet#fly@0", "DefinitionsProbe::Sheet#stamp@0"] },
             { "gem" => "paper", "path" => "roll.rb", "keys" => ["Roll#cut@0"] },
             { "gem" => "ink", "path" => "ink.rb", "keys" => ["Ink#mix@0"] }]
    fold = Sigfactory::Bodies.of(SHEET).find { _1.key == "DefinitionsProbe::Sheet#fold@0" }.digest
    stamp = Sigfactory::Bodies.of(SHEET).find { _1.key == "DefinitionsProbe::Sheet#stamp@0" }.digest
    answers = Sigfactory::Definitions.read(asked, @dir, { "paper" => spec })
    assert_equal [
      { gem: "paper", version: "1.2.0", path: "sheet.rb", key: "DefinitionsProbe::Sheet#fold@0", digest: fold, state: "active", detail: nil },
      { gem: "paper", version: "1.2.0", path: "sheet.rb", key: "DefinitionsProbe::Sheet#fly@0", digest: nil, state: "unwritten", detail: "the file has no such def" },
      { gem: "paper", version: "1.2.0", path: "sheet.rb", key: "DefinitionsProbe::Sheet#stamp@0", digest: stamp, state: "active", detail: nil },
      { gem: "paper", version: "1.2.0", path: "roll.rb", key: "Roll#cut@0", digest: nil, state: "unwritten", detail: "the gem has no such file" },
      { gem: "ink", version: nil, path: "ink.rb", key: "Ink#mix@0", digest: nil, state: "missing", detail: "the bundle has no such gem" }
    ], answers
  end
end
