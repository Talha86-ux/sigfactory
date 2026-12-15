# frozen_string_literal: true

# Exercise the controller calls on a small shop. The evidence stands in
# for the locked gems, and the certificate reads the actual written RBS.

require "minitest/autorun"
require "hegel"
require_relative "../../../contract_case"
require_relative "../../../../application/portable"
require_relative "page_caching"

class PageCachingTest < Minitest::Test
  include Contracts::ContractCase
  include Hegel::Syntax::Methods

  BASE = "module ::ActionController\nend\nclass ::ActionController::Base\nend\n"
  REPORT = { contracts: { strong_parameters: { written: true } } }.freeze
  SHAPES = { cache_page: %w[req req opt opt], directory: [], reader: [] }.freeze

  def shop(parameters: SHAPES, report: REPORT)
    written("page_caching", text: BASE, report: report, sources: {}, seen: { parameters: parameters })
  end

  def test_the_methods_have_the_observed_arguments
    text, report = shop
    assert report[:written]
    assert_equal 2, Contracts::PageCaching.probe(text, report)
  end

  def test_another_shape_or_no_controller_gives_no_methods
    refute shop(parameters: SHAPES.merge(reader: %w[req])).last[:written]
    refute shop(report: {}).last[:written]
    refute written("page_caching", text: BASE, report: REPORT, sources: {}).last[:written]
  end

  def test_a_change_to_any_public_parameter_list_withholds_the_whole_shape
    Hegel.test(test_cases: 100, database: nil) do |tc|
      key = tc.draw(sampled_from(SHAPES.keys))
      kinds = tc.draw(arrays(sampled_from(%w[req opt rest key keyreq keyrest block]), max_size: 6))
      text, report = shop(parameters: SHAPES.merge(key => kinds))
      assert_equal SHAPES.fetch(key) == kinds, !!report[:written]
      assert_equal BASE, text unless report[:written]
    end
  end

  def test_both_ends_of_the_range_and_both_directory_readers_matter
    text, report = shop
    assert_certificate(
      missing_reader: [text.sub("def page_cache_directory", "def directory")],
      missing_class_reader: [text.sub("def self.page_cache_directory", "def self.directory")],
      fewer_required: [text.sub("untyped, untyped,", "untyped, ?untyped,")],
      fewer_optional: [text.sub(", ?untyped)", ")")]
    ) do |signature = text|
      certified("page_caching", report: report, signatures: signature)
    end
  end
end
