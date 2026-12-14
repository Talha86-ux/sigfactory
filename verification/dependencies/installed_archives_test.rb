# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require_relative "installed_archives"

# Installs invented gems built in the test.
class InstalledArchivesTest < Minitest::Test
  def archive(cache, name, version, summary: "Installed archive fixture")
    spec = Gem::Specification.new do |metadata|
      metadata.name = name
      metadata.version = version
      metadata.summary = summary
      metadata.authors = ["Shop Fixture"]
    end
    path = File.join(cache, "#{spec.full_name}.gem")
    capture_io { Gem::Package.build(spec, true, false, path) }
    path
  end

  def installed(folder) = Dir.children(File.join(folder, "specifications")).sort

  def test_a_kept_folder_is_installed_once_for_the_same_archives
    Dir.mktmpdir do |dir|
      cache = File.join(dir, "cache")
      Dir.mkdir(cache)
      archives = [archive(cache, "ink", "1.0"), archive(cache, "paper", "2.0")]
      root = File.join(dir, "kept")
      first = InstalledArchives.within(archives, root) { _1 }
      assert_equal %w[ink-1.0.gemspec paper-2.0.gemspec], installed(first)
      File.write(File.join(first, "mark"), "")
      second = InstalledArchives.within(archives, root) { _1 }
      assert_equal first, second
      assert File.exist?(File.join(second, "mark")), "the second call reuses the folder"
      # Other bytes under the same name give another folder.
      archive(cache, "paper", "2.0", summary: "Changed bytes")
      third = InstalledArchives.within(archives, root) { _1 }
      refute_equal first, third
      assert_equal %w[ink-1.0.gemspec paper-2.0.gemspec], installed(third)
      assert_equal [File.basename(first), File.basename(third)].sort, Dir.children(root).sort
    end
  end

  def test_a_failed_install_leaves_no_folder_in_place
    Dir.mktmpdir do |dir|
      broken = File.join(dir, "broken-1.0.gem")
      File.write(broken, "not a gem")
      root = File.join(dir, "kept")
      assert_raises(Gem::Package::FormatError) { capture_io { InstalledArchives.within([broken], root) { flunk "no folder" } } }
      assert_empty Dir.children(root)
    end
  end

  def test_with_no_root_the_folder_goes_when_the_block_ends
    Dir.mktmpdir do |dir|
      archives = [archive(dir, "ink", "1.0")]
      folder = InstalledArchives.within(archives, "") do |path|
        assert_equal %w[ink-1.0.gemspec], installed(path)
        path
      end
      refute Dir.exist?(folder)
    end
  end
end
