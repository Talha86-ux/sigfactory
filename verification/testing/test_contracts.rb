# frozen_string_literal: true

# Recover test-only definitions from the active methods and their archived
# sources. A conditional definition needs an exact live source location.
require_relative "../dependencies/inventory"
require_relative "../returns/guard_selection"
require "json"

module TestContracts
  ASSERTIONS = "37e72395887148fdfb30f559673c2d7b975402c2c66e6166a3bfb03e367bc726"
  DECLARATIVE = "d4b819cc57fae57a1e94008155a568152f0d408505b6da06434d5df529d41f19"

  def self.lookup(row, gem, source)
    raise "Installed source mismatch" unless row.fetch("digest") == Digest::SHA256.hexdigest(source)
    nodes = []
    tree = Prism.parse(source)
    raise unless tree.success?
    tree.value.breadth_first_search do |n|
      nodes << n if n.is_a?(Prism::DefNode) && n.name.to_s == row["name"] && n.location.start_line == row["line"]
      false
    end
    raise "Missing live definition" unless nodes.one?
    defs = gem.fetch("methods").select do |m|
      keys = %w[owner name singleton parameters path]
      m.values_at(*keys) == row.values_at(*keys)
    end
    return "inventory" if defs.one?
    raise "Ambiguous inventory" unless defs.empty?
    observed = row.merge("gem" => gem.fetch("name"), "active" => true, "source_sha256" => row.fetch("digest"))
    matches = gem.fetch("guarded", []).select do |candidate|
      entry = candidate.merge("gem" => gem.fetch("name"))
      GuardSelection.key(entry) == GuardSelection.key(observed) && !GuardSelection.reason(entry, [observed], false)
    end
    raise "Unverified conditional" unless matches.one?
    row["guards"] = matches.first.fetch("guards")
    raise "Review changed test registration" unless row["digest"] == DECLARATIVE && row["name"] == "test"
    guarded = tree.value.breadth_first_search do |n|
      n.is_a?(Prism::UnlessNode) && n.predicate.slice == "defined?(Spec)" && n.statements.body.include?(nodes.first)
    end
    raise "Missing conditional guard" unless guarded
    "conditional definition confirmed by live owner and line"
  end

  def self.verify!(trace, source, cache)
    trace.fetch("methods").group_by { _1.fetch("gem") }.each do |id, methods|
      gem = source.fetch("gems").find { _1["id"] == id }
      archive = File.join(cache, "#{id}.gem")
      raise unless Digest::SHA256.file(archive).hexdigest == gem.fetch("sha256")
      files = {}
      paths = methods.map { _1["path"] }
      Inventory.sources(archive) { |path, entry| files[path] = entry.read if paths.include?(path) }
      methods.each do |row|
        row["match"] = lookup(row, gem, files.fetch(row["path"]))
      end
    end
    trace.fetch("digests").each do |path, digest|
      raise unless Digest::SHA256.file(File.expand_path("../../test/fixture/shop/#{path}", __dir__)).hexdigest == digest
    end
  end

  def self.assertion(row)
    raise unless row.fetch("digest") == ASSERTIONS && row["owner"] == "Minitest::Assertions"
    types = { "exp" => "top", "act" => "top", "obj" => "::Minitest::_Empty", "msg" => "?::String?" }
    slots = row.fetch("parameters").map do |kind, name|
      raise unless kind == (name == "msg" ? "opt" : "req")
      types.fetch(name)
    end
    "def #{row.fetch('name')}: (#{slots.join(', ')}) -> true"
  end

  def self.render(trace)
    assertions = trace.fetch("methods").select { %w[assert_empty assert_equal].include?(_1["name"]) }
    raise unless assertions.size == 2
    <<~RBS
      module ::Minitest
      end
      interface ::Minitest::_Empty
        def empty?: () -> top
      end
      module ::Minitest::Assertions
        #{assertions.map { assertion(_1) }.join("\n  ")}
      end
      class ::Minitest::Runnable
      end
      class ::Minitest::Test < ::Minitest::Runnable
        include ::Minitest::Assertions
      end
      class ::ActiveSupport::TestCase < ::Minitest::Test
        def self.setup: () { () [self: instance] -> void } -> void
        def self.test: (::String) { () [self: instance] -> void } -> void
        def regular: (?::String) -> ::Customer
      end
      class ::OrderTest < ::ActiveSupport::TestCase
      end
      class ::Time
        def self.current: () -> (::Time | ::ActiveSupport::TimeWithZone)
      end
      class ::Customer
        def self.create!: (name: ::String, email: ::String) -> ::Customer
      end
      interface ::Customer::_OrderCreation
        def create!: (total: ::Money[::Integer], placed_at: ::Time | ::ActiveSupport::TimeWithZone) -> ::Order
      end
    RBS
  end

  def self.generate(root, cache)
    trace = JSON.parse(File.read("#{root}/test_trace.json"))
    verify!(trace, JSON.parse(File.read("#{root}/source.json")), cache)
    text = render(trace)
    base = File.read("#{root}/key_scopes.rbs")
    original = "def orders: () -> ::OrderListing"
    raise unless base.scan(original).one?
    updated = base.sub(original, "def orders: () -> (::OrderListing & ::Customer::_OrderCreation)")
    raise if [text, updated].any? { _1.include?("untyped") }
    File.write("#{root}/test_scopes.rbs", updated)
    File.write("#{root}/testing.rbs", text)
    trace["signatures"] = [text, updated].map { Digest::SHA256.hexdigest(_1) }
    trace["assumptions"] = ["Successful assertion return only", "Public empty? method", "Ordinary test receiver",
                            "Single-record creation and shop attributes", "Only block registrations"]
    File.write("#{root}/testing.json", JSON.pretty_generate(trace))
  end
end

TestContracts.generate(*ARGV) if $PROGRAM_NAME == __FILE__
