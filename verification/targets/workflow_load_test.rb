# frozen_string_literal: true

# Start the reporting commands with the bundle and load flags of their
# workflow steps. Use a shop run in a temporary folder. Never run the
# shell that checks out a target or publishes the results.
require "bundler"
require "minitest/autorun"
require "open3"
require "shellwords"
require "tmpdir"
require "yaml"
require_relative "run_folder"

class WorkflowLoadTest < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  def commands(workflow, job)
    file = File.join(ROOT, ".github/workflows/#{workflow}.yml")
    steps = YAML.safe_load_file(file).fetch("jobs").fetch(job).fetch("steps")
    steps.filter_map { _1["run"] }.join("\n")
  end

  # Stop at the script. The rest of the command names the runner's files.
  def start(text, name, *args)
    line = text.lines.find { _1.include?("/#{name}.rb") && _1.match?(/\bruby\s/) }
    refute_nil line, "no Ruby command for #{name}"
    words = Shellwords.split(line.strip.delete_prefix("place=$(").gsub("$here", "verification/targets"))
    script = words.index { _1.end_with?("/#{name}.rb") }
    argv = words.take(script + 1)
    env = argv.first == "bundle" ? {} : { "GEM_HOME" => @empty, "GEM_PATH" => @empty }
    # The fresh measure reads the KPIs with Ruby's bundled libraries.
    # Leave locally installed gems such as Steep out of that search.
    env["GEM_PATH"] = @libraries if env["GEM_PATH"] && name == "numbers" && args.first != "same"
    out, err, status = Bundler.with_unbundled_env do
      Open3.capture3(env, *argv, *args, chdir: ROOT)
    end
    assert status.success?, "#{argv.join(' ')}\n#{err}"
    out
  end

  def libraries(dir)
    # RBS uses Prism and Logger. These and CSV ship with Ruby but can be installed
    # outside its default gems, alongside the checker on a developer's host.
    FileUtils.mkdir_p("#{dir}/specifications")
    %w[gems extensions].each { |name| File.symlink("#{Gem.default_dir}/#{name}", "#{dir}/#{name}") }
    Dir.glob("#{Gem.default_dir}/specifications/{csv,rbs,prism,logger}-[0-9]*.gemspec").each do |spec|
      File.symlink(spec, "#{dir}/specifications/#{File.basename(spec)}")
    end
    dir
  end

  def test_numbers_and_publication
    Dir.mktmpdir do |dir|
      @empty = "#{dir}/empty"
      Dir.mkdir(@empty)
      @libraries = libraries("#{dir}/libraries")
      folder = RunFolder.write("#{dir}/out", last: [])
      file = "#{dir}/shop.json"
      %w[measure numbers].each do |job|
        out = start(commands("target", job), "numbers", "shop", folder, "0")
        assert_operator JSON.parse(out).dig("kpi", "trust", "lean_models"), :>, 0
        File.write(file, out)
      end
      publish = commands("target", "publish")
      start(publish, "comparisons", dir, file)
      script = publish[/bash (verification\/targets\/\w+\.sh)/, 1]
      refute_nil script
      run = "2026-01-01T0000Z-abcdef0"
      start(File.read(File.join(ROOT, script)), "keep_runs", dir, run, file)
      kept = "#{dir}/runs/#{run}"
      keep = commands("targets", "keep")
      start(keep, "numbers", "same", file, "#{kept}/shop.json")
      start(keep, "compare", kept, kept)
      start(commands("pages", "build"), "dashboard", "#{dir}/kpi.jsonl", "#{dir}/site")
      assert File.file?("#{dir}/site/index.html")
    end
  end
end
