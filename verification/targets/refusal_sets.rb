# frozen_string_literal: true

# Counts the methods tydy refused on one target by the whole set of their
# reasons, so the next work can be chosen by how many methods it frees:
# a method refused for two reasons is freed only when both go. It reads
# the answers renamable.rb kept and the target's own templates, and changes
# nothing. Run it after renamable.rb, on the same run folder and output:
#
#   ruby verification/targets/refusal_sets.rb <run folder> <renamable output> [--top N]
#
# It writes refusal_sets.json beside the output's summary.json.

require "json"
require "optparse"
require_relative "renamable"

module RefusalSets
  # The kinds of a blocker, finer than Refusals' groups: each one is a
  # different piece of work that could take it away.
  KINDS = [
    ["no type", /\Athe receiver is untyped|could not resolve the call/],
    ["template", /\Aa template names /],
    ["initialize", /constructor called through|\Adef initialize in a file/],
    ["unread file", /in a file the type checker did not read/],
    ["interface", /goes through the interface /],
    ["gem hook", /looks up .* by name|declared by a library|a library may pass it/],
    ["literal name", /names the method by a literal|calls the method by name|alias names the method|observes the method name/]
  ].freeze

  def self.kind(reason) = KINDS.find { reason.match?(_2) }&.first || "other"

  # Every root of one kind, each with the methods it blocks, so the work
  # on that kind can read each method rather than a count.
  def self.listed(roots, prefix)
    roots.select { |root, _| root.start_with?(prefix) }.sort.to_h { |root, row| [root, { "frees" => row[:frees], "blocks" => row[:blocks].sort }] }
  end

  # How a template line names the method: as a call in its Ruby code, as a
  # symbol or a string there, or only in the markup around the code. Only
  # the first is a use a type could decide; the other two are places a
  # search finds that never call the method. A line is read alone, so a
  # tag that spans lines counts by the part on that line.
  def self.template_use(line, name)
    return "unknown" unless line
    bare = Regexp.escape(name.delete_suffix("="))
    code = line.scan(/<%=?-?(.*?)(?:-?%>|\z)/m).flatten.join("\n")
    code = line if code.empty? && !line.include?("<")
    return "markup only" unless code.match?(/(?<![\w@$])#{bare}(?![\w?!])/)
    stripped = code.gsub(/"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'/, '""').gsub(/(?<![:\w]):#{bare}\b/, "")
    stripped.match?(/(?<![\w@$:])#{bare}(?![\w?!])/) ? "call" : "symbol or string"
  end

  def self.examples(rows, count = 2) = rows.first(count)

  # Where a file the type checker did not read sits, by the work that would
  # read it or decide its places: the routes, the rest of config, the
  # tests, the database files, the tasks, the executables and scripts, and
  # the app and lib files outside those.
  FOLDERS = [
    ["config/routes.rb", %r{\Aconfig/routes(\.rb\z|/)}],
    ["config/", %r{\Aconfig/}],
    ["test/ and spec/", %r{\A(test|spec)/}],
    ["db/", %r{\Adb/}],
    ["lib/tasks and Rakefile", %r{\A(lib/tasks/|Rakefile\z)}],
    ["bin/", %r{\Abin/}],
    ["script/ and scripts/", %r{\Ascripts?/}],
    ["app/views", %r{\Aapp/views/}],
    ["app/", %r{\Aapp/}],
    ["lib/", %r{\Alib/}]
  ].freeze

  def self.folder(path) = FOLDERS.find { path.to_s.match?(_2) }&.first || "other"

  def self.count(answers, templates: ->(_path) {}, top: 15)
    done = answers.reject { _1.renamable.nil? }
    refused = done.reject(&:renamable)
    sets = Hash.new { |h, k| h[k] = [] }
    freed = Hash.new(0)
    run_time = 0
    refused.each do |answer|
      kinds = answer.blockers.map { kind(_1.fetch("reason")) }.uniq.sort
      sets[kinds.join(" + ")] << answer.target
      freed[kinds.first] += 1 if kinds.one?
      run_time += 1 if answer.assumptions.any? { _1.fetch("reason").end_with?(Renamable::RUN_TIME) }
    end
    # A root frees a method when every untyped receiver of that method lost
    # its type at that root and the method has no other blocker.
    roots = Hash.new { |h, k| h[k] = { blocks: Set.new, frees: 0 } }
    refused.each do |answer|
      untyped = answer.causes.select { |row, _| kind(row.fetch("reason")) == "no type" }
      untyped.each_value { roots[_1][:blocks] << answer.target }
      alone = answer.blockers.map { |row| kind(row.fetch("reason")) == "no type" ? answer.causes[row] : row.fetch("reason") }.uniq
      roots[alone.first][:frees] += 1 if alone.one? && untyped.any?
    end
    # A folder frees a method when every blocker of the method is an
    # unread file in that folder.
    folders = Hash.new { |h, k| h[k] = { blocks: Set.new, frees: 0, examples: [] } }
    refused.each do |answer|
      unread = answer.blockers.select { kind(_1.fetch("reason")) == "unread file" }
      groups = unread.map { folder(_1["path"]) }.uniq
      groups.each { folders[_1][:blocks] << answer.target }
      next unless groups.one? && unread.size == answer.blockers.size
      row = folders[groups.first]
      row[:frees] += 1
      row[:examples] << answer.target if row[:examples].size < 2
    end
    uses = Hash.new(0)
    template_only = { "methods" => 0, "every place a call" => 0, "no place a call" => 0, "some places calls" => 0, "examples with no call" => [] }
    refused.each do |answer|
      name = answer.target[/[#.](.+)\z/, 1]
      rows = answer.blockers.select { kind(_1.fetch("reason")) == "template" }
      next if rows.empty?
      seen = rows.map { template_use(templates.(_1["path"])&.lines&.dig(_1["line"].to_i - 1), name) }
      seen.each { uses[_1] += 1 }
      next unless answer.blockers.all? { kind(_1.fetch("reason")) == "template" }
      template_only["methods"] += 1
      if seen.all?("call") then template_only["every place a call"] += 1
      elsif seen.none?("call")
        template_only["no place a call"] += 1
        template_only["examples with no call"] << answer.target if template_only["examples with no call"].size < 3
      else template_only["some places calls"] += 1
      end
    end
    {
      "asked" => answers.size, "refused" => refused.size, "tydy_failed" => answers.size - done.size,
      "refused_with_run_time_names" => run_time,
      "sets" => sets.sort_by { |set, methods| [-methods.size, set] }.to_h { |set, methods| [set, { "methods" => methods.size, "examples" => examples(methods) }] },
      "freed_if_one_kind_went_away" => freed.sort_by { [-_2, _1] }.to_h,
      "no_type_roots" => roots.sort_by { |root, row| [-row[:frees], -row[:blocks].size, root] }.first(top).to_h { |root, row| [root, { "frees" => row[:frees], "blocks" => row[:blocks].size }] },
      "no_type_roots_total" => roots.size,
      # Every app method whose untyped result blocks a method, with the
      # methods it blocks, since the top cut above hides most of them and
      # each needs its own reason from `sigfactory untyped`.
      "app_method_roots" => listed(roots, "app method"),
      "parameter_roots" => listed(roots, "parameter"),
      "instance_variable_roots" => listed(roots, "instance variable"),
      "template_places" => uses.sort.to_h,
      "template_only" => template_only,
      "unread_folders" => folders.sort_by { |name, row| [-row[:frees], -row[:blocks].size, name] }.to_h { |name, row| [name, { "frees" => row[:frees], "blocks" => row[:blocks].size, "examples" => row[:examples] }] }
    }
  end

  def self.run(run_folder, output, top:)
    answers = Renamable.read_answers(run_folder, output)
    roots = [File.join(run_folder, "checked"), run_folder]
    templates = lambda do |path|
      next unless path
      file = roots.map { File.join(_1, path) }.find { File.file?(_1) }
      file && File.read(file, encoding: "UTF-8", invalid: :replace)
    end
    counts = count(answers, templates:, top:)
    File.write(File.join(output, "refusal_sets.json"), JSON.pretty_generate(counts) + "\n")
    counts
  end
end

if $PROGRAM_NAME == __FILE__
  options = { top: 15 }
  OptionParser.new { |o| o.on("--top N", Integer) { options[:top] = _1 } }.parse!
  run_folder, output = ARGV
  abort "usage: refusal_sets.rb <run folder> <renamable output> [--top N]" unless output
  puts JSON.pretty_generate(RefusalSets.run(run_folder, output, **options))
end
