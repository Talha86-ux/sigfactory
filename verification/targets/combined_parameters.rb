# frozen_string_literal: true

# Run in the app's bundle. The original writer knows which parameters
# are closed. The settled copy knows what each argument actually passes.
# A result moved to sig/own_results no longer appears in the second
# writer's set of candidates.
require "sigfactory"
require "fileutils"
require "json"

module CombinedParameters
  module_function

  def read(root)
    cli = Sigfactory::CLI.new(root:)
    project, facts, _, _, declared, outlines = cli.send(:prepare, frozen: true)
    raise "need fresh signatures without body inference" unless project && !facts.types_from_bodies
    workspace = cli.instance_variable_get(:@workspace)
    writer = Sigfactory::Signatures::Writer.new(facts, declared, outlines, workspace.contracts,
      written: workspace.written_variables(project.checked_files, facts), calls: workspace.module_calls(project.checked_files))
    writer.files
    [project, writer.own_parameters(templates: project.reads_templates?)]
  end

  def decide(project, methods, root) = evaluate(project, methods, root).select(&:type)

  def evaluate(project, methods, root, sources: nil)
    project.returning_nil(true)
    files = project.checked_files.grep(/\.rb\z/)
    names = files.flat_map { |path| Sigfactory::Parameters.names_in(path, File.read(File.join(root, path))) }
    checked = files - project.without_nil(files)
    return [] if checked.empty?

    calls = project.calls(checked)
    unread = (files - checked) | (files & project.failed.keys)
    unchecked = Sigfactory::Parameters.words(unread.to_h { |path| [path, File.read(File.join(root, path))] })
    answers = Sigfactory::Parameters.decide(methods, calls, names, unchecked:)
    if sources
      by_name = calls.group_by(&:name)
      answers.select(&:type).each do |answer|
        method = methods.find { _1.owner == answer.owner && _1.name == answer.method }
        sources[answer] = Sigfactory::Parameters.reaching(method, by_name).map do |call|
          inputs = Sigfactory::Parameters.match(method.parameters, call)
          [call.path, call.line, inputs.fetch(answer.parameter)]
        end.sort
      end
    end
    answers
  end

  # Only replace a complete parameter list the skeleton would write.
  # Keep the original block and result, even if the result is untyped.
  def write(root, methods, decisions, previous: [])
    files = Dir.glob("sig/{own_results,sigfactory}/**/*.rbs", base: root)
    lines = files.to_h { [_1, File.readlines(File.join(root, _1))] }
    index = Hash.new { |h, k| h[k] = [] }
    lines.each do |path, text|
      header = owner = nil
      text.each_with_index do |line, i|
        if (match = line.match(/\A(class|module) (::[\w:]+)\s*(?:<.*)?$/))
          header, owner = match.captures
        elsif line.start_with?("end")
          owner = nil
        elsif owner && (match = line.match(/\A  (?:private )?def (\w+[!?]?): /))
          index[[owner, match[1]]] << [path, i, header, match[0]]
        end
      end
    end
    own = "sig/own_results/results.rbs"
    changes = []
    decisions.group_by { [_1.owner, _1.method] }.each do |key, group|
      next unless index[key].one?

      path, i, header, prefix = index[key].first
      line = lines[path][i]
      next if lines[path][i + 1].to_s.match?(/\A\s+\|/)
      method = methods.find { [_1.owner, _1.name] == key } or next
      prior = previous.select { [_1.owner, _1.method] == key }
      old = Sigfactory::Signatures.parameters(method.parameters, types: prior.to_h { [_1.parameter, _1.type] })
      next unless line.start_with?("#{prefix}#{old} ")

      types = group.to_h { [_1.parameter, _1.type] }
      replacement = Sigfactory::Signatures.parameters(method.parameters, types:)
      next if old == replacement

      updated = line.sub(prefix + old) { prefix + replacement }
      if path == own
        lines[own][i] = updated
      elsif path.start_with?("sig/sigfactory/")
        lines.fetch(own) << "#{header} #{key.first}\n#{updated}end\n"
      else
        next
      end
      changes.concat(group - prior)
    end
    text = lines.fetch(own).join
    RBS::Parser.parse_signature(text)
    File.write(File.join(root, own), text)
    changes
  end

  def run(original, root, first: nil)
    base, methods = read(original)
    project, = read(root)
    paths = base.checked_files.grep(/\.rb\z/).sort
    raise "different sources" unless paths == project.checked_files.grep(/\.rb\z/).sort &&
      paths.all? { FileUtils.compare_file(File.join(original, _1), File.join(root, _1)) }

    keep = -> { FileUtils.cp_r(root, first) } if first
    settle(root, methods, project, keep:) do
      raise "regeneration failed" unless Sigfactory::CLI.new(root:).run(["rbs"]).zero?

      read(root).first
    end
  end

  # A newly typed formal can supply another method's actual argument.
  # Each round must preserve every earlier decision exactly and add a
  # slot. The original writer's finite set of slots bounds the loop.
  def settle(root, methods, project, keep: nil)
    changes = []
    rounds = []
    origins = {}
    loop do
      sources = {}
      answers = evaluate(project, methods, root, sources:)
      decisions = answers.select(&:type)
      lost = changes.reject { sources[_1] == origins.fetch(_1) }
      unless lost.empty?
        withdrawn = lost.map do |old|
          current = answers.find { |row| row.owner == old.owner && row.method == old.method && row.parameter == old.parameter }
          reason = current&.reason || (current ? "the input type or its sources changed" : "no checked input")
          old.to_h.merge(reason:, current: current&.type, sources: origins.fetch(old), now: sources[current])
        end
        return { status: "withdrawn", withdrawn:, rounds: }
      end

      break if (decisions - changes).empty?
      keep&.call if rounds.size == 1
      added = write(root, methods, decisions, previous: changes)
      break if added.empty?

      added.each { origins[_1] = sources.fetch(_1) }
      changes.concat(added)
      rounds << added.size
      project = yield
    end
    return { status: "unchanged" } if changes.empty?

    { status: "confirmed", parameters: changes.map { _1.to_h.merge(sources: origins.fetch(_1)) }, rounds: }
  end
end

if $PROGRAM_NAME == __FILE__
  File.write(ARGV.fetch(1), JSON.pretty_generate(CombinedParameters.run(ARGV.fetch(0), Dir.pwd, first: ARGV[2])))
end
