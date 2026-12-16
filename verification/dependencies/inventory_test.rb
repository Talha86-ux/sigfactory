# frozen_string_literal: true

# Check inventory evidence and coverage against the shop lock and small
# Ruby examples. No installed gem supplies a missing archive.

require "minitest/autorun"
require "tmpdir"
require_relative "inventory"

class InventoryTest < Minitest::Test
  def reader(body)
    Readers.find(Prism.parse("module Example; #{body}; end").value)[["Example", true, "read"]]
  end

  def test_only_a_single_unconditional_expression
    assert_equal "::Integer", reader("def self.read = 1")[:type]
    assert_equal "::String", reader("LABEL = 'ok'; def self.read = LABEL")[:type]
    assert_nil reader("def self.read = LABEL")
    assert_nil reader("LABEL = 'ok'; LABEL = 1; def self.read = LABEL")
    fixed = reader("def self.read(x) = 1")
    assert_equal ["x"], fixed[:formals]
    assert_equal "(top) -> ::Integer", Readers.function(fixed[:type], fixed[:projection], 1)
    assert_equal "nil", reader("def self.read(a, b); return; end")[:type]
    assert_nil reader("def self.read(a = compute) = 1")
    assert_equal "::Integer", reader("def self.read(a:) = 1")[:type]
    assert_equal "[A0]", reader("def self.read(a); return [a]; end")[:type]
    assert_nil reader("def self.read; return 1 if ready; 'ok'; end")
    assert_nil reader("def self.read = 1; def self.read = false")
  end

  def test_literal_optional_positionals
    evidence = reader("def self.read(prefix, size = 1, suffix = nil); nil; end")
    assert_equal [["req", "prefix"], ["opt", "size"], ["opt", "suffix"]], Readers.parameters(evidence)
    assert_equal "(top, ?top, ?top) -> nil", Readers.function(evidence[:type], nil, 3, optional: 2)
    assert_nil reader("def self.read(value = compute); end")
    assert_nil reader("def self.read(value = 0, suffix); end")
    assert_nil reader("def self.read(value = 0); value; end")
  end

  def test_same_parameter_count_can_change_accepted_calls
    base = Class.new do
      def status(_verbose = false) = :ready
    end
    child = Class.new(base) do
      def status(_verbose) = :ready
    end
    assert_equal :ready, base.new.status
    assert_equal :ready, child.new.status(false)
    assert_raises(ArgumentError) { child.new.status }
    assert_equal [[:opt, :_verbose]], base.instance_method(:status).parameters
    assert_equal [[:req, :_verbose]], child.instance_method(:status).parameters
  end

  def test_empty_definitions_preserve_arity
    empty = reader("def self.read; end")
    one = reader("def self.read(value); end")
    assert empty[:empty_body]
    assert_equal "nil", empty[:type]
    assert_equal "(top) -> nil", Readers.function(one[:type], one[:projection], one[:formals].size)
    assert_nil reader("def self.read(value = compute); end")
    assert_equal "nil", reader("def self.read(value:); end")[:type]
    assert_nil reader("def self.read; raise NotImplementedError; end")
  end

  def test_an_empty_hook_cannot_describe_a_replaced_implementation
    base = Class.new do
      def label(_format)
      end
    end
    child = Class.new(base) do
      def label(_format) = "label"
    end
    assert_nil base.new.label(:plain)
    assert_equal "label", child.new.label(:plain)
    assert_raises(ArgumentError) { base.new.label }
  end

  def test_receiver_return
    direct = reader("def self.read = self")
    explicit = reader("def self.read(x); return self; end")
    assert direct[:receiver]
    assert_equal "self", direct[:type]
    assert_equal ["x"], explicit[:formals]
    assert_equal "(top) -> self", Readers.function(explicit[:type], explicit[:projection], 1)
    assert_nil reader("def self.read; self.dup; end")
    assert_nil reader("def self.read; return self if ready; end")
  end

  def test_nested_instance_and_singleton_methods_have_distinct_evidence
    program = Prism.parse(<<~RUBY).value
      module Shop
        class Item
          def self.count = 1
          def count = nil
          def label = "item"
          def label = computed
        end
      end
    RUBY
    readers = Readers.find(program)
    assert_equal "::Integer", readers.fetch(["Shop::Item", true, "count"])[:type]
    assert_equal "nil", readers.fetch(["Shop::Item", false, "count"])[:type]
    refute readers.key?(["Shop::Item", false, "label"])
  end

  def test_rebinding_breaks_the_constant_reader_assumption
    source = 'module Example; VERSION = "1"; def self.read = VERSION; end'
    evidence = Readers.find(Prism.parse(source).value).fetch(["Example", true, "read"])
    assert_equal "::String", evidence[:type]
    assert_includes evidence[:assumptions], "constant retains its assigned value"
    namespace = Module.new
    namespace.module_eval(source)
    owner = namespace.const_get(:Example)
    assert_equal "1", owner.read
    owner.send(:remove_const, :VERSION)
    owner.const_set(:VERSION, 1)
    assert_equal 1, owner.read
  end

  def test_unavailable_packages_stay_in_the_denominator
    Dir.mktmpdir do |cache|
      lock = File.read(File.expand_path("../../test/fixture/shop/Gemfile.lock", __dir__))
      File.write(File.join(cache, "rack-3.2.9.gem"), "bad")
      report = Inventory.report(lock, cache)
      # A platform variant is still the same gem. The shop also pins Bundler.
      expected = Bundler::LockfileParser.new(lock).specs.map(&:name) | ["bundler"]
      assert_equal expected.sort, report.fetch(:gems).map { _1.fetch(:name) }.sort
      assert_equal expected.size, report[:summary][:unavailable]
      bundler = report.fetch(:gems).find { _1[:name] == "bundler" }
      assert bundler.fetch(:toolchain)
      assert_equal "no cached variant", bundler.fetch(:error)
      assert_equal "missing or mismatched checksum", report[:gems].find { _1[:name] == "rack" }[:error]
      assert_equal 4, report[:gems].find { _1[:name] == "sqlite3" }[:variants].size
    end
  end

  def test_prefers_a_unique_compatible_locked_archive
    foreign = Gem::Platform.local.os == "java" ? "x86_64-linux-gnu" : "java"
    digest = Digest::SHA256.hexdigest("verified bytes")
    lock = <<~LOCK
      GEM
        remote: https://rubygems.org/
        specs:
          sample (1.0.0)
          sample (1.0.0-#{foreign})

      PLATFORMS
        ruby
        #{foreign}

      DEPENDENCIES
        sample

      CHECKSUMS
        sample (1.0.0) sha256=#{digest}
        sample (1.0.0-#{foreign}) sha256=#{digest}
    LOCK
    Dir.mktmpdir do |cache|
      candidate = File.join(cache, "sample-1.0.0.gem")
      File.write(candidate, "verified bytes")
      File.write(File.join(cache, "sample-1.0.0-#{foreign}.gem"), "verified bytes")
      row = Inventory.packages(lock, cache).first
      assert_equal "sample-1.0.0", row.fetch(:id)
      assert_equal "unique host-compatible cached variant", row.fetch(:variant_selection)
      File.write(candidate, "changed bytes")
      assert_equal "missing or mismatched checksum", Inventory.packages(lock, cache).first.fetch(:error)
    end
  end

  def test_an_archive_written_again_is_hashed_again
    Dir.mktmpdir do |cache|
      file = File.join(cache, "sample-1.0.0.gem")
      File.write(file, "first bytes")
      assert_equal Digest::SHA256.hexdigest("first bytes"), Inventory.archive_digest(file)
      File.write(file, "other bytes")
      assert_equal Digest::SHA256.hexdigest("other bytes"), Inventory.archive_digest(file)
      File.rename(file, "#{file}.old")
      File.write(file, "first bytes")
      assert_equal Digest::SHA256.hexdigest("first bytes"), Inventory.archive_digest(file)
    end
  end

  def test_sqlite_prepare_evidence_requires_exception_safe_cleanup
    source = <<~RUBY
      module SQLite3
        class Database
          def prepare sql
            stmt = SQLite3::Statement.new(self, sql)
            return stmt unless block_given?
            begin
              yield stmt
            ensure
              stmt.close unless stmt.closed?
            end
          end
        end
      end
    RUBY
    assert_equal 3, DependencyNativeSQLite.prepare_source(source).fetch(:line)
    refute DependencyNativeSQLite.prepare_source(source.sub(/^ +ensure\n/, ""))
  end
end
