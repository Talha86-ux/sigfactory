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
      { gem: "paper", version: "1.2.0", path: "sheet.rb", key: "DefinitionsProbe::Sheet#fly@0", digest: nil, state: "missing", detail: "the file has no such def" },
      { gem: "paper", version: "1.2.0", path: "sheet.rb", key: "DefinitionsProbe::Sheet#stamp@0", digest: stamp, state: "active", detail: nil },
      { gem: "paper", version: "1.2.0", path: "roll.rb", key: "Roll#cut@0", digest: nil, state: "missing", detail: "the gem has no such file" },
      { gem: "ink", version: nil, path: "ink.rb", key: "Ink#mix@0", digest: nil, state: "missing", detail: "the bundle has no such gem" }
    ], answers
  end
end
