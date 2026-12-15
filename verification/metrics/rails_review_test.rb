# frozen_string_literal: true

# Check the release counts on a shop without downloading or loading gems.
require "minitest/autorun"
require "hegel"
require_relative "rails_releases"

class RailsReviewTest < Minitest::Test
  include Hegel::Syntax::Methods

  def test_a_missing_method_is_not_a_changed_body
    list = %w[price label stock].to_h { [_1, { "reviewed" => { "old" => "shop" } }] }
    found = { "label" => ["old"], "price" => ["new"] }
    assert_equal({ "price" => "changed", "label" => "listed", "stock" => "missing" },
                 RailsReview.classify(list, found))
  end

  def test_a_shipped_type_needs_every_body
    premises = %w[price stock].map { |name| { "gem" => "shop", "path" => "item.rb", "key" => name, "bodies" => ["a"] } }
    contracts = [{ "premises" => premises, "typed" => [{ "owner" => "Item", "name" => "price" }] }]
    found = { "shop item.rb price" => ["a"] }
    assert_empty RailsReview.shipped(contracts, found)
    found["shop item.rb stock"] = ["b"]
    assert_empty RailsReview.shipped(contracts, found)
    found["shop item.rb stock"] = ["a"]
    assert_equal ["Item#price"], RailsReview.shipped(contracts, found)
  end

  def test_only_the_named_observer_can_vouch_for_the_same_body
    Hegel.test(test_cases: 40, database: nil) do |tc|
      digest = tc.draw(integers(min_value: 0, max_value: 100))
      seen = tc.draw(integers(min_value: 0, max_value: 100))
      closures = { "sale" => { "price" => seen }, "stock" => { "price" => digest } }
      assert_equal digest == seen, RailsStanding.observed?("price", digest, ["sale"], closures)
      assert RailsStanding.observed?("price", digest, %w[sale stock], closures)
      refute RailsStanding.observed?("price", digest, [], closures)
    end
  end

  def test_diff_counts_both_sides_without_headers
    assert_equal 0, RailsReview.lines("same", "same")
    assert_equal 3, RailsReview.lines("a\nb\n", "a\nc\nd\n")
  end

  def test_a_local_lock_keeps_its_own_checksums
    Dir.mktmpdir do |cache|
      File.write(File.join(cache, "shop-1.gem"), "stock")
      File.write(File.join(cache, "item-1.gem"), "price")
      lock = "GEM\n  shop (1)\nCHECKSUMS\n  shop (1)\n  item (1) sha256=old\n"
      anchored = RailsReleases.anchor(lock, cache)
      assert_equal lock.sub("CHECKSUMS\n  shop (1)", "CHECKSUMS\n  shop (1) sha256=#{Digest::SHA256.hexdigest('stock')}"), anchored
      assert_equal anchored, RailsReleases.anchor(anchored, cache)
    end
  end

  def test_a_folder_needs_its_optional_parts_too
    contract = Struct.new(:parts) do
      def standing(*) = {}
      def sources(*) = {}
    end
    assert_nil RailsStanding.questions(contract.new({ tags: {} }), "", "")
    assert_equal [], RailsStanding.questions(contract.new({}), "", "")
  end

  def test_no_changes_need_no_boot
    Dir.mktmpdir do |app|
      File.write(File.join(app, "Gemfile.lock"), File.read(File.join(RailsReleases::SHOP, "Gemfile.lock")))
      assert_equal({}, RailsEvidence.new(app, app, app).run({}))
    end
  end

  def test_the_local_index_separates_preview_builds
    Dir.mktmpdir do |repo|
      FileUtils.mkdir_p(File.join(repo, "gems"))
      %w[1.0 1.1.alpha].each do |version|
        spec = Gem::Specification.new do |gem|
          gem.name = "shop"
          gem.authors = ["Shop"]
          gem.summary = "Sell stamps"
          gem.version = version
        end
        path = File.join(repo, "gems", "#{spec.full_name}.gem")
        capture_io { Gem::Package.build(spec, true, false, path) }
      end
      RailsArchives.index(repo)
      %w[specs prerelease_specs].zip(%w[1.0 1.1.alpha]).each do |name, version|
        data = Zlib::GzipReader.open(File.join(repo, "#{name}.4.8.gz"), &:read)
        assert_equal [["shop", Gem::Version.new(version), "ruby"]], Marshal.load(data)
      end
    end
  end
end
