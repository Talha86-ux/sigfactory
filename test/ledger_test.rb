# frozen_string_literal: true

require "test_helper"
require "open3"
require "tmpdir"

# The ledger is written only with its switch, follows a type through the
# rows it reads, and is what the Lean checker certifies.
class LedgerTest < Minitest::Test
  SOURCE = <<~RUBY
    class Box
      def initialize(n)
        @n = n
      end
      def n = @n
      def twice = n * 2
      def label = "x" + twice.to_s
      def raw = JSON.parse("1")
      def wrap = raw
      def self.make = new(1)
    end
  RUBY

  def project(root, ledger:)
    Probe.write(root, "box.gemspec", 'Gem::Specification.new { |s| s.name = "box" }')
    Probe.write(root, "lib/box.rb", SOURCE)
    status, _, err = Shop.sigfactory(root, "init")
    assert_equal 0, status, err
    File.write(File.join(root, "config/sigfactory.rb"), "Sigfactory.types_from_bodies = true\n")
    saved = ENV.fetch("SIGFACTORY_LEDGER", nil)
    ledger ? ENV["SIGFACTORY_LEDGER"] = "1" : ENV.delete("SIGFACTORY_LEDGER")
    status, _, err = Shop.sigfactory(root, "rbs")
    assert_equal 0, status, err
  ensure
    saved.nil? ? ENV.delete("SIGFACTORY_LEDGER") : ENV["SIGFACTORY_LEDGER"] = saved
  end

  def rows(root)
    head, *lines = File.readlines(File.join(root, ".sigfactory/ledger.tsv"), chomp: true).map { _1.split("\t", -1) }
    lines.to_h { |line| row = head.zip(line).to_h; [row.fetch("row_id"), row] }
  end

  def test_no_ledger_without_the_switch
    Dir.mktmpdir do |root|
      project(root, ledger: false)
      refute File.exist?(File.join(root, ".sigfactory/ledger.tsv"))
    end
  end

  def test_a_type_reads_the_rows_it_follows_from
    Dir.mktmpdir do |root|
      project(root, ledger: true)
      rows = rows(root)
      assert_equal "sig:::Box.new", rows.fetch("p:::Box#initialize(n)").fetch("assumes")
      assert_equal "p:::Box#initialize(n)", rows.fetch("v:::Box@n").fetch("deps")
      assert_equal "v:::Box@n", rows.fetch("m:::Box#n").fetch("deps")
      assert_equal "m:::Box#n", rows.fetch("m:::Box#twice").fetch("deps")
      assert_equal "sig:::Integer#*", rows.fetch("m:::Box#twice").fetch("assumes")
      assert_equal "m:::Box#raw", rows.fetch("m:::Box#wrap").fetch("deps")
      rows.each_value { |row| row.fetch("deps").split(",").each { assert_operator rows.fetch(_1).fetch("layer").to_i, :<, row.fetch("layer").to_i } }
      # raw loses its type first, and wrap reads it.
      assert_equal "m:::Box#raw\t1", File.readlines(File.join(root, ".sigfactory/ledger_roots.tsv"), chomp: true)[1].split("\t").first(2).join("\t")
    end
  end

  def test_lean_certifies_the_withdrawal
    skip "lean is not installed" unless system("lean", "--version", out: File::NULL, err: File::NULL)

    Dir.mktmpdir do |root|
      project(root, ledger: true)
      runner = File.expand_path("../bin/lean-run", __dir__)
      model = File.expand_path("../verification/lean/LedgerCheck.lean", __dir__)
      out, status = Open3.capture2e(runner, model, File.join(root, ".sigfactory/ledger.tsv"), "sig:::Integer#*")
      assert status.success?, out
      # twice multiplies, and label reads twice.
      assert_includes out, "withdrawn\t2\ncertified\ttrue"
    end
  end
end
