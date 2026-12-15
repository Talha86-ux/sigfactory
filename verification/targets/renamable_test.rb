# frozen_string_literal: true

require "minitest/autorun"
require "prism"
require "tmpdir"
require "fileutils"
require_relative "renamable"

class RenamableTest < Minitest::Test
  def defs(text)
    visitor = Renamable::Defs.new("app/models/parcel.rb")
    Prism.parse(text).value.accept(visitor)
    visitor.found.map(&:target)
  end

  def test_each_def_gets_the_owner_rbs_gives_it
    text = <<~RUBY
      module Shipping
        class Parcel
          def weight = 1
          def self.heaviest = nil
          class << self
            def lightest = nil
          end
          included do
            def hidden = nil
          end
          class_methods do
            def bulk = nil
          end
        end
      end
      class Shipping::Crate
        def open = nil
      end
      def loose = nil
    RUBY
    assert_equal ["::Shipping::Parcel#weight", "::Shipping::Parcel.heaviest", "::Shipping::Parcel.lightest",
                  "::Shipping::Parcel.bulk", "::Shipping::Crate#open"], defs(text)
  end

  def test_a_reason_without_its_names_groups_with_others
    assert_equal "the receiver is untyped, so the call may reach _",
                 Renamable.shape("the receiver is untyped, so the call may reach ::Parcel#weight")
    assert_equal %(a literal "_" spells the name), Renamable.shape(%(a literal "weight" spells the name))
    assert_equal "_(:_) names the method by a literal", Renamable.shape("respond_to?(:weight) names the method by a literal")
    assert_equal "the type checker could not resolve the call (_) on _",
                 Renamable.shape("the type checker could not resolve the call (no_method) on (::Parcel | nil)")
  end

  # Two workers' answers, each in its own folder, by the index of the
  # method: worker 0 has the even ones and worker 1 the odd ones.
  def worker_folders(dir, indexes)
    folders = ["#{dir}/workers/0", "#{dir}/workers/1"]
    indexes.each do |index|
      folder = folders[index % 2]
      FileUtils.mkdir_p("#{folder}/refs")
      File.write(Renamable.refs_file(folder, index), "answer #{index}\n")
    end
    folders
  end

  def test_merge_puts_every_answer_in_refs_by_index
    Dir.mktmpdir do |dir|
      folders = worker_folders(dir, [0, 1, 2, 3, 4])
      Renamable.merge(folders, dir, [0, 1, 2, 3, 4])
      assert_equal (0..4).map { format("%05d.jsonl", _1) }, Dir.children("#{dir}/refs").sort
      assert_equal "answer 3\n", File.read("#{dir}/refs/00003.jsonl")
    end
  end

  def test_merge_fails_when_one_workers_output_is_gone
    Dir.mktmpdir do |dir|
      folders = worker_folders(dir, [0, 1, 2, 3, 4])
      FileUtils.rm_r("#{folders[1]}/refs")
      error = assert_raises(RuntimeError) { Renamable.merge(folders, dir, [0, 1, 2, 3, 4]) }
      assert_equal "no worker answered the index 1, 3", error.message
      refute File.exist?("#{dir}/refs")
    end
  end

  def test_merge_fails_on_an_index_answered_twice_or_not_asked
    Dir.mktmpdir do |dir|
      folders = worker_folders(dir, [0, 1, 2])
      File.write(Renamable.refs_file(folders[1], 2), "again\n")
      assert_equal "the index 2 was answered by two workers", assert_raises(RuntimeError) { Renamable.merge(folders, dir, [0, 1, 2]) }.message
      FileUtils.rm(Renamable.refs_file(folders[1], 2))
      assert_equal "a worker answered the index 2, which was not asked", assert_raises(RuntimeError) { Renamable.merge(folders, dir, [0, 1]) }.message
    end
  end
end
