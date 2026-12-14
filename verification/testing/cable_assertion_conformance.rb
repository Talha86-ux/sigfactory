# frozen_string_literal: true

# Check locked assertions on a private Action Cable test server.
require "digest"
require "json"

module CableAssertionConformance
  def self.conformance(plan, turbo_root)
    minitest_id = plan.fetch("sources").fetch("lib/minitest/assertions.rb").fetch("gem")
    cable_id = plan.fetch("sources").fetch("lib/action_cable/test_helper.rb").fetch("gem")
    begin
      gem "minitest", "= #{minitest_id.delete_prefix('minitest-')}"
      gem "actioncable", "= #{cable_id.delete_prefix('actioncable-')}"
    rescue Gem::LoadError => error
      return { unresolved: "the locked #{error.name} #{error.requirement} is not installed as a gem" }
    end
    require "active_support/all"
    require "action_cable"
    require "action_cable/subscription_adapter/test"
    require "action_cable/test_helper"
    require "action_cable/test_case"
    unless plan.fetch("sources").all? { |path, entry| matches?(path, entry) }
      return { unresolved: "loaded cable assertion sources differ from locked archives" }
    end
    %i[assert_broadcasts assert_no_broadcasts assert_broadcast_on].each do |name|
      method = ActionCable::TestCase.instance_method(name)
      raise "Unexpected cable assertion dispatch" unless method.owner == ActionCable::TestHelper &&
        method.source_location&.first == File.join(Gem.loaded_specs.fetch("actioncable").full_gem_path, "lib/action_cable/test_helper.rb")
    end
    cases = exercise(ActionCable::TestCase)
    if (turbo = plan["turbo"])
      unless turbo.all? { |path, entry| Digest::SHA256.file(File.join(turbo_root, path)).hexdigest == entry.fetch("sha256") }
        return { unresolved: "different Turbo helper sources" }
      end
      Object.const_set(:Turbo, Module.new)
      Turbo.const_set(:Streams, Module.new)
      load File.join(turbo_root, "app/channels/turbo/streams/stream_name.rb")
      load File.join(turbo_root, "lib/turbo/broadcastable/test_helper.rb")
      receiver = Class.new(ActiveSupport::TestCase) { include Turbo::Broadcastable::TestHelper }
      raise "Unexpected Turbo assertion mixin" unless receiver.instance_method(:assert_broadcasts).owner == ActionCable::TestHelper &&
        exercise(receiver) == cases
    end
    plan.merge(cases:, turbo_mixin: !!turbo)
  end

  def self.matches?(path, entry)
    gem = Gem.loaded_specs.values.find { _1.full_name == entry.fetch("gem") }
    gem && Digest::SHA256.file(File.join(gem.full_gem_path, path)).hexdigest == entry.fetch("sha256")
  end

  def self.exercise(klass)
    server = ActionCable.server
    server.config.logger = Logger.new(nil)
    server.config.cable = { "adapter" => "test" }
    test = klass.new("sigfactory_cable_assertion_probe")
    test.before_setup
    stream = "sigfactory-probe"
    other = "sigfactory-other"
    rows = {}
    rows[:empty] = passed(test.assert_no_broadcasts(stream))
    server.broadcast(stream, { value: 1 })
    rows[:total] = passed(test.assert_broadcasts(stream, 1))
    rows[:delta] = passed(test.assert_broadcasts(stream, 2) do
      server.broadcast(stream, { value: 2 })
      server.broadcast(stream, { value: 3 })
      :ignored
    end)
    rows[:unrelated] = passed(test.assert_no_broadcasts(stream) { server.broadcast(other, { value: 4 }) })
    rows[:restored] = passed(test.assert_broadcasts(stream, 3))
    rows[:payload] = passed(test.assert_broadcast_on(stream, { value: 1 }))
    rows[:block_payload] = passed(test.assert_broadcast_on(stream, { value: 4 }) { server.broadcast(stream, { value: 4 }) })
    rows[:wrong_total] = fails { test.assert_broadcasts(stream, 1) }
    rows[:wrong_delta] = fails { test.assert_no_broadcasts(stream) { server.broadcast(stream, { value: 5 }) } }
    rows[:wrong_payload] = fails { test.assert_broadcast_on(stream, { value: 9 }) }
    rows
  ensure
    test&.after_teardown
  end

  def self.passed(value)
    raise "Expected true from the cable assertion" unless value.equal?(true)
    "passed"
  end

  def self.fails
    yield
    raise "Unexpected cable assertion success"
  rescue Minitest::Assertion
    "failed"
  end

  def self.run(lock_file, cache)
    require "fileutils"
    require "open3"
    require "tmpdir"
    require "rubygems/installer"
    require_relative "../dependencies/inventory"
    require_relative "../dependencies/archive_dependency"
    require_relative "../dependencies/installed_archives"
    require_relative "portable_cable_assertions"
    lock = File.binread(lock_file)
    plan = PortableCableAssertions.plan(lock, cache)
    return plan if plan[:unresolved]
    id = plan.fetch(:sources).fetch(PortableCableAssertions::MINITEST).fetch(:gem)
    # Action Cable and its Rails gems come from the archive cache when the
    # lock names versions this Ruby does not have, as minitest does.
    archives = [File.join(cache, "#{id}.gem"), *ArchiveDependency.closure_archives(lock, cache, ["actioncable"])]
    # Turbo's helper goes to a folder of this run: the folder of installed
    # gems may be shared with another run, so nothing is written there.
    Dir.mktmpdir("sigfactory-cable-") do |scratch|
      turbo_root = File.join(scratch, "turbo")
      if (turbo = plan[:turbo])
        package = turbo.fetch(PortableCableAssertions::ENGINE).fetch(:gem)
        Gem::Package.new(File.join(cache, "#{package}.gem")).extract_files(turbo_root)
      end
      output, status = InstalledArchives.within(archives) do |root|
        Bundler.with_unbundled_env do
          # The methods the child runs count for this conformance (run_evidence.rb).
          command = [{ "GEM_PATH" => ([root] + Gem.path).uniq.join(File::PATH_SEPARATOR) },
            RbConfig.ruby, __FILE__, "--conformance", turbo_root]
          command = RunEvidence.child(*command) if defined?(RunEvidence)
          Open3.capture2(*command, stdin_data: JSON.generate(plan))
        end
      end
      raise "Locked cable assertion conformance failed" unless status.success?
      JSON.parse(output)
    end
  end
end

if $PROGRAM_NAME == __FILE__
  result = if ARGV.first == "--conformance"
    CableAssertionConformance.conformance(JSON.parse($stdin.read), ARGV.fetch(1))
  else
    CableAssertionConformance.run(*ARGV)
  end
  puts JSON.pretty_generate(result)
end
