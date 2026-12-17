# frozen_string_literal: true

# Counts what the checker's own result types would change on what the gem
# writes for an app, before anyone builds it into the gem. The gem writes
# every method of the app's own classes with an untyped result. Here the
# checker is asked what type it gave each body, that type is written as
# the method's result, and the question is asked again until nothing
# changes; the same for each instance variable, from the values the code
# assigns to it.
#
#   ruby verification/targets/own_results.rb <app> <output folder>
#
# The app is a copy where `sigfactory init` (or `sigfactory rbs`) ran, in
# a bundle that holds sigfactory and scarp; the script runs both through
# `bundle exec` there, and scarp must be on PATH. It never changes the
# app: it works in <output folder>/app, a copy.
#
# How the checker is asked: a copy of the signatures declares each untyped
# result, and each undeclared instance variable, as a class of its own
# (PROBE). The checker then refuses each body, return, and assignment,
# and the refusal names the type it gave. A type found that way is written
# as a signature of the app's own (sig/own_results/), which the gem reads
# before its skeletons, so `sigfactory rbs` leaves those methods out of
# the skeletons and `sigfactory check` reads them.
require "fileutils"
require "json"
require "open3"
require "prism"
require "rbs"
require "set"
require "tmpdir"
require_relative "renamable"
require_relative "rescue_exits"
require_relative "../metrics/untyped_roots"

module OwnResults
  PROBE = "::SigfactoryProbe"
  ROUNDS = 12
  # A type that names these alone says nothing a caller can use, or names
  # the probe itself.
  BAD = /SigfactoryProbe|\b(self|instance|class|top|void)\b|\A\s*\z|\Auntyped\z|\Abot\z/

  # What the text says of each def: how many returns it holds, whether its
  # body ends in one, and the place of its last statement.
  Def = Struct.new(:returns, :ends_in_return, :path, :last, :last_node)

  # The defs, the instance variable writes, and the class or module each
  # name is, of the app's Ruby files.
  class Source
    attr_reader :tails, :rescues, :defs, :writes, :in_initialize, :kinds, :writers

    def initialize(root)
      @string_writes = Set.new
      @defs = {}
      @rescues = {}
      @tails = {}
      @writes = Hash.new(0)
      @in_initialize = {}
      @kinds = {}
      @writers = Hash.new { |h, k| h[k] = Set.new }
      Dir.glob("{app,lib,test}/**/*.rb", base: root).sort.each do |path|
        walk(Prism.parse(File.read(File.join(root, path))).value, path, [], false, nil)
      end
    end

    def string_write?(key) = @string_writes.include?(key)

    private

    # On normal completion an indexed assignment returns its right hand
    # side. An explicit call of the writer returns the method's result.
    def string_write_tail?(node)
      return false unless node.body.is_a?(Prism::StatementsNode)

      tail = node.body.body.last
      tail.is_a?(Prism::CallNode) && tail.name == :[]= && tail.attribute_write? &&
        !tail.call_operator_loc && tail.arguments&.arguments&.last.is_a?(Prism::StringNode)
    end

    def walk(node, path, nesting, singleton, definition)
      case node
      when Prism::ClassNode, Prism::ModuleNode
        nesting += [node.constant_path.slice.delete_prefix("::")]
        @kinds["::#{nesting.join("::")}"] = node.is_a?(Prism::ClassNode) ? :class : :module
        node.compact_child_nodes.each { walk(_1, path, nesting, false, nil) }
      when Prism::SingletonClassNode then node.compact_child_nodes.each { walk(_1, path, nesting, true, nil) }
      when Prism::DefNode
        return if nesting.empty?

        single = singleton || !node.receiver.nil?
        key = "::#{nesting.join("::")}#{single ? "." : "#"}#{node.name}"
        @defs[key] = @defs.key?(key) ? :twice : describe(node, path)
        if ENV["SIGFACTORY_INDEX_WRITE_VALUE"] == "1" && string_write_tail?(node)
          @string_writes << key
        end
        if ENV["SIGFACTORY_RESCUE_CALLERS"] == "1" && node.body.is_a?(Prism::StatementsNode)
          tail = node.body.body.last
          @tails[key] = tail if tail.is_a?(Prism::CallNode) && !tail.block && !tail.safe_navigation? && !tail.attribute_write?
        end
        @rescues[key] = node.body if node.body.is_a?(Prism::BeginNode) && node.body.rescue_clause
        node.compact_child_nodes.each { walk(_1, path, nesting, single, node) }
      when Prism::InstanceVariableWriteNode, Prism::InstanceVariableOrWriteNode, Prism::InstanceVariableOperatorWriteNode,
           Prism::InstanceVariableAndWriteNode, Prism::InstanceVariableTargetNode
        unless nesting.empty?
          key = ["::#{nesting.join("::")}", singleton || definition.nil? ? :class_level : :instance, node.name.to_s]
          @writes[key] += 1
          @writers[key] << definition.name.to_s if definition
          @in_initialize[key] = true if definition&.name == :initialize && !singleton
        end
        node.compact_child_nodes.each { walk(_1, path, nesting, singleton, definition) }
      else node.compact_child_nodes.each { walk(_1, path, nesting, singleton, definition) }
      end
    end

    def describe(node, path)
      count = 0
      look = lambda do |child|
        next if child.is_a?(Prism::DefNode) || child.is_a?(Prism::LambdaNode)

        count += 1 if child.is_a?(Prism::ReturnNode)
        child.compact_child_nodes.each(&look)
      end
      look.call(node.body) if node.body
      last = node.body.is_a?(Prism::StatementsNode) ? node.body.body.last : nil
      Def.new(count, last.is_a?(Prism::ReturnNode), path, last && [last.location.start_line, last.location.start_character_column], last&.type)
    end
  end

  # The skeleton lines of sig/sigfactory: for each method, its file, its
  # line, and whether an overload follows; for each owner, the header.
  Line = Data.define(:file, :index, :text, :overloaded)

  def self.skeleton(root)
    methods = {}
    headers = {}
    Dir.glob("sig/sigfactory/**/*.rbs", base: root).sort.each do |file|
      owner = nil
      lines = File.readlines(File.join(root, file))
      lines.each_with_index do |line, index|
        if (found = line.match(/\A(class|module) (::[\w:]+)/))
          owner = found[2]
          headers[owner] ||= found[1]
        elsif line.start_with?("end")
          owner = nil
        elsif owner && (found = line.match(/\A  (?:private |public )?def (self\.)?([^:\s]+): /))
          key = "#{owner}#{found[1] ? "." : "#"}#{found[2]}"
          methods[key] ||= Line.new(file:, index:, text: line, overloaded: lines[index + 1].to_s.match?(/\A\s+\|/))
        end
      end
    end
    [methods, headers]
  end

  def self.union(types)
    parsed = types.map { RBS::Parser.parse_type(_1) }
    parsed = parsed.flat_map { _1.is_a?(RBS::Types::Union) ? _1.types : [_1] }.uniq(&:to_s)
    parsed.reject! { _1.is_a?(RBS::Types::Bases::Bottom) } if parsed.size > 1
    # A union with untyped in it is untyped.
    return "untyped" if parsed.any? { _1.is_a?(RBS::Types::Bases::Any) }
    type = parsed.size == 1 ? parsed.first : RBS::Types::Union.new(types: parsed, location: nil)
    # A result after `->` takes a union or an intersection only in parentheses.
    text = type.to_s
    type.is_a?(RBS::Types::Union) || type.is_a?(RBS::Types::Intersection) ? "(#{text})" : text
  end

  # Only a type that reads back as RBS can be written: the checker prints
  # some types, such as its logic types, in a form RBS has no word for.
  def self.writable?(type)
    return false if type.nil? || type.match?(BAD)

    RBS::Parser.parse_type(type)
    true
  rescue RBS::ParsingError
    false
  end

  def self.sh(dir, *command)
    out, status = Open3.capture2e({ "BUNDLE_GEMFILE" => nil }, *command, chdir: dir)
    [out, status.success?]
  end

  def self.scarp(dir, output, calls: false)
    out, = sh(dir, "scarp", "check", "--severity-level=hint", "--format=json", *(calls ? ["--calls"] : []), "--output=#{output}")
    raise "scarp check wrote nothing in #{dir}:\n#{out.lines.last(10).join}" unless File.exist?(output)

    document = JSON.parse(File.read(output, encoding: "UTF-8"))
    # A signature the checker refuses stops it on every file, and every
    # count after that would be zero.
    stopped = document["files"].select { _1["status"] == "no_data" }
    raise "the checker stopped on #{stopped.size} files in #{dir}; see #{output}" unless stopped.empty?

    document
  end

  def self.untyped_calls(document) = document["files"].sum { (_1["calls"] || []).count { |call| call["kind"] != "typed" } }

  # The headline also counts failed calls. Only an untyped receiver
  # has a chain to trace. Keep counts without the local report's examples.
  def self.untyped_roots(document, app)
    rows = UntypedRoots.roots(document, app)
    { nodes: rows.map { _1[:node] }.tally,
      sends: UntypedRoots.sends(rows, rows.size).transform_values { _1.fetch("count") } }
  end

  def self.check_lines(dir, output)
    out, = sh(dir, "bundle", "exec", "sigfactory", "check", "--no-baseline", "--json")
    File.write(output, out)
    out.lines.filter_map { JSON.parse(_1) rescue nil }
  end

  # A return in a block can leave the method before its last statement.
  # Also skip calls that can evaluate source in the method's binding.
  def self.early_exit?(node)
    pending = [node]
    until pending.empty?
      child = pending.pop
      return true if child.is_a?(Prism::ReturnNode)
      if child.is_a?(Prism::CallNode)
        return true if %i[eval binding instance_eval class_eval module_eval send __send__ public_send].include?(child.name)
      end
      pending.concat(child.compact_child_nodes)
    end
    false
  end

  # A probe can report self for an expression inside another scope.
  # Keep the receiver only for a direct method of the named class.
  def self.direct_self?(app, key, facts, path, diagnostic)
    return false unless facts && facts != :twice && facts.path == path &&
                        facts.last_node == :self_node && facts.returns.zero?

    context = diagnostic.fetch("context")
    owner = context["class_name"] or return false
    single = key.include?(".")
    return false unless context["self_type"] == (single ? "singleton(#{owner})" : owner)
    return false unless key == "#{owner}#{single ? "." : "#"}#{context["method_name"]}"

    tree = Prism.parse_file(File.join(app, path))
    return false unless tree.success?

    tree.value.statements.body.grep(Prism::ClassNode).any? do |klass|
      next false unless klass.constant_path.is_a?(Prism::ConstantReadNode) && "::#{klass.constant_path.name}" == owner

      next false unless klass.body.is_a?(Prism::StatementsNode)

      klass.body.body.grep(Prism::DefNode).any? do |node|
        next false unless single ? node.receiver.is_a?(Prism::SelfNode) : node.receiver.nil?
        next false unless node.name.to_s == context["method_name"]
        next false unless diagnostic["start"].values_at("line", "column") ==
                          [node.name_loc.start_line, node.name_loc.start_character_column]
        next false unless node.body.is_a?(Prism::StatementsNode)

        last = node.body.body.last
        next false unless last.is_a?(Prism::SelfNode) &&
                          facts.last == [last.location.start_line, last.location.start_character_column]

        !early_exit?(node)
      end
    end
  end

  # One round: the probe copy, the checker's answers, and the types
  # written where every answer has one.
  def self.round(app, work, source, typed, ivars, number)
    methods, headers = skeleton(app)
    probe = "#{work}/probe"
    FileUtils.rm_rf(probe)
    FileUtils.cp_r(app, probe)
    edits = Hash.new { |h, k| h[k] = File.readlines(File.join(app, k)) }
    asked = {}
    source.defs.each do |key, facts|
      next if facts == :twice || typed.key?(key)

      line = methods[key] or next
      name = key[/[#.]([^#.]+)\z/, 1]
      next if name == "initialize" || name.end_with?("=") || line.overloaded || !line.text.end_with?(" -> untyped\n")

      edits[line.file][line.index] = line.text.sub(/ -> untyped\n\z/, " -> #{PROBE}\n")
      asked[key] = line
    end
    edits.each { |file, lines| File.write(File.join(probe, file), lines.join) }
    asked_ivars = source.writes.keys.select do |(owner, level, name)|
      level == :instance && source.kinds[owner] == :class && headers[owner] == "class" && !ivars.key?([owner, name])
    end
    probe_ivars = asked_ivars.group_by(&:first).map { |owner, rows| "class #{owner}\n#{rows.map { "  #{_1[2]}: #{PROBE}\n" }.join}end\n" }
    FileUtils.mkdir_p("#{probe}/sig/own_results")
    File.write("#{probe}/sig/own_results/_probe.rbs", "class #{PROBE}\nend\n#{probe_ivars.join}")
    started = Time.now
    document = scarp(probe, "#{work}/probe-#{number}.json")
    seconds = Time.now - started
    body = {}
    receivers = Hash.new { |h, k| h[k] = [] }
    returns = Hash.new { |h, k| h[k] = [] }
    assigned = Hash.new { |h, k| h[k] = [] }
    wider = Hash.new { |h, k| h[k] = [] }
    wider_ivars = Hash.new { |h, k| h[k] = [] }
    document["files"].each do |file|
      text = nil
      file["diagnostics"].each do |diagnostic|
        context = diagnostic["context"] or next
        self_type = context["self_type"].to_s
        key = self_type.start_with?("singleton(") ? "#{self_type[10..-2]}.#{context["method_name"]}" : "#{context["class_name"]}##{context["method_name"]}"
        header = diagnostic["header"].to_s
        # A type written in an earlier round that a later round's types
        # no longer cover: the value found is added to it.
        if typed.key?(key) && (found = header.match(/type `(.*)` because declared as type `(.*)`/)) && found[2] != PROBE
          wider[key] << found[1]
          next
        end
        if diagnostic["code"] == "Ruby::IncompatibleAssignment" && (found = header.match(/value of type `(.*)` to .* of type `(.*)`/)) && found[2] != PROBE
          text ||= File.read(File.join(app, file["path"])).lines
          name = text[diagnostic["start"]["line"] - 1].to_s.byteslice(diagnostic["start"]["column"]..).to_s[/\A@\w+/]
          wider_ivars[[context["class_name"], name]] << found[1] if name && ivars.key?([context["class_name"], name])
        end
        case diagnostic["code"]
        when "Ruby::MethodBodyTypeMismatch"
          (found = diagnostic["header"].to_s.match(/have type `(.*)` because declared as type `#{PROBE}`/)) or next
          body[key] = found[1]
          if ENV["SIGFACTORY_SELF_RESULTS"] == "1" && asked.key?(key)
            receivers[key] << (found[1] == "self" && direct_self?(app, key, source.defs[key], file["path"], diagnostic))
          end
        when "Ruby::ReturnTypeMismatch"
          (found = diagnostic["header"].to_s.match(/value of type `(.*)` because declared as type `#{PROBE}`/)) && returns[key] << found[1]
        when "Ruby::IncompatibleAssignment"
          found = diagnostic["header"].to_s.match(/value of type `(.*)` to (?:a variable|an expression|a constant|an? \w+) of type `#{PROBE}`/) or next
          text ||= File.read(File.join(app, file["path"])).lines
          name = text[diagnostic["start"]["line"] - 1].to_s.byteslice(diagnostic["start"]["column"]..).to_s[/\A@\w+/] or next
          assigned[[context["class_name"], name]] << found[1]
        end
      end
    end
    wrote = 0
    asked.each do |key, line|
      facts = source.defs[key]
      if receivers[key] == [true] && returns[key].empty?
        typed[key] = [line.text.sub(/ -> untyped\n\z/, ""), "self"]
        wrote += 1
        next
      end
      if !body.key?(key) && source.string_write?(key)
        files = document.fetch("files").select { _1["path"] == facts.path }
        body[key] = "::String" if files.one? && files.first["status"] == "typed"
      end
      types = returns[key] + (facts.ends_in_return ? [] : [body[key]])
      next if types.any?(&:nil?) || returns[key].size != facts.returns || types.empty? || !types.all? { writable?(_1) }

      typed[key] = [line.text.sub(/ -> untyped\n\z/, ""), union(types)]
      wrote += 1
    end
    asked_ivars.each do |(owner, _, name)|
      key = [owner, :instance, name]
      types = assigned[[owner, name]]
      next if types.size != source.writes[key] || !types.all? { writable?(_1) }

      types += ["nil"] unless source.in_initialize[key]
      ivars[[owner, name]] = union(types)
      wrote += 1
    end
    # A type that cannot hold what a later round found goes back to
    # untyped, as the gem wrote it, rather than stay close.
    wider.each do |key, types|
      old = typed[key][1]
      if types.all? { writable?(_1) } && union([old, *types]) != "untyped"
        typed[key] = [typed[key][0], union([old, *types])]
      else
        typed.delete(key)
      end
      wrote += 1
    end
    wider_ivars.each do |key, types|
      types.all? { writable?(_1) } && union([ivars[key], *types]) != "untyped" ? ivars[key] = union([ivars[key], *types]) : ivars.delete(key)
      wrote += 1
    end
    write_own(app, source.kinds, headers, typed, ivars)
    out, ok = sh(app, "bundle", "exec", "sigfactory", "rbs")
    raise "sigfactory rbs failed: #{out}" unless ok
    FileUtils.rm_rf(probe)
    [wrote, seconds, asked.size, asked_ivars.size]
  end

  # The types found, as the app's own signature files: one reopened class
  # or module per owner, with each method's line as the skeleton wrote it
  # and its result replaced.
  def self.write_own(app, kinds, headers, typed, ivars)
    owners = (typed.keys.map { _1[/\A[^#.]+/] } + ivars.keys.map(&:first)).uniq.sort
    text = owners.map do |owner|
      kind = kinds[owner]&.to_s || headers[owner] || "class"
      members = ivars.select { |(o, _), _| o == owner }.map { |(_, name), type| "  #{name}: #{type}\n" }
      members += typed.select { |key, _| key[/\A[^#.]+/] == owner }.map { "#{_2[0]} -> #{_2[1]}\n" }
      "#{kind} #{owner}\n#{members.join}end\n"
    end
    FileUtils.mkdir_p("#{app}/sig/own_results")
    File.write("#{app}/sig/own_results/results.rbs", text.join)
  end

  # Try these signatures only after the marker rounds have settled. If
  # checking the result changes an exit or a diagnostic, keep the old set.
  def self.rescued(app, work, source, typed, ivars, document)
    methods, headers = skeleton(app)
    reader = RescueExits.new(app, document)
    proofs = {}
    extra = {}
    source.rescues.each do |key, body|
      facts = source.defs.fetch(key)
      next if facts == :twice || typed.key?(key) || key.end_with?("#initialize", "=")

      line = methods[key]
      next unless line && !line.overloaded && line.text.end_with?(" -> untyped\n")

      proof = reader.proof(facts.path, body) or next
      proofs[key] = proof
      extra[key] = [line.text.delete_suffix(" -> untyped\n"), proof.last]
    end
    return document if extra.empty?

    refresh = lambda do |results|
      write_own(app, source.kinds, headers, results, ivars)
      out, ok = sh(app, "bundle", "exec", "sigfactory", "rbs")
      raise "sigfactory rbs failed: #{out}" unless ok
    end
    refresh.call(typed.merge(extra))
    output = "#{work}/calls-rescued.json"
    trial = scarp(app, output, calls: true)
    again = RescueExits.new(app, trial)
    stable = proofs.all? { |key, value| again.proof(source.defs.fetch(key).path, source.rescues.fetch(key)) == value }
    if stable && reader.diagnostics == again.diagnostics
      if ENV["SIGFACTORY_RESCUE_CALLERS"] == "1"
        require_relative "rescue_callers"
        results = typed.merge(extra)
        begin
          verified = Dir.mktmpdir("callers", work) do |dir|
            RescueCallers.settle(app, dir, source, results, ivars.dup, proofs, trial, output)
          end
        ensure
          refresh.call(typed.merge(extra)) unless verified
          warn "Rescue caller changes were discarded." unless verified
        end
        if verified
          warn "rescue_callers accepted=#{results.size - typed.size - extra.size}"
          extra = results
          trial = verified
        end
      end
      typed.merge!(extra)
      FileUtils.mv(output, "#{work}/calls-after.json")
      trial
    else
      refresh.call(typed)
      FileUtils.rm_f(output)
      document
    end
  end

  def self.observations(converged, env = ENV)
    passes = {}
    %i[self_results isolated_results rescue_exits forward_results].each do |name|
      value = env["SIGFACTORY_#{name.upcase}"]
      enabled = value == "1" || (name == :rescue_exits && value == "true")
      status = if !enabled
                 "disabled"
               elsif !converged && %i[isolated_results rescue_exits].include?(name)
                 "not_converged"
               else
                 "ran"
               end
      passes[name] = { enabled:, status: }
    end
    passes
  end

  # Settle parameters last. A new run starts from the untouched app, so
  # no accepted input survives a new caller by way of a previous header.
  def self.combine_parameters(original, work, before, lines)
    require_relative "forwarded_results"
    base = "#{work}/app"
    report = "#{work}/combined-parameters.json"
    File.write(report, JSON.generate(status: "missing"))
    Dir.mktmpdir("parameters", work) do |dir|
      first = "#{dir}/first"
      candidate = "#{dir}/app"
      FileUtils.cp_r(base, candidate)
      script = File.expand_path("combined_parameters.rb", __dir__)
      out, ok = sh(candidate, "bundle", "exec", "ruby", script, File.expand_path(original), "#{dir}/decisions.json", first)
      raise "parameter inference failed: #{out}" unless ok

      result = JSON.parse(File.read("#{dir}/decisions.json"))
      if result["status"] == "confirmed"
        # A later round must keep the calls that the first valid round
        # typed, including repeated calls at a single site.
        choices = []
        if result.fetch("rounds").size > 1
          count = result["rounds"].first
          choices << [first, result.merge("parameters" => result.fetch("parameters").take(count), "rounds" => [count])]
        end
        choices << [candidate, result]
        best = nil
        choices.each_with_index do |(app, decision), index|
          output = "#{dir}/calls-#{index}.json"
          check = "#{dir}/check-#{index}.jsonl"
          document = scarp(app, output, calls: true)
          checked = check_lines(app, check)
          diagnostics = ->(doc) { doc.fetch("files").map { _1.values_at("path", "status", "unchecked", "diagnostics") } }
          next unless diagnostics.call(document) == diagnostics.call(before) && lines == checked
          next unless ForwardedResults.improves?(best ? best.first : before, document)

          best = [document, decision, app, output, check]
        end
        if best
          document, decision, app, output, check = best
          decision["later_round"] = "not_improved_or_diagnostics_changed" if app == first
          FileUtils.mv("#{base}/sig", "#{dir}/old")
          FileUtils.mv("#{app}/sig", "#{base}/sig")
          # Frozen checks must see the claims of the regenerated headers.
          FileUtils.mv("#{app}/.sigfactory/facts.json", "#{base}/.sigfactory/facts.json")
          FileUtils.mv(output, "#{work}/calls-after.json")
          FileUtils.mv(check, "#{work}/check-after.jsonl")
          File.write(report, JSON.pretty_generate(decision))
          return [document, decision]
        end
        result = { "status" => "not_improved_or_diagnostics_changed" }
      end
      File.write(report, JSON.pretty_generate(result))
      [before, result]
    end
  end

  def self.run(app, output)

    work = File.expand_path(output)
    FileUtils.mkdir_p(work)
    copy = "#{work}/app"
    FileUtils.rm_rf(copy)
    FileUtils.cp_r(app, copy)
    source = Source.new(copy)
    before = scarp(copy, "#{work}/calls-before.json", calls: true)
    before_calls = untyped_calls(before)
    roots = untyped_roots(before, copy)
    before_lines = check_lines(copy, "#{work}/check-before.jsonl")
    typed = {}
    ivars = {}
    rounds = []
    ROUNDS.times do |number|
      wrote, seconds, asked, asked_ivars = round(copy, work, source, typed, ivars, number + 1)
      rounds << { round: number + 1, wrote:, seconds: seconds.round(1), asked:, asked_ivars: }
      break if wrote.zero?
    end
    converged = rounds.last[:wrote].zero?
    passes = observations(converged)
    if passes[:self_results][:enabled]
      passes[:self_results][:accepted] = typed.count { |_, entry| entry.last == "self" }
    end
    if passes[:isolated_results][:status] == "ran"
      previous = typed.size
      require_relative "isolated_results"
      IsolatedResults.apply(copy, work, source, typed, ivars, rounds.size)
      passes[:isolated_results][:accepted] = typed.size - previous
    end
    after = scarp(copy, "#{work}/calls-after.json", calls: true)
    if passes[:rescue_exits][:status] == "ran"
      previous = typed.size
      after = rescued(copy, work, source, typed, ivars, after)
      passes[:rescue_exits][:accepted] = typed.size - previous
    end
    after_lines = check_lines(copy, "#{work}/check-after.jsonl")
    if passes[:forward_results][:enabled]
      require_relative "forwarded_results"
      forwarded = ForwardedResults.apply(copy, work, source, typed, after, after_lines)
      passes[:forward_results][:accepted] = if forwarded
                                             File.foreach("#{copy}/sig/own_results/results.rbs").count { _1.start_with?("  %a{forwards_to: ") }
                                           else
                                             0
                                           end
      if forwarded
        after = forwarded
        FileUtils.mv("#{work}/forwarded.json", "#{work}/calls-after.json")
      end
    end
    if converged && ENV["SIGFACTORY_COMBINED_PARAMETERS"] == "1"
      after, passes[:combined_parameters] = combine_parameters(app, work, after, after_lines)
    end
    after_calls = untyped_calls(after)
    File.write("#{work}/typed.json", JSON.pretty_generate(methods: typed.transform_values(&:last), ivars: ivars.transform_keys { _1.join(" ") }))
    checked = JSON.parse(File.read("#{work}/calls-after.json", encoding: "UTF-8")).fetch("files").to_set { _1.fetch("path") }
    summary = { converged:, passes:, rounds:, defs: source.defs.size, defs_in_checked_files: source.defs.count { |_, facts| facts != :twice && checked.include?(facts.path) }, methods_typed: typed.size,
                ivars: source.writes.keys.count { _1[1] == :instance }, ivars_typed: ivars.size,
                untyped_roots: roots, untyped_calls: [before_calls, after_calls], check_lines: [before_lines.size, after_lines.size] }
    File.write("#{work}/summary.json", JSON.pretty_generate(summary))
    puts JSON.pretty_generate(summary)
    Report.write(work, copy, source, typed, ivars)
  end

  # What the run changed, as a person reads it: the check lines that came
  # and went by kind, why a method's result stayed untyped, and how the
  # instance variables a controller may leave nil are read.
  module Report
    EXAMPLES = 5
    # A call that ends an action's path: what follows it does not run, or
    # its response is already chosen.
    EXITS = %i[render redirect_to redirect_back redirect_back_or_to head raise fail].to_set

    def self.lines(path) = File.readlines(path).filter_map { JSON.parse(_1) rescue nil }

    # A kind is the id and the sentence with the names and types left out.
    def self.kind(line)
      message = line["message"].to_s
      shape = message.gsub(/`[^`]*`/, "`_`").gsub(/\b[A-Z]\w*(::\w+)*#\w+[?!]?/, "_")
      # A nil in the first type the line names is most of why a line comes.
      nil_first = message[/`([^`]*)`/, 1].to_s.match?(/\bnil\b/)
      "#{line["id"]}: #{shape}#{" (the type holds nil)" if nil_first}"
    end

    def self.difference(before, after)
      key = ->(line) { [line["path"], line["id"], line["message"]] }
      counted = ->(lines) { lines.group_by(&key) }
      old = counted[before]
      new = counted[after]
      came = new.flat_map { |k, rows| rows.drop(old.fetch(k, []).size) }
      went = old.flat_map { |k, rows| rows.drop(new.fetch(k, []).size) }
      [came, went]
    end

    def self.by_kind(rows)
      rows.group_by { kind(_1) }.sort_by { [-_2.size, _1] }.map do |kind, group|
        { kind:, count: group.size, examples: group.first(EXAMPLES).map { "#{_1["path"]}:#{_1["line"]} #{_1["message"]}" } }
      end
    end

    # Why a method's result stayed untyped: the root of the call its body
    # ends in, as renamable.rb names the root of an untyped receiver, or
    # the node it ends in.
    def self.untyped_reasons(app, source, typed, calls)
      files = calls.fetch("files").to_h { [_1.fetch("path"), _1] }
      places = Renamable.places(files, app)
      reasons = source.defs.filter_map do |key, facts|
        next if facts == :twice || typed.key?(key) || key.end_with?("#initialize") || key.end_with?("=")
        next "the checker does not read the file" unless files.key?(facts.path)
        next "body is empty" unless facts.last

        line, column = facts.last
        sends = (files.dig(facts.path, "calls") || []).select { _1.dig("start", "line") == line && _1.dig("start", "column") == column }
        call = sends.max_by { [_1.dig("end", "line"), _1.dig("end", "column")] }
        next "body ends in #{facts.last_node.to_s.delete_suffix("_node").tr("_", " ")}" unless call

        root = if call["kind"] == CallGap::UNTYPED
                 Renamable.lost_at(call, places[facts.path])
               else
                 call["method_decls"]&.first || "#{call["receiver_type"]}##{call["method_name"]}"
               end
        root = Renamable.returning(root, source.kinds.keys.to_set) if root.start_with?("::")
        root.start_with?("app method", "library method") ? root : root.sub(/ (of|in) .*\z/, "")
      end
      reasons.tally.sort_by { [-_2, _1] }
    end

    Callback = Data.define(:methods, :only, :except)

    # The controllers: each one's superclass, before_action callbacks, and
    # defs with whether they are public, by the class name.
    class Controllers
      attr_reader :classes

      def initialize(root)
        @classes = {}
        Dir.glob("app/controllers/**/*.rb", base: root).sort.each do |path|
          walk(Prism.parse(File.read(File.join(root, path))).value, [], path)
        end
      end

      def callbacks(name)
        klass = @classes[name] or return []
        parent = @classes.keys.find { _1 == klass[:superclass] || _1.end_with?("::#{klass[:superclass]}") }
        (parent && parent != name ? callbacks(parent) : []) + klass[:callbacks]
      end

      def descends?(name, owner)
        return true if name == owner

        klass = @classes[name] or return false
        parent = @classes.keys.find { _1 == klass[:superclass] || _1.end_with?("::#{klass[:superclass]}") }
        !parent.nil? && parent != name && descends?(parent, owner)
      end

      def method(owner, name)
        klass = @classes[owner] or return nil
        return klass[:defs][name] if klass[:defs].key?(name)

        parent = @classes.keys.find { _1.end_with?("::#{klass[:superclass]}") || _1 == klass[:superclass] }
        parent && parent != owner ? method(parent, name) : nil
      end

      private

      def walk(node, nesting, path)
        case node
        when Prism::ClassNode, Prism::ModuleNode
          nesting += [node.constant_path.slice.delete_prefix("::")]
          name = "::#{nesting.join("::")}"
          superclass = node.is_a?(Prism::ClassNode) && node.superclass ? "::#{node.superclass.slice.delete_prefix("::")}" : nil
          klass = (@classes[name] ||= { superclass:, callbacks: [], defs: {} })
          visibility = :public
          (node.body&.body || []).each do |child|
            case child
            when Prism::CallNode
              if %i[private protected public].include?(child.name) && child.arguments.nil?
                visibility = child.name
              elsif %i[before_action prepend_before_action].include?(child.name) && child.arguments
                symbols = child.arguments.arguments.grep(Prism::SymbolNode).map { _1.unescaped.to_sym }
                options = child.arguments.arguments.grep(Prism::KeywordHashNode).flat_map(&:elements).to_h do |pair|
                  values = pair.value.is_a?(Prism::ArrayNode) ? pair.value.elements : [pair.value]
                  [pair.key.slice.delete_suffix(":").to_sym, values.grep(Prism::SymbolNode).map { _1.unescaped.to_sym }]
                end
                klass[:callbacks] << Callback.new(methods: symbols, only: options[:only], except: options[:except] || [])
              end
            when Prism::DefNode then klass[:defs][child.name] = [child, visibility, path]
            when Prism::ClassNode, Prism::ModuleNode then walk(child, nesting, path)
            end
          end
        else node.compact_child_nodes.each { walk(_1, nesting, path) }
        end
      end
    end

    # Whether every path through a node either writes the variable or
    # ends in render, redirect, or raise; a call to the controller's own
    # method counts when that method does the same.
    def self.covers?(node, name, controllers, owner, seen = Set.new)
      case node
      when nil then false
      when Prism::StatementsNode, Prism::BeginNode
        statements = node.is_a?(Prism::BeginNode) ? [node.statements] : node.body
        statements.any? { covers?(_1, name, controllers, owner, seen) }
      when Prism::ParenthesesNode then covers?(node.body, name, controllers, owner, seen)
      when Prism::InstanceVariableWriteNode, Prism::InstanceVariableOrWriteNode then node.name == name
      when Prism::IfNode
        covers?(node.statements, name, controllers, owner, seen) && covers?(node.subsequent, name, controllers, owner, seen)
      when Prism::UnlessNode
        covers?(node.statements, name, controllers, owner, seen) && covers?(node.else_clause, name, controllers, owner, seen)
      when Prism::ElseNode then covers?(node.statements, name, controllers, owner, seen)
      when Prism::OrNode, Prism::AndNode then covers?(node.left, name, controllers, owner, seen)
      when Prism::CallNode
        return true if node.receiver.nil? && EXITS.include?(node.name)
        return false unless node.receiver.nil? && !seen.include?(node.name)

        found = controllers.method(owner, node.name) or return false
        covers?(found[0].body, name, controllers, owner, seen | [node.name])
      else false
      end
    end

    # For each controller instance variable whose type holds nil: where it
    # is read, and whether each action that reads it runs after a
    # before_action whose method writes it on every path that goes on.
    def self.controller_ivars(controllers, source, ivars)
      ivars.filter_map do |(owner, name), type|
        next unless controllers.classes.key?(owner) && RBS::Parser.parse_type(type).then { _1.is_a?(RBS::Types::Union) && _1.types.any? { |t| t.is_a?(RBS::Types::Bases::Nil) } }

        symbol = name.to_sym
        # The reads in the class and in each controller that inherits it.
        reads = controllers.classes.select { |reader, _| controllers.descends?(reader, owner) }.flat_map do |reader, klass|
          klass[:defs].filter_map do |method, (node, visibility, _)|
            count = 0
            look = ->(child) { count += 1 if child.is_a?(Prism::InstanceVariableReadNode) && child.name == symbol; child.compact_child_nodes.each(&look) }
            look.call(node)
            [reader, method, visibility, count] if count.positive?
          end
        end
        rows = reads.map do |reader, method, visibility, count|
          at = reader == owner ? method : "#{reader}##{method}"
          next [at, count, "read in a #{visibility} method"] unless visibility == :public
          next [at, count, "read in the action that writes it"] if reader == owner && source.writers[[owner, :instance, name]].include?(method.to_s)

          guard = controllers.callbacks(reader).find do |callback|
            applies = (callback.only.nil? || callback.only.include?(method)) && !callback.except.include?(method)
            applies && callback.methods.any? { |m| (found = controllers.method(reader, m)) && covers?(found[0].body, symbol, controllers, reader) }
          end
          [at, count, guard ? "after before_action #{guard.methods.join(", ")}" : "not after such a before_action"]
        end
        { owner:, name:, type:, writers: source.writers[[owner, :instance, name]].to_a.sort, reads: rows }
      end
    end

    # One row a target: the variables, their reads, and how the reads are
    # reached, counted by the methods that read.
    def self.table(rows)
      reads = rows.flat_map { _1[:reads] }
      label = ->(text) { text.start_with?("after before_action") ? "after a before_action that writes it" : text }
      { variables: rows.size, read: rows.count { _1[:reads].any? }, reads: reads.sum { _1[1] } }
        .merge(reads.group_by { label[_1[2]] }.transform_values { |group| group.sum { _1[1] } })
    end

    def self.write(work, app, source, typed, ivars)
      before = lines("#{work}/check-before.jsonl")
      after = lines("#{work}/check-after.jsonl")
      came, went = difference(before, after)
      calls = JSON.parse(File.read("#{work}/calls-after.json", encoding: "UTF-8"))
      controllers = Controllers.new(app)
      ivar_rows = controller_ivars(controllers, source, ivars)
      # Each new line that reads such a variable, by how its action reaches
      # the read.
      from_ivar = came.filter_map do |line|
        owner, method = controllers.classes.each do |name, klass|
          found = klass[:defs].find { |_, (node, _, path)| path == line["path"] && node.location.start_line <= line["line"] && line["line"] <= node.location.end_line }
          break [name, found[0]] if found
        end
        next unless method.is_a?(Symbol)

        text = File.readlines(File.join(app, line["path"]))[line["line"] - 1].to_s
        row = ivar_rows.find { controllers.descends?(owner, _1[:owner]) && text.match?(/#{Regexp.escape(_1[:name])}\b/) } or next
        at = row[:owner] == owner ? method : "#{owner}##{method}"
        row[:reads].find { _1[0] == at }&.last || "read in a method that does not read it by name"
      end.tally.sort_by { -_2 }
      report = { came: by_kind(came), went: by_kind(went), came_reading_nil_controller_ivars: from_ivar,
                 untyped_reasons: untyped_reasons(app, source, typed, calls).first(10),
                 controller_ivar_reads: table(ivar_rows), controller_ivars: ivar_rows }
      File.write("#{work}/report.json", JSON.pretty_generate(report))
      report
    end
  end
end

if $PROGRAM_NAME == __FILE__
  if ARGV.first == "--report" && ARGV.size == 2
    # The report again, from a finished run's folder.
    work = File.expand_path(ARGV[1])
    found = JSON.parse(File.read("#{work}/typed.json"))
    ivars = found["ivars"].to_h { |key, type| [key.split(" ", 2), type] }
    report = OwnResults::Report.write(work, "#{work}/app", OwnResults::Source.new("#{work}/app"), found["methods"], ivars)
    puts JSON.pretty_generate(report.except(:controller_ivars))
  else
    abort "usage: own_results.rb <app> <output folder> | --report <output folder>" unless ARGV.size == 2
    OwnResults.run(*ARGV)
  end
end
