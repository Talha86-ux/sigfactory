# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require_relative "active_definitions"

# Loads an invented gem, paper, from a folder and asks about its methods
# before and after another file defines them again.
class ActiveDefinitionsTest < Minitest::Test
  PATH = "lib/paper_trial/sheet.rb"
  SHEET = <<~RUBY
    module PaperTrial
      class Sheet
        def fold(times) = [:folded, times]

        def crease(at) = [:creased, at]

        def tear = :torn

        def self.blank = new

        class << self
          def ruled(lines) = [new, lines]
        end

        define_method(:stamp) { :stamped }

        if RUBY_VERSION >= "3"
          def weigh = :grams
        else
          def weigh = :ounces
        end
      end

      autoload :Envelope, "paper_trial/envelope"
    end
  RUBY
  PATCH = <<~RUBY
    module PaperTrial
      module Loud
        def fold(times) = super.map(&:to_s)
      end
      Sheet.prepend(Loud)

      class Sheet
        def crease(at) = nil

        define_method(:tear) { :ripped }
      end
    end
  RUBY

  def setup
    @dir = Dir.mktmpdir
    @root = File.join(@dir, "paper-1.0.0")
    @file = File.join(@root, PATH)
    FileUtils.mkdir_p(File.dirname(@file))
    File.write(@file, SHEET)
    load @file
    @roots = [["#{@root}/", "paper"]]
    @lock = MethodDigests.methods(SHEET).to_h do |method|
      ["paper #{PATH} #{method.key}", { "markers" => ["a line"], "reviewed" => { method.digest => "paper-1.0.0" } }]
    end
  end

  def teardown
    Object.send(:remove_const, :PaperTrial)
    FileUtils.remove_entry(@dir)
  end

  def states(lock = @lock) = ActiveDefinitions.findings(lock, roots: @roots).to_h { [_1.key.split(" ", 3).last, _1.state] }

  def test_each_listed_method_is_the_one_its_owner_answers_with
    assert_equal({ "PaperTrial::Sheet#fold@0" => "active", "PaperTrial::Sheet#crease@0" => "active",
                   "PaperTrial::Sheet#tear@0" => "active", "PaperTrial::Sheet.blank@0" => "active",
                   "PaperTrial::Sheet::<<self#ruled@0" => "active",
                   "PaperTrial::Sheet#weigh@0" => "active", "PaperTrial::Sheet#weigh@1" => "inactive" }, states)
  end

  def test_a_prepended_module_a_second_def_and_a_define_method_displace_the_listed_one
    patch = File.join(@dir, "patch.rb")
    File.write(patch, PATCH)
    load patch
    findings = ActiveDefinitions.findings(@lock, roots: @roots).to_h { [_1.key.split(" ", 3).last, _1] }
    assert_equal "displaced", findings.fetch("PaperTrial::Sheet#fold@0").state
    assert_match(/PaperTrial::Loud is prepended and answers first, at .*patch\.rb:3/, findings.fetch("PaperTrial::Sheet#fold@0").detail)
    assert_equal "displaced", findings.fetch("PaperTrial::Sheet#crease@0").state
    assert_match(/defined again at .*patch\.rb:8/, findings.fetch("PaperTrial::Sheet#crease@0").detail)
    assert_equal "displaced", findings.fetch("PaperTrial::Sheet#tear@0").state
    assert_equal "active", findings.fetch("PaperTrial::Sheet.blank@0").state
    summary = ActiveDefinitions.summary(findings.values)
    assert_equal({ "active" => 3, "displaced" => 3, "inactive" => 1 }, summary.fetch("states"))
    assert_equal %w[crease fold tear], summary.fetch("displaced").keys.map { _1[/#(\w+)@/, 1] }.sort
  end

  def test_an_installed_body_that_is_not_on_the_list_is_unlisted
    key = "paper #{PATH} PaperTrial::Sheet#fold@0"
    finding = ActiveDefinitions.finding(key, @lock.merge(key => { "markers" => ["a line"], "reviewed" => { "a" * 64 => "paper-0.9.0" } }), @roots)
    assert_equal "unlisted", finding.state
    assert_match(/the installed body \h{12} at .*sheet\.rb:3 is not on the list/, finding.detail)
  end

  def test_the_same_path_in_another_gem_is_not_the_listed_file
    assert_equal "displaced", ActiveDefinitions.finding("paper #{PATH} PaperTrial::Sheet#fold@0", @lock, [["#{@root}/", "cardboard"]]).state
  end

  def test_what_is_not_loaded_is_absent_and_nothing_is_loaded_to_find_out
    entry = { "markers" => ["a line"], "reviewed" => { "a" * 64 => "paper-1.0.0" } }
    lock = { "paper lib/paper_trial/envelope.rb PaperTrial::Envelope#seal@0" => entry,
             "paper lib/paper_trial/box.rb PaperTrial::Box#close@0" => entry }
    assert_equal %w[absent absent], ActiveDefinitions.findings(lock, roots: @roots).map(&:state)
    assert PaperTrial.autoload?(:Envelope), "the check must not load what it asks about"
  end

  def test_a_key_that_names_no_owner_is_unsettled
    entry = { "markers" => ["a line"], "reviewed" => { "a" * 64 => "paper-1.0.0" } }
    lock = { "paper #{PATH} #helper@0" => entry, "paper #{PATH} PaperTrial::Sheet#stamp_twice@0" => entry,
             "paper #{PATH} PaperTrial::Sheet#freeze@0" => entry }
    assert_equal %w[unsettled unsettled unsettled], ActiveDefinitions.findings(lock, roots: @roots).map(&:state)
  end
end
