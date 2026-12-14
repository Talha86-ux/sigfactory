# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require_relative "loaded_gems"

# Names invented gems from an invented lock: paper from rubygems.org, ink
# for one platform, and glue from a git repository.
class LoadedGemsTest < Minitest::Test
  PAPER = "a" * 64
  INK = "b" * 64
  LOCK = <<~LOCK
    GIT
      remote: https://example.com/glue.git
      revision: 0123456789abcdef0123456789abcdef01234567
      specs:
        glue (0.1.0)
          paper (>= 1.0)

    GEM
      remote: https://rubygems.org/
      specs:
        ink (2.0.0-x86_64-linux-gnu)
        paper (1.0.0)

    PLATFORMS
      x86_64-linux-gnu

    DEPENDENCIES
      glue!
      ink
      paper

    CHECKSUMS
      glue (0.1.0)
      ink (2.0.0-x86_64-linux-gnu) sha256=#{INK}
      paper (1.0.0) sha256=#{PAPER}

    BUNDLED WITH
      4.0.18
  LOCK

  def setup
    @dir = Dir.mktmpdir
    @lock = File.join(@dir, "Gemfile.lock")
    File.write(File.join(@dir, "Gemfile"), "source \"https://rubygems.org\"\n")
    File.write(@lock, LOCK)
  end

  def teardown = FileUtils.remove_entry(@dir)

  def test_a_lock_names_each_gem_by_its_checksum_or_its_revision
    assert_equal({ "paper-1.0.0" => PAPER, "ink-2.0.0-x86_64-linux-gnu" => INK,
                   "glue-0.1.0" => "git:0123456789abcdef0123456789abcdef01234567" }, LoadedGems.lock(LOCK))
  end

  def test_the_lock_is_the_one_of_the_gemfile_bundler_finds
    assert_equal @lock, LoadedGems.lockfile({}, @dir)
    assert_equal @lock, LoadedGems.lockfile({ "BUNDLE_GEMFILE" => File.join(@dir, "Gemfile") }, "/")
    assert_nil LoadedGems.lockfile({}, File.join(@dir, "none"))
    other = File.join(@dir, "Other.lock")
    File.write(other, LOCK)
    assert_equal other, LoadedGems.lockfile({ "BUNDLE_LOCKFILE" => other, "BUNDLE_GEMFILE" => File.join(@dir, "Gemfile") }, "/")
    assert_nil LoadedGems.lockfile({ "BUNDLE_LOCKFILE" => File.join(@dir, "gone.lock") }, @dir)
  end

  def test_the_inventory_the_lock_and_the_default_gems_name_a_gem
    known = LoadedGems.known({ "paper-1.0.0" => PAPER, "seal-3.0.0" => "c" * 64 }, @lock, ruby: "ruby 9.9.9", defaults: ["stamp-1.2.0"])
    assert_equal({ "paper-1.0.0" => PAPER, "seal-3.0.0" => "c" * 64, "ink-2.0.0-x86_64-linux-gnu" => INK,
                   "glue-0.1.0" => "git:0123456789abcdef0123456789abcdef01234567", "stamp-1.2.0" => "default:ruby 9.9.9" }, known)
    # Another version, or another platform, is another gem.
    refute known.key?("paper-1.0.1")
    refute known.key?("ink-2.0.0")
    assert_nil LoadedGems.known(nil, @lock)
  end

  def test_an_id_the_inventory_and_the_lock_name_with_other_digests_has_no_value
    known = LoadedGems.known({ "paper-1.0.0" => "d" * 64 }, @lock, defaults: [])
    refute known.key?("paper-1.0.0")
    assert_equal INK, known.fetch("ink-2.0.0-x86_64-linux-gnu")
    # The archive the inventory made of a git gem is no clash with its
    # revision: the inventory's digest names it.
    assert_equal "f" * 64, LoadedGems.known({ "glue-0.1.0" => "f" * 64 }, @lock, defaults: []).fetch("glue-0.1.0")
  end

  def test_a_change_to_one_checksum_changes_that_gem_alone
    before = LoadedGems.known({}, @lock, defaults: [])
    lock = LoadedGems.digest(@lock)
    File.write(@lock, LOCK.sub("sha256=#{PAPER}", "sha256=#{"e" * 64}"))
    after = LoadedGems.known({}, @lock, defaults: [])
    assert_equal ["paper-1.0.0"], before.keys.select { before[_1] != after[_1] }
    refute_equal lock, LoadedGems.digest(@lock)
    assert_nil LoadedGems.digest(nil)
  end
end
