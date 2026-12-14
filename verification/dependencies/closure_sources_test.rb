# frozen_string_literal: true

require "minitest/autorun"
require "digest"
require "rubygems/package"
require "shellwords"
require "stringio"
require "tmpdir"
require "zlib"
require_relative "active_definitions"
require_relative "closure_sources"
require_relative "run_evidence"

# Reads the bodies of a closure back from a lock's archives, with no gem
# loaded: an invented gem, paper, and the shop's lock with Ruby's own library.
class ClosureSourcesTest < Minitest::Test
  PATH = "lib/paper/sheet.rb"
  SHEET = <<~RUBY
    module Paper
      class Sheet
        def fold(times) = times
      end
    end
  RUBY
  SHOP = File.expand_path("../../test/fixture/shop/Gemfile.lock", __dir__)

  def setup
    @dir = Dir.mktmpdir
    @cache = File.join(@dir, "cache")
    Dir.mkdir(@cache)
  end

  def teardown = FileUtils.remove_entry(@dir)

  # Writes paper-VERSION.gem into the cache and gives a lock that pins it.
  def release(version, source)
    data = StringIO.new
    gz = Zlib::GzipWriter.new(data)
    Gem::Package::TarWriter.new(gz) { |tar| tar.add_file_simple(PATH, 0o644, source.bytesize) { _1.write(source) } }
    gz.finish
    file = File.join(@cache, "paper-#{version}.gem")
    File.open(file, "wb") do |io|
      Gem::Package::TarWriter.new(io) { |tar| tar.add_file_simple("data.tar.gz", 0o644, data.string.bytesize) { _1.write(data.string) } }
    end
    lock = File.join(@dir, "Gemfile-#{version}.lock")
    File.write(lock, <<~LOCK)
      GEM
        remote: https://rubygems.org/
        specs:
          paper (#{version})

      PLATFORMS
        ruby

      DEPENDENCIES
        paper

      CHECKSUMS
        paper (#{version}) sha256=#{Digest::SHA256.file(file).hexdigest}

      BUNDLED WITH
         4.0.18
    LOCK
    lock
  end

  def closure(*lines)
    file = File.join(@dir, "run.closure")
    File.write(file, lines.map { "#{_1}\n" }.join)
    file
  end

  def states(lines) = lines.map { [_1.key, _1.state, _1.reason] }

  def fold = "paper #{PATH} Paper::Sheet#fold@0 #{MethodDigests.methods(SHEET).first.digest}"

  def test_a_body_is_the_same_only_in_the_release_that_holds_it
    same = release("1.0.0", SHEET)
    changed = release("1.1.0", SHEET.sub("= times", "= times * 2"))
    assert_equal [["Paper::Sheet#fold@0", "same", nil]], states(ClosureSources.check(same, @cache, closure(fold)))
    assert_equal [["Paper::Sheet#fold@0", "differs", nil]], states(ClosureSources.check(changed, @cache, closure(fold)))
  end

  def test_a_method_the_lock_cannot_source_says_why
    lock = release("1.0.0", SHEET)
    lines = ClosureSources.check(lock, @cache, closure(fold.sub("#fold@0", "#tear@0"), fold.sub(PATH, "lib/paper/roll.rb"),
                                                       fold.sub("paper ", "glue ")))
    assert_equal [["Paper::Sheet#tear@0", "unsourced", "no def Paper::Sheet#tear@0 in #{PATH}"],
                  ["Paper::Sheet#fold@0", "unsourced", "no lib/paper/roll.rb in paper"],
                  ["Paper::Sheet#fold@0", "unsourced", "not in the lock"]], states(lines)
    File.write(File.join(@cache, "paper-1.0.0.gem"), "other bytes")
    assert_equal [["Paper::Sheet#fold@0", "unsourced", "the archive of paper-1.0.0 does not match the lock"]],
                 states(ClosureSources.check(lock, @cache, closure(fold)))
  end

  # A run of Ruby's own library on the shop's lock: the closure that the
  # run evidence writes is read back from the library's files, and a gem of
  # the lock whose archive is missing is named with its locked version.
  def test_the_closure_of_a_run_on_the_shop_reads_back_the_same
    trace = RunEvidence::Trace.new
    trace.start
    Shellwords.escape("two words")
    methods, = RunEvidence.closure(trace.stop, [["#{RbConfig::CONFIG.fetch('rubylibdir')}/", "ruby"]])
    refute_empty methods
    file = closure(*methods.map { "#{_1} #{_2}" }, "rack lib/rack.rb Rack#call@0 #{'0' * 64}", "bundler lib/bundler.rb Bundler.root@0 #{'0' * 64}")
    lines = ClosureSources.check(SHOP, @cache, file)
    assert(lines.first(methods.size).all? { _1.state == "same" })
    rack = File.read(SHOP)[/^    rack \((\S+)\)$/, 1]
    bundler = File.read(SHOP)[/^BUNDLED WITH\n\s+(\S+)/, 1]
    assert_equal [["unsourced", "no archive of rack-#{rack} in the cache"], ["unsourced", "no archive of bundler-#{bundler} in the cache"]],
                 lines.last(2).map { [_1.state, _1.reason] }
  end
end
