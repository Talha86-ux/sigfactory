# frozen_string_literal: true

# Check the archived Minitest with the verified Rails test case loaded.
require "digest"
require "json"

module AssertionCallsConformance
  def self.conformance(plan, minitest_root)
    sources = plan.fetch("sources")
    gem "minitest", "= #{sources.fetch('lib/minitest/assertions.rb').fetch('gem').delete_prefix('minitest-')}"
    gem "activesupport", "= #{sources.fetch('lib/active_support/test_case.rb').fetch('gem').delete_prefix('activesupport-')}"
    require "active_support"
    require "active_support/test_case"
    minitest_path = File.join(minitest_root, "lib/minitest/assertions.rb")
    rails = Gem.loaded_specs.fetch("activesupport")
    rails_path = File.join(rails.full_gem_path, "lib/active_support/test_case.rb")
    unless sources.fetch("lib/minitest/assertions.rb").values_at("gem", "sha256") ==
        ["minitest-#{Minitest::VERSION}", Digest::SHA256.file(minitest_path).hexdigest] &&
        sources.fetch("lib/active_support/test_case.rb").values_at("gem", "sha256") ==
          [rails.full_name, Digest::SHA256.file(rails_path).hexdigest]
      return { unresolved: "loaded assertion sources differ from locked archives" }
    end
    test = ActiveSupport::TestCase.new("sigfactory_assertion_probe")
    %i[assert_match assert_empty assert_includes refute_match assert_no_match].each do |name|
      method = test.method(name)
      raise "Unexpected assertion dispatch" unless method.source_location&.first == minitest_path &&
        method.owner == (name == :assert_no_match ? ActiveSupport::TestCase : Minitest::Assertions)
    end
    positive = {
      assert_match: [[/x/, "x"], [".", "."]], assert_empty: [[[]]], assert_includes: [[["x"], "x"]],
      assert_no_match: [[".", "x"], [/x/, nil]]
    }
    negative = {
      assert_match: [[/x/, "y"], [".", "x"], [/x/, nil]], assert_empty: [[[1]], [Object.new]],
      assert_includes: [[["x"], "y"]], assert_no_match: [[/x/, "x"], [".", "."]]
    }
    passed = positive.to_h do |name, cases|
      results = cases.map do |args|
        answer = test.public_send(name, *args)
        if answer.instance_of?(MatchData) && answer[0] == args.last
          "matchData"
        elsif answer.equal?(true)
          "passed"
        else
          raise "Unexpected successful assertion #{name}"
        end
      end
      raise "Different successful assertion outcomes" unless results.uniq.one?
      [name, results.first]
    end
    failed = negative.to_h do |name, cases|
      cases.each do |args|
        begin
          test.public_send(name, *args)
        rescue Minitest::Assertion
          next
        end
        raise "Unexpected assertion success #{name}"
      end
      [name, "raised"]
    end
    plan.merge(passed:, failed:)
  end

  def self.run(lock_file, cache)
    require "open3"
    require "tmpdir"
    require "rubygems/installer"
    require_relative "../dependencies/inventory"
    require_relative "../dependencies/archive_dependency"
    require_relative "../dependencies/installed_archives"
    require_relative "portable_assertion_calls"
    lock = File.binread(lock_file)
    plan = PortableAssertionCalls.plan(lock, cache)
    return plan if plan[:unresolved]
    id = plan.fetch(:sources).fetch(PortableAssertionCalls::MINITEST).fetch(:gem)
    archives = [File.join(cache, "#{id}.gem"), *ArchiveDependency.closure_archives(lock, cache, ["activesupport"])]
    InstalledArchives.within(archives) do |root|
      spec = Gem::Specification.load(File.join(root, "specifications", "#{id}.gemspec"))
      output, status = Bundler.with_unbundled_env do
        # The methods the child runs count for this conformance (run_evidence.rb).
        command = [{ "GEM_PATH" => ([root] + Gem.path).uniq.join(File::PATH_SEPARATOR) },
          RbConfig.ruby, __FILE__, "--conformance", spec.full_gem_path]
        command = RunEvidence.child(*command) if defined?(RunEvidence)
        Open3.capture2(*command, stdin_data: JSON.generate(plan))
      end
      raise "Locked assertion conformance failed" unless status.success?
      JSON.parse(output)
    end
  end
end

if $PROGRAM_NAME == __FILE__
  result = if ARGV.first == "--conformance"
    AssertionCallsConformance.conformance(JSON.parse($stdin.read), ARGV.fetch(1))
  else
    AssertionCallsConformance.run(*ARGV)
  end
  puts JSON.pretty_generate(result)
end
