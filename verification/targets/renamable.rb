# frozen_string_literal: true

# Counts how many of an app's own methods tydy can rename with the
# signatures of the gem and nothing else, and what stops the
# others. The count of untyped calls says how much is untyped; this says
# how far an app is from a refactoring tool that needs every call typed.
#
#   ruby verification/targets/renamable.rb <run folder> <output folder> \
#     --tydy <tydy checkout> [--top 10] [--workers N]
#
# The run folder is the output of rename_app.sh. Its checked folder
# holds the app's files and the signatures after init.
# The script runs scarp once there for the calls, then `tydy refs` for
# every def under app/ and lib/, which reads those calls and writes
# nothing. Each of N tydy processes (one a processor by default) answers
# every Nth method in one go; scarp must be on PATH.
# Each answer stays in the output folder
# (refs/), and summary.md holds the two tables.
require "etc"
require "fileutils"
require "json"
require "open3"
require "optparse"
require "prism"
require_relative "../metrics/call_gap"
require_relative "refusals"

module Renamable
  UNDER = %w[app lib].freeze

  # One def of the app: the RBS name tydy takes, and where it is.
  Method = Data.define(:target, :path, :line)

  # The defs of one Ruby text with the owner RBS gives each. A def in the
  # body of `class << self` or a `def self.` is a singleton method. A concern's
  # class_methods block defines instance methods of ClassMethods. A def inside
  # another def, or in a block whose self the text does not settle, has no
  # owner tydy can name, and is left out.
  class Defs < Prism::Visitor
    attr_reader :found

    def initialize(path)
      super()
      @path = path
      @nesting = []
      @singleton = false
      @found = []
      @blocks = 0
    end

    def visit_class_node(node) = within(node.constant_path) { super }

    def visit_module_node(node) = within(node.constant_path) { super }

    def visit_singleton_class_node(node)
      return unless node.expression.is_a?(Prism::SelfNode)

      before = @singleton
      @singleton = true
      super
      @singleton = before
    end

    def visit_call_node(node)
      if node.name == :class_methods && node.receiver.nil? && @blocks.zero? && !@singleton && !@nesting.empty? && node.block.is_a?(Prism::BlockNode)
        # The including class extends this module. Asking for a singleton
        # method of the concern would miss the very def we want to rename.
        @nesting.push("ClassMethods")
        node.block.body&.then { visit(_1) }
        @nesting.pop
      elsif node.block.is_a?(Prism::BlockNode)
        node.receiver&.then { visit(_1) }
        node.arguments&.then { visit(_1) }
        @blocks += 1
        visit(node.block)
        @blocks -= 1
      else
        super
      end
    end

    def visit_def_node(node)
      return unless @blocks.zero? && !@nesting.empty?

      singleton = @singleton || node.receiver.is_a?(Prism::SelfNode)
      return if node.receiver && !node.receiver.is_a?(Prism::SelfNode)

      owner = "::#{@nesting.join("::")}"
      @found << Method.new(target: "#{owner}#{singleton ? "." : "#"}#{node.name}", path: @path, line: node.location.start_line)
    end

    private

    def within(path)
      name = path.slice.delete_prefix("::")
      return yield if name.empty?

      before = [@nesting, @singleton]
      @nesting = path.slice.start_with?("::") ? [name] : @nesting + [name]
      @singleton = false
      yield
      @nesting, @singleton = before
    end
  end

  def self.defs(root)
    UNDER.flat_map { Dir.glob("#{_1}/**/*.rb", base: root) }.sort.flat_map do |path|
      visitor = Defs.new(path)
      Prism.parse(File.read(File.join(root, path))).value.accept(visitor)
      visitor.found
    end.uniq(&:target)
  end

  # The words of a reason with the names in it taken out, so one kind of
  # reason at many methods is one group: each RBS name, each method or
  # local name the reason quotes, and each line number.
  def self.shape(reason)
    reason.gsub(/::[\w:]+(?:[#.][^\s,;:]+)?/, "_")
          .gsub(/\b(parameter|reach|reaches|hides) [^\s,;:]+/) { "#{_1.split.first} _" }
          .gsub(/^[^\s]+ names a method/, "_ names a method")
          .gsub(/line \d+/, "line _")
          .gsub(/\(\w+\) on .+\z/, "(_) on _")
          .gsub(/a literal "[^"]*"/, %q(a literal "_"))
          .gsub(/\Aa template names .+, and the type checker/, "a template names _, and the type checker")
          .gsub(/the gem \S+ looks up \S+ by name/, "the gem _ looks up _ by name")
          .gsub(/\A[\w?!]+\(:[^)]*\)/, "_(:_)")
          .gsub(/\A&:\S+/, "&:_")
          .gsub(/\Aattr_\w+ :\S+ declares more than \S+/, "attr_ :_ declares more than _")
  end

  # A file of the calls document with its sends by range, as CallGap reads
  # one side, and the file's text for following a local back.
  def self.places(calls, root)
    calls.to_h do |path, file|
      sends = (file["calls"] || []).to_h { [CallGap.range(_1), _1] }
      text = File.exist?(File.join(root, path)) ? File.read(File.join(root, path)) : nil
      [path, CallGap::Place.new({}, sends, text)]
    end
  end

  # The calls tydy read in place of the plain files where the run wrote
  # compiled texts: a compiled template's calls stand at the template's own
  # path, because its line N is the template's line N, and a noted text's
  # calls stand at the Ruby file it notes. Without them every untyped
  # receiver in a template had no call to trace its root from.
  def self.compiled_places(run_folder)
    folder = compiled_templates(run_folder) or return {}
    manifest = JSON.parse(File.read(File.join(folder, "templates.json")))
    originals = manifest.fetch("templates").filter_map { [_1["compiled"], _1["path"]] if _1["compiled"] }.to_h
    Array(manifest["noted"]).each { originals[_1.fetch("text")] = _1.fetch("path") }
    files = JSON.parse(File.read(File.join(folder, "calls.json"), encoding: "UTF-8")).fetch("files")
    compiled = files.select { originals.key?(_1.fetch("path")) }.to_h { [_1.fetch("path"), _1] }
    places(compiled, folder).transform_keys(originals)
  end

  # The root of a call whose receiver is untyped. CallGap names the
  # declaration of the call that lost the type on its other side; here
  # there is one side, so a call that lost the type with a typed receiver
  # is named by the declaration it reached itself.
  def self.lost_at(call, place, depth = 0)
    first = (call["receiver_chain"] || []).reverse.find { _1["type"] == CallGap::UNTYPED }
    return "self" unless first

    at = CallGap.range(first)
    context = first["context"] || {}
    where = [context["class_name"], context["method_name"]].compact.join("#")
    text = place.text ? CallGap::Locals.slice(place.text, at) : "?"
    case first["node"]
    when "send", "csend" then from_call(place.lost[at], place, depth)
    when "lvar"
      return "local variable in #{where}" unless place.locals

      kind, from = place.locals.source(at)
      case kind
      when :call then from_call(place.lost[from], place, depth)
      when :block then "block parameter of #{from_call(place.lost[from], place, depth)}"
      when :parameter then "parameter #{text} of #{where}"
      else "local variable in #{where}"
      end
    when "ivar" then "instance variable #{text} of #{context["class_name"]}"
    when "const" then "constant #{text}"
    when "begin"
      # A value in parentheses is the call inside them, which starts one
      # column after the opening one and ends one before the closing one.
      # Without this, a refusal whose receiver is `(a + b) / c` was
      # counted as an expression with no typed source, and hid the
      # parameter that lost the type.
      inner = place.lost[[at[0], at[1] + 1, at[2], at[3] - 1]]
      inner ? from_call(inner, place, depth) : "begin"
    else first["node"].to_s
    end
  end

  # The declaration a call reached, or what it was called on, when the call
  # itself typed its receiver and gave untyped back.
  def self.from_call(call, place, depth)
    return "a call" unless call
    return lost_at(call, place, depth + 1) if call["kind"] == CallGap::UNTYPED && depth < 20

    call["method_decls"]&.first || "#{call["receiver_type"]}##{call["method_name"]}"
  end

  # A declaration that gave untyped back, with whose code it is: the app's
  # (a class or module its files define a method in) or a library's.
  def self.returning(declaration, owners)
    "#{owners.include?(declaration[/\A[^#.]+/]) ? "app" : "library"} method #{declaration} returns untyped"
  end

  def self.run(run_folder, output, tydy:, workers: Etc.nprocessors)
    root = File.expand_path("checked", run_folder)
    abort "#{root} is not there: give the folder that targets/run.sh wrote" unless File.directory?(root)
    FileUtils.mkdir_p("#{output}/refs")
    calls = File.expand_path("calls.json", output)
    unless File.exist?(calls)
      # scarp exits 1 when it finds a diagnostic, so only a missing file is a failure.
      out, = Open3.capture2e("scarp", "check", "--format=json", "--calls", "--output=#{calls}", chdir: root)
      abort "scarp check failed in #{root}:\n#{out.lines.last(10).join}" unless File.exist?(calls)
    end
    templates = compiled_templates(run_folder)
    methods = defs(root)
    File.write("#{output}/methods.json", JSON.pretty_generate(methods.map(&:to_h)))
    started = Time.now
    asked = methods.each_with_index.reject { |_, index| File.exist?(refs_file(output, index)) }
    split(asked, output, root:, calls:, tydy:, workers:, templates:) unless asked.empty?
    File.write("#{output}/time.txt", "#{methods.size} methods in #{(Time.now - started).round} seconds\n")
  end

  # The folder `sigfactory checked` or, in the templates setting,
  # `sigfactory templates` wrote, nil when it holds no manifest.

  def self.compiled_templates(run_folder)
    folder = File.join(run_folder, "compiled")
    File.file?(File.join(folder, "templates.json")) ? folder : nil
  end

  def self.refs_file(output, index) = format("%s/refs/%05d.jsonl", output, index)

  # One process for every method still took six minutes on the largest
  # target, on one of the runner's processors. So the methods are dealt out
  # by index, every Nth to the same worker, and each worker writes into a
  # folder of its own. merge then moves the answers into refs/, so refs/
  # is the same as one process writes.
  def self.split(asked, output, root:, calls:, tydy:, workers:, templates: nil)
    workers = workers.clamp(1, asked.size)
    folders = Array.new(workers) { "#{output}/workers/#{_1}" }
    threads = folders.each_with_index.map do |folder, worker|
      share = asked.select.with_index { |_, place| place % workers == worker }
      FileUtils.mkdir_p("#{folder}/refs")
      Thread.new { ask(share, folder, root:, calls:, tydy:, templates:) }
    end
    failures = threads.filter_map do |thread|
      thread.value
      nil
    rescue StandardError => e
      e.message
    end
    abort failures.join("\n") unless failures.empty?
    merge(folders, output, asked.map(&:last))
    FileUtils.rm_r("#{output}/workers")
  end

  # Moves each worker's answers into refs/, and stops when an index asked
  # has no answer, or has one in two folders, or a folder holds one that
  # was not asked: each would make the counts of a run wrong without a
  # sign.
  def self.merge(folders, output, indexes)
    found = folders.flat_map { |folder| Dir.glob("#{folder}/refs/*.jsonl").map { [Integer(File.basename(_1, ".jsonl"), 10), _1] } }
    by_index = found.group_by(&:first)
    twice = by_index.select { _2.size > 1 }.keys.sort
    raise "the index #{twice.join(', ')} was answered by two workers" unless twice.empty?
    missing = indexes - by_index.keys
    raise "no worker answered the index #{missing.sort.join(', ')}" unless missing.empty?
    extra = by_index.keys - indexes
    raise "a worker answered the index #{extra.sort.join(', ')}, which was not asked" unless extra.empty?

    FileUtils.mkdir_p("#{output}/refs")
    indexes.each { FileUtils.mv(by_index.fetch(_1).first.last, refs_file(output, _1)) }
  end

  # One tydy process answers every method: a process a method read the
  # calls, the RBS, and the sources again each time, which took 25 of the
  # 40 minutes of a run on the largest target. Each answer is kept in the
  # form one `tydy refs METHOD` gave: a head line, then what it printed.
  def self.ask(asked, output, root:, calls:, tydy:, templates: nil)
    list = "#{output}/asked.txt"
    File.write(list, asked.map { _1.first.target + "\n" }.join)
    command = ["bundle", "exec", "ruby", "-I#{tydy}/lib", "#{tydy}/exe/tydy", "refs", "--each", list, "--root", root, "--calls", calls]
    command += ["--templates", templates] if templates
    pending = asked.dup
    err = +""
    status = Open3.popen3({ "BUNDLE_GEMFILE" => "#{tydy}/Gemfile" }, *command) do |stdin, stdout, stderr, wait|
      stdin.close
      reader = Thread.new { stderr.read }
      stdout.each_line do |line|
        record = JSON.parse(line)
        method, index = pending.shift
        raise "tydy answered #{record["method"]} where #{method&.target} was asked" unless method && record["method"] == method.target

        error = record["error"] ? "tydy: #{record["error"]}\n" : ""
        lines = record["lines"].map { JSON.generate(_1) + "\n" }.join
        File.write(refs_file(output, index), JSON.generate(method: method.to_h, exit: record["exit"], err: error[0, 2000]) + "\n" + lines)
      end
      err = reader.value
      wait.value
    end
    raise "tydy refs --each stopped before #{pending.size} methods (exit #{status.exitstatus}):\n#{err.lines.last(10).join}" unless pending.empty?
  end

  # The answers read back: each method's result line, blockers, and
  # assumptions.
  def self.answers(output)
    Dir.glob("#{output}/refs/*.jsonl").sort.map do |file|
      head, *lines = File.readlines(file)
      rows = lines.filter_map { JSON.parse(_1) rescue nil }
      { method: JSON.parse(head), result: rows.find { _1["result"] }&.fetch("result"),
        blockers: rows.filter_map { _1["blocker"] }, assumptions: rows.filter_map { _1["assumption"] } }
    end
  end

  RUN_TIME = "names a method at run time"

  # What one call of tydy said, with each blocker named: an untyped
  # receiver by the place its type was lost, any other blocker by its
  # reason without the names.
  Answer = Data.define(:target, :renamable, :blockers, :assumptions, :causes)

  def self.read_answers(run_folder, output)
    root = File.expand_path("checked", run_folder)
    document = JSON.parse(File.read("#{output}/calls.json", encoding: "UTF-8")).fetch("files").to_h { [_1.fetch("path"), _1] }
    places = places(document, root).merge(compiled_places(run_folder))
    owners = (UNDER + ["test"]).flat_map { Dir.glob("#{_1}/**/*.rb", base: root) }.flat_map do |path|
      visitor = Defs.new(path)
      Prism.parse(File.read(File.join(root, path))).value.accept(visitor)
      visitor.found.map { _1.target[/\A[^#.]+/] }
    end.to_set
    answers(output).map do |answer|
      target = answer.dig(:method, "method", "target")
      next Answer.new(target:, renamable: nil, blockers: [], assumptions: [], causes: {}) unless answer[:result]

      name = target[/[#.](.+)\z/, 1]
      causes = answer[:blockers].to_h do |row|
        next [row, shape(row["reason"])] unless row["reason"].start_with?("the receiver is untyped")

        place = places[row["path"]]
        call = place&.lost&.values&.find { _1.dig("start", "line") == row["line"] && _1["method_name"].delete_suffix("=") == name.delete_suffix("=") && _1["kind"] == CallGap::UNTYPED }
        root_name = call ? lost_at(call, place) : "(call not found)"
        [row, root_name.start_with?("::") ? returning(root_name, owners) : root_name]
      end
      Answer.new(target:, renamable: answer[:result]["complete"], blockers: answer[:blockers], assumptions: answer[:assumptions], causes:)
    end
  end

  def self.kind_of(source) = source[/\A(app method|library method|instance variable|parameter|block parameter|constant|local variable|self)/] || "other"

  # A later fixed name takes the whole method out of the free count.
  # Within the first kind of refusal keep the order in tydy's answer.
  def self.free_refusals(refused, counts)
    groups = {}
    places = {}
    refused.each do |answer|
      next if Refusals.fixed?(answer)

      # One example cannot show whether fixing a source clears every blocker.
      places[answer.target] = answer.blockers.map do |place|
        [place["path"], place["line"], place["reason"], answer.causes.fetch(place), place["fix"]]
      end
      row = answer.blockers.min_by { Refusals::ORDER.index(Refusals.kind(_1.fetch("reason"))) }
      kind = row ? Refusals.kind(row.fetch("reason")) : "other"
      source = row ? answer.causes.fetch(row) : "no reason given"
      cause = case kind
              when "unchecked" then File.dirname(row.fetch("path")).split("/").first(2).join("/")
              when "no_type"
                if source.start_with?("the type checker could not resolve")
                  "unresolved call"
                elsif kind_of(source) == "library method"
                  source
                else
                  kind_of(source)
                end
              else source
              end
      group = groups[[kind, cause]] ||= { "kind" => kind, "cause" => cause, "methods" => 0, "examples" => [] }
      group["methods"] += 1
      if group["examples"].size < 3
        group["examples"] << { "method" => answer.target, "path" => row&.fetch("path", nil),
                               "line" => row&.fetch("line", nil), "source" => source }
      end
    end
    failed = counts.fetch("tydy_failed")
    total = groups.values.sum { _1.fetch("methods") }
    unless total + failed + counts.fetch("fixed_names") + counts.fetch("free_renamable") == counts.fetch("asked")
      raise "the free refusals do not add up to the methods asked about"
    end
    { "places" => places, "tydy_failed" => failed, "groups" => groups.values.sort_by { [-_1["methods"], _1["kind"], _1["cause"]] } }
  end

  def self.table(lines, head, rows)

    lines << "| #{head.join(" | ")} |" << "| --- |#{" ---: |" * (head.size - 1)}"
    rows.each { lines << "| #{_1.map { |cell| cell.to_s.gsub("|", "\\|") }.join(" | ")} |" }
  end

  def self.summary(run_folder, output, top:)
    answers = read_answers(run_folder, output)
    done = answers.reject { _1.renamable.nil? }
    renamable = done.select(&:renamable)
    refused = done.reject(&:renamable)
    run_time = done.count { |answer| answer.assumptions.any? { _1["reason"].end_with?(RUN_TIME) } }
    counts = { "asked" => answers.size,
               "renamable" => renamable.count { |answer| answer.assumptions.all? { _1["reason"].end_with?(RUN_TIME) } },
               "renamable_with_other_assumptions" => renamable.count { |answer| answer.assumptions.any? { !_1["reason"].end_with?(RUN_TIME) } },
               "refused" => refused.size, "tydy_failed" => answers.size - done.size }
    counts.merge!(Refusals.count(refused, renamable))
    # Only job artifacts may carry the examples, not the published summary.
    File.write("#{output}/free_refusals.json", JSON.pretty_generate(free_refusals(refused, counts)) + "\n")
    if (folder = compiled_templates(run_folder))
      index = JSON.parse(File.read(File.join(folder, "templates.json")))
      files = JSON.parse(File.read(File.join(folder, "calls.json"))).fetch("files")
      compiled = index.fetch("templates").filter_map { _1["compiled"] }
      counts["compiled_templates"] = compiled.size
      counts["checked_templates"] = files.count { compiled.include?(_1["path"]) && _1["status"] == "typed" }
      counts["noted_files"] = Array(index["noted"]).size
    end
    # The comparison needs examples of an interface replacing an untyped
    # receiver. Keep locations in the job artifact, out of the public table.
    File.open("#{output}/blockers.jsonl", "w") do |file|
      refused.each do |answer|
        answer.blockers.each do |row|
          next unless row["reason"].start_with?("the receiver is untyped", "the call goes through the interface")
          file.puts JSON.generate([answer.target, row["path"], row["line"], row["reason"]])
        end
      end
    end
    # Every method's verdict, so two runs compare method by method, and the
    # template lines that spell a renamable method's name, so a person can
    # read whether a rename that a template does not block is right. Both
    # stay in the job artifact, out of the public table.
    File.open("#{output}/verdicts.jsonl", "w") do |file|
      done.each { file.puts JSON.generate([_1.target, _1.renamable, _1.blockers.map { |row| shape(row["reason"]) }.uniq.sort]) }
    end
    root = File.expand_path("checked", run_folder)
    views = Dir.glob("app/views/**/*", base: root).select { File.file?(File.join(root, _1)) && !_1.end_with?(".rb") }
    texts = views.to_h { [_1, File.read(File.join(root, _1), encoding: "UTF-8").scrub.lines] }
    File.open("#{output}/template_spellings.jsonl", "w") do |file|
      renamable.each do |answer|
        bare = answer.target[/[#.](.+)\z/, 1].to_s.delete_suffix("=")
        word = /(?<![\w@$])#{Regexp.escape(bare)}(?![\w])/
        texts.each do |path, list|
          list.each_with_index { |text, i| file.puts JSON.generate([answer.target, path, i + 1, text.strip[0, 200]]) if text.match?(word) }
        end
      end
    end
    lines = ["# tydy refs on #{File.basename(run_folder)}", ""]
    table(lines, %w[verdict methods], [
      ["asked", counts["asked"]],
      ["renamable, with no assumption but a name made at run time", counts["renamable"]],
      ["renamable, with other assumptions", counts["renamable_with_other_assumptions"]],
      ["refused", counts["refused"]],
      ["tydy failed", counts["tydy_failed"]]
    ])
    made = done.flat_map { |answer| answer.assumptions.select { _1["reason"].end_with?(RUN_TIME) } }.map { "#{_1["path"]}:#{_1["line"]}" }.uniq
    lines += ["", "A name made at run time is assumed for #{run_time} of #{done.size} methods, from #{made.size} places: #{made.first(5).join(", ")}.",
              "No method is renamable with no assumption at all while one of those places stands.", ""]

    lines += ["## Why the refused methods are refused, top #{top}", ""]
    kinds = Hash.new { |h, k| h[k] = [] }
    refused.each do |answer|
      answer.blockers.group_by { shape(_1["reason"]) }.each { |kind, rows| kinds[kind] << [answer.target, rows.first] }
    end
    refused_by_reason = kinds.sort_by { |kind, rows| [-rows.size, kind] }.to_h { [_1, _2.size] }
    table(lines, ["reason", "refused methods", "one place"], kinds.sort_by { |kind, rows| [-rows.size, kind] }.first(top).map do |kind, rows|
      target, row = rows.first
      [kind, rows.size, "#{target}: #{row["path"].to_s.empty? ? "(the RBS)" : "#{row["path"].sub(%r{\A.*/gems/}, "gems/")}:#{row["line"]}"}"]
    end)

    lines += ["", "## Where an untyped receiver lost its type, top #{top}", "",
              "Unlocks counts the refused methods whose blockers all come from that one source, so a type there alone makes them renamable.", ""]
    sources = Hash.new { |h, k| h[k] = { blocks: Set.new, unlocks: 0, sites: 0 } }
    refused.each do |answer|
      untyped = answer.causes.select { |row, _| row["reason"].start_with?("the receiver is untyped") }
      untyped.each { |_, source| sources[source][:blocks] << answer.target; sources[source][:sites] += 1 }
      alone = answer.causes.values.uniq
      sources[alone.first][:unlocks] += 1 if alone.size == 1 && untyped.any?
    end
    counts["sources"] = sources.sort_by { |source, row| [-row[:unlocks], -row[:blocks].size, source] }.first(top).to_h do |source, row|
      [source, { "unlocks" => row[:unlocks], "blocks" => row[:blocks].size, "sites" => row[:sites] }]
    end
    table(lines, ["source", "unlocks", "methods it blocks", "call sites"],
          counts["sources"].map { |source, row| [source, *row.values] })
    lines += ["", "All sources: #{sources.size}, blocking #{sources.values.map { _1[:blocks] }.reduce(Set.new, :|).size} methods.", "",
              "## The same sources by kind", ""]
    kinds = Hash.new { |h, k| h[k] = { blocks: Set.new, unlocks: 0 } }
    refused.each do |answer|
      causes = answer.causes.map { |row, cause| row["reason"].start_with?("the receiver is untyped") ? kind_of(cause) : "other blocker" }.uniq
      causes.each { kinds[_1][:blocks] << answer.target unless _1 == "other blocker" }
      kinds[causes.first][:unlocks] += 1 if causes.size == 1 && causes.first != "other blocker"
    end
    table(lines, ["kind", "unlocks", "methods it blocks"], kinds.except("other blocker").sort_by { |kind, row| [-row[:unlocks], -row[:blocks].size, kind] }.map { [_1, _2[:unlocks], _2[:blocks].size] })
    File.write("#{output}/summary.md", lines.join("\n") + "\n")
    # The same verdicts for a program to read, such as the scheduled job.
    File.write("#{output}/summary.json", JSON.pretty_generate(counts.merge("refused_by_reason" => refused_by_reason)) + "\n")
    puts lines
  end
end

if $PROGRAM_NAME == __FILE__
  options = { top: 10 }
  OptionParser.new do |o|
    o.on("--tydy DIR") { options[:tydy] = File.expand_path(_1) }
    o.on("--top N", Integer) { options[:top] = _1 }
    o.on("--summary-only") { options[:summary_only] = true }
    o.on("--workers N", Integer) { options[:workers] = _1 }
  end.parse!
  abort "usage: renamable.rb <run folder> <output folder> --tydy DIR [--top N] [--workers N]" unless ARGV.size == 2 && options[:tydy]
  run_folder, output = ARGV
  Renamable.run(run_folder, output, tydy: options[:tydy], **options.slice(:workers)) unless options[:summary_only]
  Renamable.summary(run_folder, output, top: options[:top])
end
