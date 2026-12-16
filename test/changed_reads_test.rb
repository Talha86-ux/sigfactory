# frozen_string_literal: true

require "test_helper"
require "prism"
require "hegel"
require "sigfactory/changed_reads"

# ChangedReads names the reads that the checker took as not nil after a
# test of a pure reader, where a change of the record can come between,
# with no checker and no file. The calls here stand for what the checker
# reached: box is the pure reader, label changes nothing, and any other
# call reached nothing the signatures say is without effect.
class ChangedReadsTest < Minitest::Test
  include Hegel::Syntax::Methods

  PATH = "app/models/crate.rb"
  PURE = Set["::Crate::_Record#box"].freeze
  READ_ONLY = Set["::Crate::_Record#label"].freeze
  # A writer of a column that keys box changes box; one of another column
  # changes that column alone.
  WRITES = { "::Crate#box_id=" => Set["box_id", "box"], "::Crate#note=" => Set["note"] }.freeze

  # Each call of the text as the checker would answer it, with every
  # call on a read of box given a receiver without nil.
  def calls(text)
    found = []
    walk = lambda do |node|
      if node.is_a?(Prism::CallNode)
        reached = { box: ["::Crate::_Record#box"], label: ["::Crate::_Record#label"], "box_id=": ["::Crate#box_id="], "note=": ["::Crate#note="],
                    cache: ["::Crate#cache"], stamp: ["::Crate#stamp"], swap: ["::Crate#swap"], loop_back: ["::Crate#loop_back"], renew: ["::Crate#renew"] }.fetch(node.name, [])
        narrowed = node.receiver.is_a?(Prism::CallNode) && node.receiver.name == :box
        found << Sigfactory::Parameters::Call.new(
          path: PATH, line: node.location.start_line, name: node.name.to_s, kind: "typed", receiver: nil,
          receiver_type: narrowed ? "::Box" : nil, reached: reached, arguments: [], keywords: {}, spread: nil
        )
      end
      node.compact_child_nodes.each { walk.(_1) }
    end
    walk.(Prism.parse(text).value)
    found
  end

  def reads(body)
    text = "class Crate\n  attr_reader :weight\n\n  def pack(crate)\n#{body.gsub(/^/, "    ")}  end\nend\n"
    Sigfactory::ChangedReads.of({ PATH => text }, calls(text), PURE, READ_ONLY, WRITES).map(&:message)
  end

  def test_only_a_write_to_the_tested_reader_breaks_a_predicate
    Hegel.test(test_cases: 48, seed: 17) do |tc|
      test = tc.draw(sampled_from(["if crate.box.present?", "unless crate.box.blank?", "if !crate.box.blank?",
                                   "if !crate.box.nil?", "unless crate.box.nil?", "if crate.box.nil?\nreturn\nelse"]))
      write = tc.draw(sampled_from(["crate.box_id = nil", "crate.note = nil", "other.box_id = nil"]))
      found = reads("#{test}\n#{write}\ncrate.box.open\nend\n")
      assert_equal(write == "crate.box_id = nil" ? 1 : 0, found.size)
    end
  end

  def test_a_read_with_nothing_between_is_kept
    assert_empty reads("return unless box\nlabel\nweight\nbox.open\n")
    assert_empty reads("box && box.open\n")
  end

  def test_a_call_on_self_between_the_test_and_the_read_is_named
    assert_equal ["Crate#box can be nil here. It was checked on line 5, but the call seal on line 6 can change it."],
                 reads("return unless box\nseal\nbox.open\n")
    assert_equal ["Crate#box can be nil here. It was checked on line 5, but yield on line 6 can change it."],
                 reads("return unless box\nyield\nbox.open\n")
  end

  def test_a_new_value_of_the_variable_is_a_change
    assert_equal ["Crate#box can be nil here. It was checked on line 5, but the write crate = Crate.new on line 6 can change it."],
                 reads("return unless crate.box\ncrate = Crate.new\ncrate.box.open\n")
    assert_empty reads("return unless crate.box\nother = Crate.new\ncrate.box.open\n")
  end

  def test_a_change_later_in_the_same_loop_is_named
    assert_equal ["Crate#box can be nil here. It was checked on line 5, but the call box= on line 8 can change it."],
                 reads("return unless box\n[1].each do\n  box.open\n  self.box = nil\nend\n")
    assert_empty reads("[1].each do\n  next unless box\n  box.open\n  self.box = nil\nend\n")
  end

  def test_a_writer_changes_only_the_readers_it_writes
    assert_empty reads("return unless box\nself.note = \"x\"\nbox.open\n")
    assert_empty reads("return unless crate.box\ncrate.note = \"x\"\ncrate.box.open\n")
    assert_equal ["Crate#box can be nil here. It was checked on line 5, but the call box_id= on line 6 can change it."],
                 reads("return unless box\nself.box_id = nil\nbox.open\n")
    assert_equal ["Crate#box can be nil here. It was checked on line 5, but the call box_id= on line 6 can change it."],
                 reads("return unless crate.box\ncrate.box_id = nil\ncrate.box.open\n")
  end

  # Methods of the app that the read's def calls on self.
  HELPERS = <<~RUBY
    def cache
      @cache ||= label
    end

    def stamp
      self.note = "x"
      cache
    end

    def swap
      self.box_id = nil
    end

    def loop_back
      seal
    end

    def renew
      @crate = nil
    end
  RUBY

  def reads_with_helpers(body)
    text = "class Crate\n#{HELPERS.gsub(/^(?=.)/, "  ")}\n  def pack(crate)\n#{body.gsub(/^/, "    ")}  end\nend\n"
    Sigfactory::ChangedReads.of({ PATH => text }, calls(text), PURE, READ_ONLY, WRITES).map(&:message)
  end

  def test_a_method_of_the_app_changes_what_its_body_can_change
    assert_empty reads_with_helpers("return unless box\ncache\nbox.open\n")
    assert_empty reads_with_helpers("return unless box\nstamp\nbox.open\n")
    assert_empty reads_with_helpers("return unless crate.box\ncrate.stamp\ncrate.box.open\n")
    assert_equal ["Crate#box can be nil here. It was checked on line 24, but the call swap on line 25 can change it."],
                 reads_with_helpers("return unless box\nswap\nbox.open\n")
    # seal reached nothing the app or the signatures say, so it can change anything.
    assert_equal ["Crate#box can be nil here. It was checked on line 24, but the call loop_back on line 25 can change it."],
                 reads_with_helpers("return unless box\nloop_back\nbox.open\n")
  end

  def test_a_method_of_the_app_that_writes_an_instance_variable_changes_it
    assert_empty reads_with_helpers("return unless @crate.box\ncache\n@crate.box.open\n")
    assert_equal ["Crate#box can be nil here. It was checked on line 24, but the call renew on line 25 can change it."],
                 reads_with_helpers("return unless @crate.box\nrenew\n@crate.box.open\n")
  end

  def test_a_read_the_checker_did_not_narrow_is_left_to_the_checker
    assert_empty reads("return unless box\nseal\nbox&.open\n")
    assert_empty reads("seal\nbox.open\n")
  end
end
