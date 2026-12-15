# frozen_string_literal: true

# Measure what one folder's own tests notice. Each test process sees a temporary copy
# of the same sources. Neither a target nor a running application is an input.
# Run with bundle exec ruby verification/metrics/mutants.rb FOLDER ...
require "fileutils"
require "json"
require "open3"
require "rbs"
require "tmpdir"

module Mutants
  ROOT = File.expand_path("../..", __dir__)
  SIGNATURES = %w[result optional method].freeze
  ROWS = %w[change drop].freeze

  # Use the parser's ranges so dropping a method takes its overloads too.
  def self.signature(text, mode, before = "")
    declarations = RBS::Parser.parse_signature(text).last
    declarations.each do |owner|
      next unless owner.respond_to?(:members)
      owner.members.grep(RBS::AST::Members::MethodDefinition).each do |member|
        next if before.include?(member.location.source)
        result = member.overloads.first&.method_type&.type&.return_type
        next unless result&.location

        location = mode == "method" ? member.location : result.location
        value = result.location.source
        replacement = case mode
                      when "result" then value == "bool" ? "::String" : "bool"
                      when "optional" then value.end_with?("?") ? value.delete_suffix("?") : "(#{value})?"
                      when "method" then ""
                      end
        changed = text.dup
        changed[location.start_pos...location.end_pos] = replacement
        RBS::Parser.parse_signature(changed)
        what = mode == "method" ? "drop method" : "#{value} to #{replacement}"
        return [changed, "#{owner.name} #{member.name}: #{what}"]
      end
    end
    nil
  end

  # Repeat the same edit in every test of the selected member. Otherwise
  # a negative example could take the only edit before a positive one ran.
  def self.select_edit(description)
    return false if @invalid
    return false if @chosen && @chosen != description
    @chosen = description
    File.write(ENV.fetch("MUTANT_NOTE"), description)
    true
  end

  def self.edit(text, before = "")
    change = signature(text, ENV.fetch("MUTANT"), before)
    change && select_edit(change.last) ? change.first : text
  rescue RBS::ParsingError
    @invalid = true
    File.write(ENV.fetch("MUTANT_NOTE"), "invalid")
    raise
  end

  module Writer
    def written(name, **options)
      text, report = super
      return [text, report] unless name == ENV.fetch("SUBJECT") && report[:written]
      [Mutants.edit(text, options.fetch(:text, "")), report]
    end
  end

  # Some contracts write a model sheet. Its complete RBS first reaches
  # the test helper when the certificate is requested.
  module Certificate
    def certified(name, report:, signatures:)
      return super unless name == ENV.fetch("SUBJECT")
      super(name, report:, signatures: Mutants.edit(signatures))
    end
  end

  module Rows
    def text
      super.tap do |source|
        if @changed
          @number = (@number || 0) + 1
          File.write("row-#{object_id}-#{@number}.lean", source)
        end
      end
    end

    def decide(checker, *arguments, about: nil)
      last = arguments.last
      drop = ENV.fetch("MUTANT") == "drop"
      if last.start_with?("[") && last != "[]"
        replacement = drop ? "(List.drop 1 #{last})" : last.sub(/"[^"]*"/, '"changed"')
        return super if replacement == last
        action = drop ? "drop first written row" : "change first written name"
      elsif %w[.bool .untyped].include?(last)
        replacement = last == ".bool" ? ".untyped" : ".bool"
        action = drop ? "drop decision" : "change result tag"
      else
        return super
      end
      return super unless !@changed && Mutants.select_edit("#{checker}: #{action}")
      @changed = true
      return if action == "drop decision"
      arguments[-1] = replacement
      super(checker, *arguments, about:)
    end
  end

  # Only take whole top-level commands with an unambiguous boundary.
  def self.lean(text)
    edits = {}
    if (match = text.match(/^theorem (\w+)[^\n]*(?:\n[ \t]+[^\n]*)*/))
      edits["delete theorem #{match[1]}"] = text.sub(match[0], "")
    end
    if (match = text.match(/^(def (\w+) [^\n]*: Bool :=)[^\n]*(?:\n[ \t]+[^\n]*)*/))
      edits["#{match[2]} always true"] = text.sub(match[0]) { "#{match[1]} true" }
    end
    edits
  end

  # Parsing is separate from proving. A broken theorem can parse perfectly
  # and still fail to prove what the contract promises.
  def self.parses?(copy, paths)
    return false if paths.empty?
    File.write(File.join(copy, "Parse.lean"), <<~LEAN)
      import Lean
      open Lean
      run_cmd do
        let env ← getEnv
        for path in [#{paths.map(&:dump).join(", ")}] do
          discard <| Parser.testParseFile env path
    LEAN
    output, status = Open3.capture2e("lean", "Parse.lean", chdir: copy)
    return true if status.success?
    return false if output.include?("failed to parse file")
    raise output
  end

  def self.copy_sources(copy)
    files, status = Open3.capture2("git", "ls-files", "-z")
    raise "Cannot list sources" unless status.success?
    files.split("\0").each do |path|
      next unless File.file?(path)
      FileUtils.mkdir_p(File.dirname(File.join(copy, path)))
      FileUtils.cp(path, File.join(copy, path))
    end
  end

  def self.test(copy, tests, mode)
    env = { "BUNDLE_GEMFILE" => File.join(copy, "Gemfile"), "MUTANT" => mode,
            "MUTANT_NOTE" => File.join(copy, "note"), "SUBJECT" => File.basename(File.dirname(tests.first)) }
    script = "verification/metrics/mutants.rb"
    output, status = Open3.capture2e(env, RbConfig.ruby, "-rbundler/setup", script, "--child", *tests, chdir: copy)
    unless output.match?(/\b[1-9]\d* runs?, \d+ assertions?/) && !status.signaled?
      raise "Test runner failed: #{output.lines.last(12).join}"
    end
    raise "Baseline failed: #{output}" if mode == "baseline" && !status.success?
    status.success?
  end

  def self.run(folder)
    start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    relative = File.realpath(folder).delete_prefix("#{ROOT}/")
    abort "Expected a contract folder" unless relative.start_with?("verification/contracts/")
    tests = Dir["#{relative}/*_test.rb"].sort
    abort "No tests in #{relative}" if tests.empty?
    results = { refused: [], survived: [], skipped: [] }
    Dir.mktmpdir do |copy|
      # The tracked tree excludes installed gems, target checkouts and old runs.
      copy_sources(copy)
      test(copy, tests, "baseline")
      note = File.join(copy, "note")
      check = lambda do |mode, label = nil|
        File.write(note, label.to_s)
        passed = test(copy, tests, mode)
        description = File.read(note)
        if ROWS.include?(mode)
          paths = Dir["row-*.lean", base: copy]
          description = "" unless parses?(copy, paths)
          paths.each { File.delete(File.join(copy, _1)) }
        end
        if description.empty? || description == "invalid"
          results[:skipped] << (label || mode)
        else
          results[passed ? :survived : :refused] << description
        end
      end
      model = Dir["#{relative}/*.lean"].first
      SIGNATURES.each { check.call(_1) }
      if model && tests.any? { _1.end_with?("_certificate_test.rb") }
        ROWS.each { check.call(_1) }
        source = File.read(model)
        lean(source).each do |label, changed|
          File.write(File.join(copy, model), changed)
          if parses?(copy, [model])
            check.call("lean", label)
          else
            results[:skipped] << label
          end
        ensure
          File.write(File.join(copy, model), source)
        end
      end
    end
    seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - start
    { contract: relative, made: results[:refused].size + results[:survived].size,
      refused: results[:refused].size, survived: results[:survived].size, seconds: seconds.round(2), **results.transform_keys { "#{_1}_edits" } }
  end
end

if $PROGRAM_NAME == __FILE__
  if ARGV.first == "--child"
    require "minitest/autorun"
    require_relative "../contracts/contract_case"
    tests = ARGV.drop(1)
    ARGV.replace(%w[--seed 1])
    mode = ENV.fetch("MUTANT")
    if Mutants::SIGNATURES.include?(mode)
      boundary = tests.any? { _1.end_with?("_certificate_test.rb") } ? Mutants::Certificate : Mutants::Writer
      Contracts::ContractCase.prepend(boundary)
    elsif Mutants::ROWS.include?(mode)
      Contracts::Lean.prepend(Mutants::Rows)
    end
    tests.each { require File.expand_path(_1) }
  else
    abort "Give a contract folder" if ARGV.empty?
    folders = ARGV.map { File.realpath(_1) }
    Dir.chdir(Mutants::ROOT) { folders.each { puts JSON.generate(Mutants.run(_1)) } }
  end
end
