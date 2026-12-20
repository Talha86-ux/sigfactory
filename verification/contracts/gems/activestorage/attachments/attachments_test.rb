# frozen_string_literal: true

# What the contract writes: the two proxies with attached?, a typed
# reader for each literal macro of a declared model, a rewrite of a
# reader the model surface left untyped, and nothing for a name the
# class defines itself. Without a conformance it writes nothing.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "attachments"
require_relative "../../../../web/portable_application"

class AttachmentsTest < Minitest::Test
  include Contracts::ContractCase

  SEEN = Contracts::Attachments::SEEN.transform_keys(&:to_s).merge(
    "one_methods" => %w[attach attached? blob],
    "many_methods" => %w[attach attached? blobs]
  ).freeze
  PATH = "app/models/portrait.rb"
  SOURCE = <<~RUBY
    class Portrait < ApplicationRecord
      has_one_attached :avatar
      has_many_attached :photos
    end
  RUBY
  BEFORE = <<~RBS
    class ::Portrait
      def label: () -> ::String
      def avatar: #{PortableApplication::UNTYPED}
    end
  RBS

  def shop(text: BEFORE, files: { PATH => SOURCE }, seen: SEEN)
    written("attachments", text:, files:, sources: {}, seen:)
  end

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no conformance ran" }],
      written("attachments", text: BEFORE, files: { PATH => SOURCE })
  end

  def test_the_macros_type_the_readers_and_attached
    text, report = shop
    assert report[:written]
    assert_equal [{ owner: "Portrait", name: "avatar", kind: "one" },
                  { owner: "Portrait", name: "photos", kind: "many" }], report.fetch(:rows)
    assert_includes text, "def attached?: () -> bool"
    assert_includes text, "def avatar: () -> ::ActiveStorage::Attached::One"
    assert_includes text, "def photos: () -> ::ActiveStorage::Attached::Many"
    refute_includes text, "def avatar: #{PortableApplication::UNTYPED}"
  end

  def test_a_reader_the_class_defines_stays_as_it_is
    source = SOURCE.sub("has_one_attached :avatar\n", "has_one_attached :avatar\n  def avatar = nil\n")
    text, report = shop(files: { PATH => source })
    assert_equal ["photos"], report.fetch(:rows).map { _1.fetch(:name) }
    refute_includes text, "def avatar: () -> ::ActiveStorage::Attached::One"
  end

  def test_a_model_with_no_macro_still_declares_the_proxies
    text, report = shop(files: { PATH => "class Portrait < ApplicationRecord\nend\n" }, text: "class ::Portrait\nend\n")
    assert report[:written]
    assert_equal [], report.fetch(:rows)
    assert_includes text, "class ::ActiveStorage::Attached::One"
    assert_includes text, "def attached?: () -> bool"
  end
end
