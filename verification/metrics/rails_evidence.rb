# frozen_string_literal: true

# Run the observers of changed premises in a private shop. Only a
# successful observer that ran the same body can answer for a change.
require_relative "rails_review"
require_relative "../queries/portable_model_queries"
require_relative "../contracts/lean_build"

class RailsEvidence
  WATCH = File.expand_path("../dependencies/run_evidence.rb", __dir__)

  def initialize(app, cache, output)
    @app, @cache, @output = app, cache, output
    @file = File.join(app, "Gemfile.lock")
    @lock = File.read(@file)
    @contracts = Contracts.for(@lock)
    @evidence = File.join(output, "evidence")
    @env = { "RAILS_ENV" => "test", "DATABASE_URL" => "sqlite3::memory:",
             "BUNDLE_GEMFILE" => File.join(app, "Gemfile") }
  end

  def shop(*args)
    Bundler.with_unbundled_env do
      Open3.capture3(@env, "bundle", "exec", "ruby", *args, chdir: @app)
    end
  end

  def run(changes)
    return {} if changes.empty?
    boot, error, status = shop("-r", "./config/environment", "-e", "puts Rails.version")
    return { boot_error: error.lines.find { _1.include?("Error)") } || (error.empty? ? boot : error).lines.first } unless status.success?

    FileUtils.mkdir_p(@evidence)
    reached = File.join(@output, "reached")
    File.write(reached, MethodReview.reached_lines(@file, @cache).join)
    @env.merge!("SIGFACTORY_RUN_EVIDENCE" => @evidence, "SIGFACTORY_REACHED" => reached)
    files = changes.values.flat_map { _1.fetch(:files) }
    names = MethodReview.premises.select { files.include?(_1.file) }.flat_map(&:observers).compact.uniq
    failures = {}
    names.each do |name|
      output, error, status = observe(name)
      File.write(File.join(@output, "#{name}.log"), output + error)
      failures[name] = status.success? ? JSON.parse(output)["unresolved"] : error.lines.first || "observer failed"
    end
    failures.compact!
    closures = EvidenceCheck.closures(@evidence).except(*failures.keys)
    { failures:, closures: closures.slice(*names) }
  end

  def observe(name)
    plan = File.join(@output, "#{name}.json")
    if name == "model_query_conformance"
      File.write(plan, JSON.generate(PortableModelQueries.plan(@lock, @cache)))
      return shop("-r", WATCH, File.expand_path("../queries/model_query_conformance.rb", __dir__), plan)
    end
    folder = @contracts.find { "#{_1.name}_conformance" == name && _1.conformance }
    raise "No observer #{name} in this shop" unless folder
    contract = folder.implementation
    args = ["-r", WATCH, folder.conformance]
    if folder.cases?
      cases = File.join(@output, "#{name}.cases")
      File.write(cases, Contracts::LeanBuild.cases(folder.model))
      args.push("--cases", cases)
    end
    unless contract.premises.empty? && contract.parts.empty?
      File.write(plan, JSON.generate(contract.plan(@lock, @cache, @app)))
      args.push("--plan", plan)
    end
    return shop(*args) unless contract.conformance_gems == :archives

    env = @env.reject { |k, _| k == "BUNDLE_GEMFILE" }
    Open3.capture3(env, RbConfig.ruby, *args, "--lock", @file, "--cache", @cache)
  end
end
