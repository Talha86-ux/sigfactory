# frozen_string_literal: true
# rbs_inline: enabled

require "digest"
require "json"
require "fileutils"
require "open3"
require "set"
require "tempfile"
require "tmpdir"
require_relative "project"
require_relative "format_arms"
require_relative "assigned"

module Sigfactory
  # A project that scarp type checks: a checker that reports what Steep
  # reports, many times sooner. It answers what Project answers. The
  # Steepfile and the syntax (which node is a query, what a variable is,
  # where a key sits) are read as Project reads them; every diagnostic and
  # every type comes from the document `scarp check --format=json --calls`
  # prints. This file is the one place that knows that document.
  class ScarpProject < Project
    # @rbs!
    #   self.@available: bool
    #   self.@results_supported: bool
    #   self.@with_fixes_supported: bool

    # @rbs @trees: Hash[String, [untyped, Hash[untyped, untyped]]]
    # @rbs @files: Hash[String, Hash[String, untyped]]?
    # @rbs @with_results: bool
    # @rbs @checked_key: String?
    # @rbs @defined_names: Set[Symbol]?

    # Tells sigfactory which checker to use whatever is installed: "steep" or
    # "scarp".
    CHECKER = "SIGFACTORY_CHECKER" #: String

    # scarp stopped before it checked anything, with what it printed.
    class Failed < StandardError; end

    # The installed scarp binary does not support a flag sigfactory asked for.
    class Unsupported < StandardError; end

    # Whether scarp can check a project here: its gem is installed with the
    # binary of this platform. The gem is no dependency of sigfactory, because
    # it has a binary for some platforms only.
    #: () -> bool
    def self.available?
      return @available if defined?(@available)

      @available = ENV[CHECKER] != "steep" && executable?
    end

    #: () -> bool
    def self.executable?
      require "scarp"
      File.executable?(Scarp.executable)
    rescue LoadError, Scarp::Error
      raise if ENV[CHECKER] == "scarp"

      false
    end

    # Whether the installed scarp binary prints results as the rounds read
    # them: with the facts that say where a value's type holds for part of
    # its values (`chosen_by_untyped`, `untyped_branch`), in `returns`. The
    # first scarp with --results printed `return_types` without them, and
    # its usage line reads the same, so this asks scarp to check a file.
    #: () -> bool
    def self.results_supported?
      return @results_supported if defined?(@results_supported)
      return @results_supported = false unless executable?

      @results_supported = Dir.mktmpdir("sigfactory-results") do |dir|
        File.write(File.join(dir, "Steepfile"), %(target :probe do\n  check "probe.rb"\n  signature "probe.rbs"\nend\n))
        File.write(File.join(dir, "probe.rb"), "class Probe\n  def value = 1\nend\n")
        File.write(File.join(dir, "probe.rbs"), "class Probe\n  def value: () -> untyped\nend\n")
        out, = Open3.capture3(Scarp.command_env, Scarp.executable, "check", "--format=json", "--results", chdir: dir)
        file = JSON.parse(out).fetch("files").find { _1["path"] == "probe.rb" }
        file&.fetch("results", nil)&.first&.key?("returns") || false
      rescue JSON::ParserError, KeyError
        false
      end
    end

    # Whether the installed scarp binary knows `--with-fixes`, the one flag
    # that turns on scarp's fixes of where Steep is unsound, such as reading
    # a method a signature extends with `| ...` as all of its overloads when
    # it marks a result chosen_by_untyped (Steep keeps the added overload's
    # type, as bigdecimal's Float#+ gives BigDecimal). sigfactory always asks
    # for the fixes, and a fix stays harmless once Steep makes it. Its usage
    # line names the flag, and scarp prints that line for an argument it
    # does not know.
    #: () -> bool
    def self.with_fixes_supported?
      return @with_fixes_supported if defined?(@with_fixes_supported)
      return @with_fixes_supported = false unless executable?

      _, err, = Open3.capture3(Scarp.command_env, Scarp.executable, "check", "--sigfactory-probe")
      @with_fixes_supported = err.include?("--with-fixes")
    end

    # Whether a local's type holds elements a stored value can widen: a
    # class with type arguments, a tuple, or a record, alone or in a union,
    # as scarp prints it. Project#holds_elements? reads Steep's types.
    # @rbs type: String
    #: (String) -> bool
    def self.holds_elements?(type)
      type.include?("[") || type.include?("{")
    end

    # The writes, of those at the places given, whose local a call later in
    # the same def hands a value the checker did not type, as `h["v"] = x`:
    # the method may keep it in the object the local holds, and the local
    # keeps its type. Project#lost_branch? finds the same with Steep's
    # typing; here the calls come from scarp's document, matched by line
    # and name to a call whose receiver is the local.
    # @rbs text: String
    # @rbs calls: Array[Parameters::Call]
    # @rbs places: Set[[Integer, Integer]]
    #: (String, Array[Parameters::Call], Set[[Integer, Integer]]) -> Set[[Integer, Integer]]
    def self.handed_writes(text, calls, places)
      found = Set.new #: Set[[Integer, Integer]]
      untyped = calls.select { _1.receiver == "lvar" && (_1.arguments.any? { |_node, type| type == "untyped" } || _1.keywords.value?("untyped")) }
                     .to_set { [_1.line, _1.name] }
      return found if untyped.empty?

      result = Prism.parse(text)
      return found unless result.success?

      queue = [result.value] #: Array[Prism::Node]
      while (node = queue.pop)
        queue.concat(node.compact_child_nodes)
        next unless node.is_a?(Prism::DefNode) && node.body

        handed = [] #: Array[Symbol]
        writes = [] #: Array[[Symbol, Integer, Integer]]
        inner = [node.body] #: Array[Prism::Node]
        while (child = inner.pop)
          next if child.is_a?(Prism::DefNode) || child.is_a?(Prism::ClassNode) || child.is_a?(Prism::ModuleNode) || child.is_a?(Prism::SingletonClassNode)

          inner.concat(child.compact_child_nodes)
          case child
          when Prism::LocalVariableWriteNode
            writes << [child.name, child.name_loc.start_line, child.name_loc.start_column]
          when Prism::CallNode
            receiver = child.receiver
            handed << receiver.name if receiver.is_a?(Prism::LocalVariableReadNode) && untyped.include?([child.location.start_line, child.name.to_s])
          end
        end
        writes.each { |name, line, column| found << [line, column] if handed.include?(name) && places.include?([line, column]) }
      end
      found
    end

    # The calls, with untyped for each argument and keyword value written as
    # a hash literal that holds a value other than a literal. Steep's
    # type of such a literal leaves out an untyped element (Project#lossy_hash?
    # reads the elements in Steep's typing), and scarp's document gives the
    # literal's type alone, so only a literal of literals is sure to hold
    # nothing the checker did not type.
    # @rbs text: String
    # @rbs calls: Array[Parameters::Call]
    #: (String, Array[Parameters::Call]) -> Array[Parameters::Call]
    def self.unread_hashes(text, calls)
      return calls unless text.include?("{") || text.include?("=>") || text.include?(":")

      result = Prism.parse(text)
      return calls unless result.success?

      # Per line and name, the positions of the positional arguments and the
      # keywords that such a literal gives.
      lossy = {} #: Hash[[Integer, String], [Set[Integer], Set[String]]]
      queue = [result.value] #: Array[Prism::Node]
      while (node = queue.pop)
        queue.concat(node.compact_child_nodes)
        next unless node.is_a?(Prism::CallNode)

        positions, names = lossy[[node.location.start_line, node.name.to_s]] ||= [Set.new, Set.new]
        positional = (node.arguments&.arguments || []).reject { _1.is_a?(Prism::BlockArgumentNode) }
        positional.each_with_index do |argument, index|
          if argument.is_a?(Prism::KeywordHashNode)
            argument.elements.each do |element|
              next unless element.is_a?(Prism::AssocNode) && element.key.is_a?(Prism::SymbolNode)

              names << element.key.unescaped if element.value.is_a?(Prism::HashNode) && !literal?(element.value)
            end
          elsif argument.is_a?(Prism::HashNode) && !literal?(argument)
            positions << index
          end
        end
      end
      calls.map do |call|
        found = lossy.fetch([call.line, call.name], nil) or next call
        at, named = found
        next call if at.empty? && named.empty?

        call.with(arguments: call.arguments.each_with_index.map { |(node, type), index| at.include?(index) ? [node, "untyped"] : [node, type] },
                  keywords: call.keywords.to_h { |name, type| [name, named.include?(name) ? "untyped" : type] })
      end
    end

    # Whether a value is written out of literals alone.
    # @rbs node: Prism::Node
    #: (Prism::Node) -> bool
    def self.literal?(node)
      case node
      when Prism::IntegerNode, Prism::FloatNode, Prism::StringNode, Prism::SymbolNode, Prism::NilNode, Prism::TrueNode, Prism::FalseNode then true
      when Prism::ArrayNode then node.elements.all? { literal?(_1) }
      when Prism::HashNode then node.elements.all? { _1.is_a?(Prism::AssocNode) && literal?(_1.key) && literal?(_1.value) }
      else false
      end
    end

    # The type a value of scarp's results stands for: untyped where scarp
    # says that the type holds for part of the value's values alone. Steep's
    # Project leaves the same values untyped (Project#value_type).
    # @rbs entry: Hash[String, untyped]
    # @rbs type: String
    #: (Hash[String, untyped], String) -> String
    def self.exact(entry, type)
      entry["chosen_by_untyped"] || entry["untyped_branch"] ? "untyped" : type
    end

    # @rbs file: Hash[String, untyped]
    # @rbs inputs: Hash[[Integer, String, bool], String?]
    # @rbs unknown: Set[[Integer, String, bool]]
    # @rbs body_texts: Hash[[Integer, String, bool], String?]
    # @rbs built: Set[[Integer, String, bool]]
    #: (Hash[String, untyped], ?inputs: Hash[[Integer, String, bool], String?], ?unknown: Set[[Integer, String, bool]], ?body_texts: Hash[[Integer, String, bool], String?], ?built: Set[[Integer, String, bool]]) -> Array[Results::Result]
    def self.results_from(file, inputs: {}, unknown: Set.new, body_texts: {}, built: Set.new)
      path = file.fetch("path")
      (file["results"] || []).map do |entry|
        line = entry.dig("start", "line")
        name = entry.fetch("method_name")
        singleton = entry.fetch("singleton")
        key = [line, name, singleton] #: [Integer, String, bool]
        body = unknown.include?(key) ? "untyped" : exact(entry, entry.fetch("body_type"))
        Results::Result.new(
          path: path, line: line, owner: entry["class_name"],
          name: name, singleton: singleton,
          body: body, body_text: body_texts[key], input: body == "untyped" ? inputs[key] : nil,
          returns: entry.fetch("returns").map { exact(_1, _1.fetch("type")) },
          built: built.include?([line, name, singleton])
        )
      end
    end

    # @rbs file: Hash[String, untyped]
    # @rbs built: Set[[Integer, String]]
    # @rbs inputs: Hash[[Integer, Integer], String]
    #: (Hash[String, untyped], ?built: Set[[Integer, String]], ?inputs: Hash[[Integer, Integer], String]) -> Array[Results::Assignment]
    def self.assignments_from(file, built: Set.new, inputs: {})
      path = file.fetch("path")
      (file["assignments"] || []).map do |entry|
        line = entry.dig("start", "line")
        name = entry.fetch("name")
        Results::Assignment.new(
          path: path, line: line, owner: entry["class_name"],
          name: name, type: exact(entry, entry.fetch("type")),
          within: entry["method_name"], singleton: entry.fetch("singleton"),
          input: inputs[[line, entry.dig("start", "column")]], built: built.include?([line, name])
        )
      end
    end

    # The calls of a file of the document, as Parameters reads them. A
    # call scarp builds for the checker's own use is no call of the code.
    # @rbs file: Hash[String, untyped]
    #: (Hash[String, untyped]) -> Array[Parameters::Call]
    def self.calls_from(file)
      path = file.fetch("path")
      (file["calls"] || []).reject { _1["built"] }.sort_by { [_1.dig("start", "line"), _1.dig("start", "column"), _1.dig("end", "line"), _1.dig("end", "column")] }.map do |entry|
        kind = entry["kind"] || "unknown"
        arguments = [] #: Array[[String, String]]
        spread = nil #: String?
        (entry["arguments"] || []).each do |argument|
          node = argument.fetch("node")
          case node
          when "splat" then spread ||= "a splat"
          when "forwarded_args", "forwarded_restarg", "forwarded_kwrestarg" then spread ||= "forwarded arguments"
          # A hash literal leaves an untyped element out of its type, and
          # the document does not say whether one is (Project#lossy_hash?).
          when "hash" then arguments << [node, "untyped"]
          else arguments << [node, argument["type"] || "untyped"]
          end
        end
        spread ||= "a keyword splat" unless (entry["keyword_splats"] || []).empty?
        receiver = entry["receiver"]
        Parameters::Call.new(
          path: path, line: entry.dig("start", "line"), name: entry.fetch("method_name"), kind: kind,
          receiver: receiver && receiver["node"], receiver_type: receiver && entry["receiver_type"],
          reached: kind == "typed" ? (entry["method_decls"] || []).uniq.sort : [],
          arguments: arguments, keywords: (entry["keywords"] || {}).transform_values { _1 || "untyped" }, spread: spread
        )
      end
    end

    # @rbs paths: Array[String]
    # @rbs untyped: bool
    #: (?Array[String], ?untyped: bool) -> Array[[Diagnostic, (Call | Read)?]]
    def diagnostics(paths = [], untyped: false)
      # sigfactory builds the project before it writes the signatures a check
      # reads, so each check reads the files again.
      files = check
      files.keys.sort.flat_map do |path|
        next [] unless paths.empty? || paths.include?(path)

        file = files.fetch(path)
        file["kind"] == "signature" ? signature_diagnostics(file) : source_diagnostics(file, untyped: untyped)
      end.then { in_templates(_1) }
    end

    # @rbs paths: Array[String]
    # @rbs roots: bool
    #: (?Array[String], ?roots: bool) -> Array[Query]
    def queries(paths = [], roots: false)
      files = @files || check
      files.keys.sort.flat_map do |path|
        file = files.fetch(path)
        next [] unless file["kind"] == "ruby" && file["status"] == "typed" && (paths.empty? || paths.include?(path))

        root, parents = tree(path)
        next [] unless root

        calls = [root, *parents.keys].select { roots ? %i[send csend].include?(_1.type) : query?(_1) }.sort_by do |call|
          location = call.location.selector || call.location.expression
          [location.line, location.column]
        end
        calls.filter_map { query_of(file, _1, parents) }
      end.map { in_template(_1) }
    end

    # @rbs paths: Array[String]
    # @rbs literal_exits: Set[String]?
    #: (?Array[String], ?literal_exits: Set[String]?) -> Array[Results::Result]
    def results(paths = [], literal_exits: nil)
      files = files_with_results
      files.keys.sort.flat_map do |path|
        file = files.fetch(path)
        next [] unless file["kind"] == "ruby" && file["status"] == "typed" && (paths.empty? || paths.include?(path))
        # A template's method is no method of the app.
        next [] if @templates.key?(path)

        root, parents = tree(path)
        texts, inputs, unknown = body_ends_in(file, root, parents)
        rows = self.class.results_from(file, inputs: inputs, unknown: unknown, body_texts: texts, built: built_ends_in(root, parents))
        if root && ENV["SIGFACTORY_LITERAL_EXIT"] == "1"
          original = rows
          rows = with_literal_exits(file, rows, root, parents, unknown)
          if literal_exits
            # A hold is keyed by line. A second def there must not share
            # the proof of the independent terminal literal.
            counts = original.map(&:line).tally
            rows.each_with_index do |row, i|
              next if row.body == original.fetch(i).body || counts[row.line] != 1

              literal_exits << "#{row.path}:#{row.line}"
            end
          end
        end
        rows = with_format_arms(file, rows, root, parents) if root && ENV["SIGFACTORY_RESPOND_TO"] == "1"
        next rows unless root && ENV["SIGFACTORY_INDEX_WRITE_VALUE"] == "1"

        writes = Set.new #: Set[[Integer, Integer, String]]
        [root, *parents.keys].each do |node|
          next unless %i[def defs].include?(node.type) && string_index_write?(node.children.last)

          writes << [node.location.line, node.location.column, node.children[node.type == :def ? 0 : 1].to_s]
        end
        rows.each_with_index.map do |row, i|
          start = file.fetch("results").fetch(i).fetch("start")
          if row.body == "untyped" && writes.include?([start["line"], start["column"], row.name])
            row.with(body: "::String", input: nil)
          else
            row
          end
        end
      end
    end

    # The value of the block of each call with no receiver whose name is
    # among names, as Project#block_results gives it, from the blocks
    # scarp's results list (`blocks`, the type of the value each block
    # ends with, at the place its call starts). A scarp that lists none
    # gives none, and the caller leaves those methods untyped.
    # @rbs paths: Array[String]
    # @rbs names: Array[String]
    #: (Array[String], Array[String]) -> Array[Results::Result]
    def block_results(paths, names)
      files = files_with_results
      files.keys.sort.flat_map do |path|
        file = files.fetch(path)
        next [] unless file["kind"] == "ruby" && file["status"] == "typed" && paths.include?(path) && file["blocks"]
        next [] if @templates.key?(path)

        root, parents = tree(path)
        next [] unless root

        types = file.fetch("blocks").group_by { [_1.dig("start", "line"), _1.dig("start", "column"), _1["call_name"]] }
        ends = body_ends(file, parents)
        none = [] #: Array[Hash[String, untyped]]
        found = [] #: Array[Results::Result]
        [root, *parents.keys].each do |node|
          next unless node.type == :block

          call = node.children[0]
          next unless call.type == :send && call.children[0].nil? && names.include?(name = call.children[1].to_s)

          entries = types.fetch([call.location.line, call.location.column, name], none)
          next unless entries.one?

          entry = entries.fetch(0)
          body = node.children[2]
          partial, input = ends.call(body)
          type = partial ? "untyped" : self.class.exact(entry, entry.fetch("body_type"))
          found << Results::Result.new(
            path: path, line: call.location.line, owner: nil, name: name, singleton: false,
            body: type, body_text: body_text_of(body), input: type == "untyped" ? input : nil,
            returns: [], built: ends_built?(body)
          )
        end
        found.sort_by(&:line)
      end
    end

    # An independent terminal literal survives an earlier overload choice.
    # @rbs file: Hash[String, untyped]
    # @rbs rows: Array[Results::Result]
    # @rbs root: untyped
    # @rbs parents: Hash[untyped, untyped]
    # @rbs unknown: Set[[Integer, String, bool]]
    #: (Hash[String, untyped], Array[Results::Result], untyped, Hash[untyped, untyped], Set[[Integer, String, bool]]) -> Array[Results::Result]
    def with_literal_exits(file, rows, root, parents, unknown)
      nodes = [root, *parents.keys].select { _1.type == :def }.group_by { [_1.location.line, _1.children.first.to_s] }
      rows.each_with_index.map do |row, i|
        next row unless row.body == "untyped" && !row.built && !row.singleton && row.owner && row.returns.empty?
        next row if unknown.include?([row.line, row.name, false])
        entry = file.fetch("results").fetch(i)
        next row unless entry["chosen_by_untyped"] && !entry["untyped_branch"]
        definitions = nodes[[row.line, row.name]]
        next row unless definitions && definitions.one?

        body = definitions.first.children.last
        next row unless body && body.type == :begin

        pending = [body] #: Array[untyped]
        pending.each { |node| pending.concat(node.children.grep(::Parser::AST::Node)) }
        next row if pending.any? { |node| %i[block numblock itblock rescue ensure retry redo break next return yield super zsuper def defs class module sclass].include?(node.type) }

        last = body.children.last
        next row unless last

        type = { str: "::String", dstr: "::String", int: "::Integer", sym: "::Symbol", float: "::Float" }[last.type]
        next row unless type && entry["body_type"] == type

        row.with(body: type)
      end
    end

    # A research rule, on only with SIGFACTORY_RESPOND_TO=1: a def that
    # ends with a respond_to block takes the union of its arms
    # (FormatArms). It stands on no shipped contract yet.
    # @rbs file: Hash[String, untyped]
    # @rbs rows: Array[Results::Result]
    # @rbs root: untyped
    # @rbs parents: Hash[untyped, untyped]
    #: (Hash[String, untyped], Array[Results::Result], untyped, Hash[untyped, untyped]) -> Array[Results::Result]
    def with_format_arms(file, rows, root, parents)
      calls = {} #: Hash[[Integer, Integer, Integer, Integer], [String, Array[String]]]
      (file["calls"] || []).each do |entry|
        key = [entry.dig("start", "line"), entry.dig("start", "column"), entry.dig("end", "line"), entry.dig("end", "column")] #: [Integer, Integer, Integer, Integer]
        calls[key] = [entry["return_type"].to_s, (entry["method_decls"] || []).uniq]
      end
      defs = {} #: Hash[[Integer, String], untyped]
      [root, *parents.keys].each do |node|
        next unless %i[def defs].include?(node.type)

        defs[[node.location.line, node.children[node.type == :def ? 0 : 1].to_s]] = node
      end
      rows.map do |row|
        node = defs[[row.line, row.name]]
        next row unless row.body == "untyped" && node

        type = FormatArms.type(node.children.last, ->(key) { calls[key] }, defined_names)
        type ? row.with(body: type, input: nil) : row
      end
    end

    # The names a checked Ruby file of the app defines a method under
    # (Assigned::Code.defined_names), read once a check.
    #: () -> Set[Symbol]
    def defined_names
      @defined_names ||= files_with_results.select { |_, file| file["kind"] == "ruby" }.keys.flat_map do |path|
        text = @templates[path]&.text || File.read(File.join(@root, path), encoding: "UTF-8")
        names = Assigned::Code.defined_names(Prism.parse(text).value)
        # A name the text does not spell may be raise or fail.
        names.include?(Assigned::Code::UNKNOWN) ? names + %i[raise fail] : names
      end.to_set
    end

    # @rbs paths: Array[String]
    #: (?Array[String]) -> Array[Results::Assignment]
    def assignments(paths = [])
      files = files_with_results
      files.keys.sort.flat_map do |path|
        file = files.fetch(path)
        next [] unless file["kind"] == "ruby" && file["status"] == "typed" && (paths.empty? || paths.include?(path))
        next [] if @templates.key?(path)

        root, parents = tree(path)
        file = with_compound_writes(file, root, parents) if root
        self.class.assignments_from(file, built: built_writes_in(root, parents), inputs: write_inputs(file, root, parents))
      end
    end

    # The writes of locals, from the document's `locals`, which a scarp
    # that does not report them leaves out: Reassigned then keeps every
    # such local's def untyped.
    # @rbs paths: Array[String]
    #: (?Array[String]) -> Array[Reassigned::LocalWrite]
    def local_writes(paths = [])
      files = files_with_results
      files.keys.sort.flat_map do |path|
        file = files.fetch(path)
        next [] unless file["kind"] == "ruby" && file["status"] == "typed" && (paths.empty? || paths.include?(path))
        next [] if @templates.key?(path)

        entries = file["locals"] || []
        containers = entries.select { self.class.holds_elements?(_1.fetch("type")) }.map { [_1.dig("start", "line"), _1.dig("start", "column")] }
        handed = containers.empty? ? Set.new : self.class.handed_writes(File.read(File.join(@root, path), encoding: "UTF-8"), self.class.calls_from(file), containers.to_set)
        entries.map do |entry|
          place = [entry.dig("start", "line"), entry.dig("start", "column")]
          Reassigned::LocalWrite.new(path: path, line: place[0], column: place[1],
                                     name: entry.fetch("name"), type: self.class.exact(entry, entry.fetch("type")),
                                     loose: self.class.exact(entry, entry.fetch("type")) != entry.fetch("type") || handed.include?(place))
        end
      end
    end

    # @rbs paths: Array[String]
    #: (?Array[String]) -> Array[Parameters::Call]
    def calls(paths = [])
      files = @files || check
      files.keys.sort.flat_map do |path|
        file = files.fetch(path)
        next [] unless file["kind"] == "ruby" && file["status"] == "typed" && (paths.empty? || paths.include?(path))
        next [] if @templates.key?(path)

        root, parents = tree(path)
        if ENV["SIGFACTORY_INDEX_WRITE_VALUE"] == "1"
          file = with_index_arguments(file, root, parents) if root
        end
        calls = self.class.unread_hashes(File.read(File.join(@root, path), encoding: "UTF-8"), self.class.calls_from(file))
        root ? hold_loop_arguments(calls, root, parents) : calls
      end
    end

    # The files of scarp's document, which is the calls JSON a rename tool
    # reads, templates included: path, kind, status, calls, and
    # diagnostics. A file scarp does not read has the status unread.
    # @rbs paths: Array[String]
    #: (Array[String]) -> Array[Hash[String, untyped]]
    def call_files(paths)
      files = @files || check
      paths.map do |path|
        file = files[path] or next({ "path" => path, "kind" => "ruby", "status" => "unread" })

        file.slice("path", "kind", "status", "calls", "diagnostics")
      end
    end

    # This project where scarp prints results with the facts the rounds
    # read, else a Steep project that reads the files as this one does.
    # Without the facts a result can be close, and sigfactory writes a type
    # exact or not at all.
    #: () -> Project
    def answering_results = self.class.results_supported? ? self : Project.new(@root).read_as(self)

    # scarp answers for a file it reads or says it does not read it, so no
    # file is left without an answer as one that Steep raised on is.
    #: () -> Hash[String, String]
    def failed = {}

    # The command reads the whole folder on each run.
    # @rbs _paths: Array[String]
    #: (Array[String]) -> void
    def reread_signatures(_paths) = reread

    # The next answer runs scarp again: the signatures may have changed.
    #: () -> void
    def reread
      @files = nil
    end

    private

    # @rbs n: untyped
    # @rbs calls: untyped
    # @rbs bottom: bool
    #: (untyped, untyped, bool) -> bool
    def partial_send?(n, calls, bottom)
      call = %i[block numblock itblock].include?(n.type) ? n.children.first : n
      return !bottom unless %i[send csend].include?(call.type)

      # Calls with blocks can span either the send or the block.
      # No matching evidence, or one refused alternative, keeps the hold.
      entries = [range_of(call), range_of(n)].uniq.flat_map { calls[[_1, call.children[1].to_s]] || [] }
      # Kernel#raise never returns, so its bot hides no value (RAISING).
      return entries.any? { _1["return_type"] == "bot" && !raising_entry?(_1) } if bottom

      entries.empty? || entries.any? { |entry|
        entry["kind"] != "typed" || !entry["return_type"] || %w[bot untyped].include?(entry["return_type"])
      }
    end

    # Whether scarp typed the call untyped, by every entry at its place.
    # @rbs n: untyped
    # @rbs calls: untyped
    #: (untyped, untyped) -> bool
    def untyped_send?(n, calls)
      entries = calls[[range_of(n), n.children[1].to_s]] || []
      !entries.empty? && entries.all? { _1["return_type"] == "untyped" }
    end

    # Whether a call entry reached only Kernel#raise or fail (Project::RAISING).
    # @rbs entry: Hash[String, untyped]
    #: (Hash[String, untyped]) -> bool
    def raising_entry?(entry)
      decls = entry.fetch("method_decls", nil) || [] #: Array[String]
      !decls.empty? && decls.all? { Project::RAISING.include?(_1) }
    end

    # The write entry of ||= or &&= describes the target, so its flags
    # can omit a lost branch on the RHS. Match only that write's position.
    # @rbs file: Hash[String, untyped]
    # @rbs root: untyped
    # @rbs parents: Hash[untyped, untyped]
    #: (Hash[String, untyped], untyped, Hash[untyped, untyped]) -> Hash[String, untyped]
    def with_compound_writes(file, root, parents)
      calls = (file["calls"] || []).reject { _1["built"] }.group_by { [range_in(_1), _1["method_name"]] }
      held = Set.new #: Set[[Integer, Integer, String]]
      [root, *parents.keys].each do |node|
        if node.type == :ivasgn
          if loop_source?(written_value(node, parents[node]), parents)
            held << [node.location.line, node.location.column, node.children.first.to_s]
          end
          next
        end
        next unless %i[or_asgn and_asgn].include?(node.type)
        lhs, rhs = node.children
        next unless lhs.type == :ivasgn

        joined = %i[begin kwbegin if case case_match and or rescue].include?(rhs.type)
        risk = partial_exit?(rhs, ->(part) { partial_send?(part, calls, false) }, joined)
        held << [lhs.location.line, lhs.location.column, lhs.children.first.to_s] if risk
      end
      return file if held.empty?

      file.merge("assignments" => (file["assignments"] || []).map do |entry|
        key = [entry.dig("start", "line"), entry.dig("start", "column"), entry.fetch("name")]
        held.include?(key) ? entry.merge("untyped_branch" => true) : entry
      end)
    end

    # Maps each def in the parsed tree to the one-line source of its body's
    # last expression, keyed by [line, name, singleton].
    # A final write is also the result. A lost branch can be marked
    # on the write alone, so match its exact place, even on a shared line.
    # @rbs file: Hash[String, untyped]
    # @rbs root: untyped
    # @rbs parents: Hash[untyped, untyped]
    #: (Hash[String, untyped], untyped, untyped) -> [Hash[[Integer, String, bool], String?], Hash[[Integer, String, bool], String?], Set[[Integer, String, bool]]]
    def body_ends_in(file, root, parents)
      inputs = {} #: Hash[[Integer, String, bool], String?]
      texts = {} #: Hash[[Integer, String, bool], String?]
      unknown = Set.new #: Set[[Integer, String, bool]]
      return [texts, inputs, unknown] unless root

      ends = body_ends(file, parents)
      [root, *parents.keys].each do |node|
        next unless %i[def defs].include?(node.type)

        name = (node.type == :def ? node.children[0] : node.children[1]).to_s
        body = node.type == :def ? node.children[2] : node.children[3]
        singleton = node.type == :defs || in_sclass?(node, parents)
        key = [node.location.line, name, singleton] #: [Integer, String, bool]
        # Two classes on one line can share a key. Neither body is evidence for the other.
        texts[key] = texts.key?(key) ? nil : body_text_of(body)
        partial, input = ends.call(body)
        unknown << key if partial
        inputs[key] = input
      end
      [texts, inputs, unknown]
    end

    # What a body's end says beyond scarp's type: whether part of the value
    # it ends with is unknown, and the input that made it so, as
    # body_ends_in reads it for a def and block_results for a block.
    # @rbs file: Hash[String, untyped]
    # @rbs parents: Hash[untyped, untyped]
    #: (Hash[String, untyped], Hash[untyped, untyped]) -> ^(untyped) -> [bool, String?]
    def body_ends(file, parents)
      partial_writes = Set.new #: Set[[Integer, Integer, String]]
      (file["locals"] || []).each do |entry|
        next unless entry["untyped_branch"] || entry["chosen_by_untyped"]

        partial_writes << [entry.dig("start", "line"), entry.dig("start", "column"), entry.fetch("name")]
      end
      calls = (file["calls"] || []).reject { _1["built"] }.group_by { [range_in(_1), _1["method_name"]] }
      writes = Set.new #: Set[[Integer, Integer, String]]
      (file["assignments"] || []).each do |entry|
        next unless self.class.exact(entry, entry.fetch("type")) == "untyped"

        writes << [entry.dig("start", "line"), entry.dig("start", "column"), entry.fetch("name")]
      end
      lambda do |body|
        partial = partial_result?(body, parents, ->(n, bottom) {
          if n.type == :lvasgn
            next partial_writes.include?([n.location.line, n.location.column, n.children.first.to_s])
          end
          partial_send?(n, calls, bottom)
        }, ->(n) { untyped_send?(n, calls) })
        input = unknown_input(body, ->(part) {
          call = %i[send csend].include?(part.type) ? part : part.children.first
          entry = entry_of(file, call)
          [entry&.fetch("return_type", nil) == "untyped", entry&.fetch("receiver_type", nil) == "untyped"]
        })
        last = body
        last = last.children.last while last && %i[begin kwbegin].include?(last.type)
        partial ||= !!last && last.type == :ivasgn && writes.include?([last.location.line, last.location.column, last.children[0].to_s])
        [partial, input]
      end
    end

    # The defs in the parsed tree whose body ends with, or returns, a hash
    # the code builds with its keys written out, keyed as body_ends_in.
    # @rbs root: untyped
    # @rbs parents: Hash[untyped, untyped]
    #: (untyped, Hash[untyped, untyped]) -> Set[[Integer, String, bool]]
    def built_ends_in(root, parents)
      found = Set.new #: Set[[Integer, String, bool]]
      return found unless root

      [root, *parents.keys].each do |node|
        next unless %i[def defs].include?(node.type)

        name = (node.type == :def ? node.children[0] : node.children[1]).to_s
        body = node.type == :def ? node.children[2] : node.children[3]
        found << [node.location.line, name, node.type == :defs || in_sclass?(node, parents)] if ends_built?(body)
      end
      found
    end

    # Match columns too: the same line can write a variable twice.
    # @rbs file: Hash[String, untyped]
    # @rbs root: untyped
    # @rbs parents: Hash[untyped, untyped]
    #: (Hash[String, untyped], untyped, Hash[untyped, untyped]) -> Hash[[Integer, Integer], String]
    def write_inputs(file, root, parents)
      inputs = {} #: Hash[[Integer, Integer], String]
      return inputs unless root

      wanted = (file["assignments"] || []).filter_map do |entry|
        [entry.dig("start", "line"), entry.dig("start", "column")] if self.class.exact(entry, entry.fetch("type")) == "untyped"
      end.to_set
      return inputs if wanted.empty?

      [root, *parents.keys].each do |node|
        next unless node.type == :ivasgn && wanted.include?(place(node))

        value = written_value(node, parents[node])
        input = unknown_write_input(value) do |part, call, index|
          if call
            entry = entry_of(file, call)
            (index ? entry&.dig("arguments", index, "type") : entry&.fetch("receiver_type", nil)) == "untyped"
          else
            %i[send csend].include?(part.type) && entry_of(file, part)&.fetch("return_type", nil) == "untyped"
          end
        end
        inputs[place(node)] = input if input
      end
      inputs
    end

    # The writes of instance variables in the parsed tree whose value is a
    # hash the code builds with its keys written out, by line and name.
    # @rbs root: untyped
    # @rbs parents: Hash[untyped, untyped]
    #: (untyped, Hash[untyped, untyped]) -> Set[[Integer, String]]
    def built_writes_in(root, parents)
      found = Set.new #: Set[[Integer, String]]
      return found unless root

      [root, *parents.keys].each do |node|
        case node.type
        when :ivasgn
          found << [node.location.line, node.children[0].to_s] if built_hash?(node.children[1])
        when :or_asgn, :and_asgn
          lhs = node.children[0]
          found << [lhs.location.line, lhs.children[0].to_s] if lhs.is_a?(::Parser::AST::Node) && lhs.type == :ivasgn && built_hash?(node.children[1])
        end
      end
      found
    end

    #: () -> Hash[String, Hash[String, untyped]]
    def files_with_results
      files = @files
      return files if files && @with_results
      raise Unsupported, "scarp does not print results with the facts sigfactory reads" unless self.class.results_supported?

      check(results: true)
    end

    # Runs scarp on the app and returns each file of its document by path.
    # The document goes through a file: with every call it is large, and a
    # file needs no reader while scarp writes. A round asks for results,
    # diagnostics, and results again with nothing written between, and each
    # run of scarp took seconds on a large app, so a run whose inputs are
    # the ones of the last run gives that run's document again. A document
    # with results holds the diagnostics too.
    # @rbs results: bool
    #: (?results: bool) -> Hash[String, Hash[String, untyped]]
    def check(results: false)
      changed, key = checked_inputs
      files = @files
      return files if files && key == @checked_key && (@with_results || !results)

      @trees = {} #: Hash[String, [untyped, Hash[untyped, untyped]]]
      args = ["check", "--format=json", "--calls"]
      args << "--results" if results
      args << "--with-fixes" if self.class.with_fixes_supported?
      document = Tempfile.create(["sigfactory", ".json"]) do |output|
        output.close
        _, err, status = in_checked_root(changed) { |dir| Open3.capture3(Scarp.command_env, Scarp.executable, *args, "--output=#{output.path}", chdir: dir) }
        unless [0, 1].include?(status.exitstatus)
          # scarp names a duplicated declaration in its own words; Steep's
          # loader names the libraries, as the Steep project says them.
          conflict = library_conflict if err.include?("DuplicatedDeclaration")
          raise LibraryConflict, conflict if conflict
          raise Failed, err.empty? ? "scarp check failed (#{status})" : err.chomp
        end

        JSON.parse(File.read(output.path, encoding: "UTF-8"))
      end
      @with_results = results
      @checked_key = key
      @files = document.fetch("files").to_h { [_1.fetch("path"), _1] } #: Hash[String, Hash[String, untyped]]
    end

    # The Ruby files scarp is to read other than they are on disk, and a
    # digest of everything a run reads that a run of sigfactory can change:
    # each checked text as the checker reads it, and each signature file.
    #: () -> [Hash[String, String], String]
    def checked_inputs
      digest = Digest::SHA256.new
      changed = {} #: Hash[String, String]
      Dir.glob(["**/*.rb", *RakeFiles::PATTERNS], base: @root).sort.each do |file|
        next unless @steep.targets.any? { _1.possible_source_file?(Pathname(file)) }

        text = source(file)
        digest << file << "\0" << text << "\0"
        changed[file] = text unless text == File.read(File.join(@root, file), encoding: "UTF-8")
      end
      # A template is a file of its own for the checker, at a path no file
      # of the app has.
      @templates.each_value do |template|
        changed[template.checked] = template.text if @steep.targets.any? { _1.possible_source_file?(Pathname(template.checked)) }
      end
      # scarp reads the Steepfile of its folder, so the libraries the
      # project reads beyond the ones the file names go there.
      changed["Steepfile"] = @steepfile unless @steepfile == File.read(File.join(@root, "Steepfile"), encoding: "UTF-8")
      changed.sort.each { |path, text| digest << path << "\0" << text << "\0" }
      signature_files.each { digest << _1 << "\0" << File.binread(File.join(@root, _1)) << "\0" }
      [changed, digest.hexdigest]
    end

    # Every signature file of the targets, sigfactory's own included.
    #: () -> Array[String]
    def signature_files
      loader = Steep::Services::FileLoader.new(base_dir: Pathname(@root))
      @steep.targets.flat_map { |target| [*target.groups, target].flat_map { loader.each_path_in_patterns(_1.signature_pattern).to_a } }.map(&:to_s).uniq.sort
    end

    # Yields the folder scarp checks: the app's root, or, when the checker
    # is to read some Ruby files other than they are on disk (`changed`), a
    # folder in its place that links to everything in the root but those
    # files, which it holds as the checker is to read them. scarp reads
    # files from disk only, and reports them by their paths from the
    # folder, which are the same in both.
    # @rbs changed: Hash[String, String]
    # @rbs &block: (String) -> [String, String, Process::Status]
    #: (Hash[String, String]) { (String) -> [String, String, Process::Status] } -> [String, String, Process::Status]
    def in_checked_root(changed, &block)
      return yield @root if changed.empty?

      Dir.mktmpdir("sigfactory-scarp") do |dir|
        mirror(dir, "", changed, changed.keys.flat_map { |path| ancestors(path) }.to_set)
        changed.each do |path, text|
          target = File.join(dir, path)
          # A compiled routes file can have no parent in the app.
          FileUtils.mkdir_p(File.dirname(target))
          File.write(target, text) unless File.exist?(target)
        end
        yield dir
      end
    end

    # @rbs path: String
    #: (String) -> Array[String]
    def ancestors(path)
      parts = path.split("/")
      (1...parts.size).map { parts.take(_1).join("/") }
    end

    # @rbs dir: String
    # @rbs relative: String
    # @rbs changed: Hash[String, String]
    # @rbs folders: Set[String]
    #: (String, String, Hash[String, String], Set[String]) -> void
    def mirror(dir, relative, changed, folders)
      Dir.children(File.join(@root, relative)).each do |entry|
        path = relative.empty? ? entry : "#{relative}/#{entry}"
        target = File.join(dir, path)
        if (text = changed.fetch(path, nil))
          File.write(target, text)
        elsif folders.include?(path)
          Dir.mkdir(target)
          mirror(dir, path, changed, folders)
        else
          File.symlink(File.join(@root, path), target)
        end
      end
    end

    # The parser's tree of a file and each node's parent, read once a check.
    # @rbs path: String
    #: (String) -> [untyped, Hash[untyped, untyped]]
    def tree(path)
      @trees[path] ||= begin
        text = @templates[path]&.text || File.read(File.join(@root, path), encoding: "UTF-8")
        buffer = ::Parser::Source::Buffer.new(path, 1, source: text)
        root = Steep::Source.new_parser.parse(buffer)
        parents = root ? parents_of(root) : {} #: Hash[untyped, untyped]
        [root, parents]
      end
    end

    # @rbs node: untyped
    #: (untyped) -> [Integer, Integer, Integer, Integer]?
    def range_of(node)
      at = node.location.expression or return nil
      [at.line, at.column, at.last_line, at.last_column]
    end

    # @rbs entry: Hash[String, untyped]
    #: (Hash[String, untyped]) -> [Integer, Integer, Integer, Integer]
    def range_in(entry) = [entry.dig("start", "line"), entry.dig("start", "column"), entry.dig("end", "line"), entry.dig("end", "column")]

    # Only change the parameter evidence, never the checker's document.
    # @rbs file: Hash[String, untyped]
    # @rbs root: untyped
    # @rbs parents: Hash[untyped, untyped]
    #: (Hash[String, untyped], untyped, Hash[untyped, untyped]) -> Hash[String, untyped]
    def with_index_arguments(file, root, parents)
      sites = Set.new #: Set[[[Integer, Integer, Integer, Integer], String]]
      [root, *parents.keys].each do |node|
        next unless node.type == :send && node.children.size == 3 && string_index_write?(node.children.last)

        span = range_of(node)
        sites << [span, node.children[1].to_s] if span
      end
      return file if sites.empty?

      calls = (file["calls"] || []).map do |entry|
        args = entry["arguments"]
        next entry unless !entry["built"] && args && args.one? && args.first["type"] == "untyped"
        next entry unless sites.include?([range_in(entry), entry["method_name"]])

        entry.merge("arguments" => [args.first.merge("type" => "::String")])
      end
      file.merge("calls" => calls)
    end

    # The document's call of a send of the tree, by its range and name. A
    # call Steep builds around the tree's nodes has no send of its own.
    # @rbs file: Hash[String, untyped]
    # @rbs node: untyped
    #: (Hash[String, untyped], untyped) -> Hash[String, untyped]?
    def entry_of(file, node)
      index = (file["sends"] ||= (file["calls"] || []).reject { _1["built"] }.group_by { [range_in(_1), _1["method_name"]] })
      index[[range_of(node), node.children[1].to_s]]&.first
    end

    # @rbs file: Hash[String, untyped]
    #: (Hash[String, untyped]) -> Array[[Diagnostic, (Call | Read)?]]
    def signature_diagnostics(file)
      file.fetch("diagnostics").map { [diagnostic(file, _1, "error"), nil] }
    end

    # @rbs file: Hash[String, untyped]
    # @rbs found: Hash[String, untyped]
    # @rbs severity: String
    #: (Hash[String, untyped], Hash[String, untyped], String) -> Diagnostic
    def diagnostic(file, found, severity)
      Diagnostic.new(path: file.fetch("path"), line: found.dig("start", "line"), column: found.dig("start", "column"), severity: severity,
                     id: found.fetch("code"), message: found.fetch("header"), model: nil, kind: nil, name: nil, suggestion: nil, nil_read: nil)
    end

    # @rbs file: Hash[String, untyped]
    # @rbs untyped: bool
    #: (Hash[String, untyped], untyped: bool) -> Array[[Diagnostic, (Call | Read)?]]
    def source_diagnostics(file, untyped:)
      path = Pathname(file.fetch("path"))
      return [[not_checked_file(path, file.fetch("unchecked")), nil]] unless file["status"] == "typed"

      root, parents = tree(file.fetch("path"))
      stopped = file.fetch("unchecked").select { _1["reason"] == "unexpected_error" && _1["start"] }
      found = stopped.map do |code|
        [not_checked(path, code.dig("start", "line"), code.dig("start", "column"), "Steep stopped on this code, so it is not checked: #{code["message"]}"), nil]
      end #: Array[[Diagnostic, (Call | Read)?]]
      file.fetch("diagnostics").each do |reported|
        next unless SEVERITIES.value?(reported["severity"]) && reported["code"] != UNEXPECTED

        row = diagnostic(file, reported, reported.fetch("severity"))
        if row.id == NO_METHOD
          row = row.with(nil_read: NilReads.key(node_of(reported, root, parents), reported.dig("call", "receiver_type"), parents))
        end
        found << [row, call_under(file, reported, root, parents) || read_under(file, reported, root, parents)]
      end
      found.concat(untyped_calls(file, root, parents).map { [_1, nil] }) if untyped
      found
    end

    # A file with no typing: it did not parse, or the check stopped on it.
    # @rbs path: Pathname
    # @rbs unchecked: Array[Hash[String, untyped]]
    #: (Pathname, Array[Hash[String, untyped]]) -> Diagnostic
    def not_checked_file(path, unchecked)
      syntax = unchecked.find { _1["reason"] == "syntax_error" && _1["start"] }
      return not_checked(path, 1, 0, "Steep stopped on this file, so none of it is checked") unless syntax

      not_checked(path, syntax.dig("start", "line"), syntax.dig("start", "column"),
                  "Steep cannot parse this file, so none of it is checked: #{syntax["message"]}")
    end

    # The node a diagnostic sits on. The document gives its range; one on a
    # call is found through the call, because Steep reports some of those at
    # the selector.
    # @rbs reported: Hash[String, untyped]
    # @rbs root: untyped
    # @rbs parents: Hash[untyped, untyped]
    #: (Hash[String, untyped], untyped, Hash[untyped, untyped]) -> untyped
    def node_of(reported, root, parents)
      nodes = [root, *parents.keys]
      range = range_in(reported)
      name = reported.dig("call", "method_name")
      if name
        sends = nodes.select do |node|
          around = range_of(node)
          %i[send csend].include?(node.type) && node.children[1].to_s == name && around && covers?(around, range)
        end
        sends.min_by { |node| (range_of(node) || raise).then { [_1[2] - _1[0], _1[3] - _1[1]] } }
      else
        exact = nodes.select { range_of(_1) == range }
        # The innermost of the nodes that share the range.
        exact.find { |node| exact.none? { parents[_1].equal?(node) } }
      end
    end

    # @rbs outer: [Integer, Integer, Integer, Integer]
    # @rbs inner: [Integer, Integer, Integer, Integer]
    #: ([Integer, Integer, Integer, Integer], [Integer, Integer, Integer, Integer]) -> bool
    def covers?(outer, inner)
      (outer.take(2) <=> inner.take(2)).to_i <= 0 && (outer.drop(2) <=> inner.drop(2)).to_i >= 0
    end

    # The read a refused call sits on, as Project#read_of finds it. The
    # document gives the refused call with the type of its receiver, which
    # is what the reader returned.
    # @rbs file: Hash[String, untyped]
    # @rbs reported: Hash[String, untyped]
    # @rbs root: untyped
    # @rbs parents: Hash[untyped, untyped]
    #: (Hash[String, untyped], Hash[String, untyped], untyped, Hash[untyped, untyped]) -> Read?
    def read_under(file, reported, root, parents)
      return nil unless reported["code"] == NO_METHOD && root

      value = reported.dig("call", "receiver_type") or return nil
      node = node_of(reported, root, parents)
      return nil unless node && %i[send csend].include?(node.type)

      reader = node.children[0]
      return nil unless reader && reader.type == :send && reader.children.size == 2

      on = reader.children[0]
      unless on.nil? || on.type == :self
        receiver = entry_of(file, reader)&.fetch("receiver_type", nil) or return nil
      end
      Read.new(reader: reader.children[1].to_s, receiver: receiver&.to_s, value: value.to_s, method: node.children[1].to_s)
    end

    # The registry call an argument diagnostic is about, as Project#call_of
    # finds it.
    # @rbs file: Hash[String, untyped]
    # @rbs reported: Hash[String, untyped]
    # @rbs root: untyped
    # @rbs parents: Hash[untyped, untyped]
    #: (Hash[String, untyped], Hash[String, untyped], untyped, Hash[untyped, untyped]) -> Call?
    def call_under(file, reported, root, parents)
      return nil unless ARGUMENT_DIAGNOSTICS.include?(reported["code"]) && root

      node = node_of(reported, root, parents)
      until node.nil? || call?(node)
        parent = parents[node]
        return nil unless parent && (ARGUMENT_PARTS.include?(parent.type) || call?(parent))
        return nil if call?(parent) && parent.children[0].equal?(node)

        node = parent
      end
      node && call_at(file, node)
    end

    # @rbs file: Hash[String, untyped]
    # @rbs node: untyped
    #: (Hash[String, untyped], untyped) -> Call?
    def call_at(file, node)
      entry = entry_of(file, node) or return nil

      Call.new(method: node.children[1].to_s, receiver: receiver_in(entry), arguments: arguments_at(node, entry))
    end

    # A call with no receiver reports its receiver as `self`, and the
    # document says what self is there.
    # @rbs entry: Hash[String, untyped]
    #: (Hash[String, untyped]) -> String
    def receiver_in(entry)
      receiver = entry["receiver_type"].to_s
      receiver == "self" ? entry["self_type"] || receiver : receiver
    end

    # @rbs node: untyped
    # @rbs entry: Hash[String, untyped]
    #: (untyped, Hash[String, untyped]) -> Array[Argument]
    def arguments_at(node, entry)
      positional = entry["arguments"] || []
      index = -1
      node.children.drop(2).flat_map do |child|
        next [] if child.type == :block_pass

        index += 1 unless child.type == :kwargs
        case child.type
        when :sym
          [Argument.new(keyword: nil, symbol: child.children[0].to_s, type: "::Symbol", at: place(child), value_at: place(child))]
        when :kwargs, :hash
          types = child.type == :kwargs ? entry["keywords"] : positional.dig(index, "entries")
          child.children.filter_map do |pair|
            next unless pair.type == :pair && pair.children[0].type == :sym

            key, value = pair.children
            Argument.new(keyword: key.children[0].to_s, symbol: nil, type: (types || {})[key.children[0].to_s] || "untyped", at: place(key), value_at: place(value))
          end
        else
          [Argument.new(keyword: nil, symbol: nil, type: positional.dig(index, "type") || "untyped", at: place(child), value_at: place(child))]
        end
      end
    end

    # @rbs file: Hash[String, untyped]
    # @rbs root: untyped
    # @rbs parents: Hash[untyped, untyped]
    #: (Hash[String, untyped], untyped, Hash[untyped, untyped]) -> Array[Diagnostic]
    def untyped_calls(file, root, parents)
      sends = [root, *parents.keys].compact.select { %i[send csend].include?(_1.type) }.group_by { [range_of(_1), _1.children[1].to_s] }
      found = (file["calls"] || []).select { _1["kind"] == "untyped" }.map do |entry|
        # Steep builds the writer of `x.y op= v` or `x[k] op= v` around the
        # read it rewrites, and places it at that read's selector.
        name = entry["built"] ? entry["method_name"].to_s.delete_suffix("=") : entry["method_name"]
        node = if !entry["built"] then sends[[range_in(entry), name]]&.first
               elsif name != entry["method_name"]
                 # `x.y ||= v` spans the whole assignment; `x.y += v` only the read.
                 range = range_in(entry)
                 sends.find { |(at, called), _| called == name && at[0, 2] == range[0, 2] }&.last&.first
               end #: untyped
        at = node && (node.location.respond_to?(:selector) && node.location.selector || node.location.expression)
        line, column = at ? [at.line, at.column] : [entry.dig("start", "line"), entry.dig("start", "column")]
        Diagnostic.new(path: file.fetch("path"), line: line, column: column, severity: "warning", id: UNTYPED_CALL,
                       message: "Steep cannot check the call to `#{entry["method_name"]}`: its receiver is untyped",
                       model: nil, kind: nil, name: nil, suggestion: nil, nil_read: nil)
      end
      found.sort_by { [_1.line, _1.column] }
    end

    # @rbs file: Hash[String, untyped]
    # @rbs node: untyped
    # @rbs parents: Hash[untyped, untyped]
    #: (Hash[String, untyped], untyped, Hash[untyped, untyped]) -> Query?
    def query_of(file, node, parents)
      entry = entry_of(file, node) or return nil

      receiver = receiver_in(entry)
      subject = node.children[0]
      selector = node.location.selector || node.location.expression
      Query.new(
        path: file.fetch("path"), line: selector.line, column: selector.column, method: node.children[1].to_s,
        receiver: receiver, text: subject ? one_line(subject) : "self",
        origin: receiver == "untyped" ? origin_at(file, entry, subject, parents) : nil
      )
    end

    # Where an untyped receiver's type is lost, as Project#origin_of finds
    # it: the document lists the receivers of a chain with their types, and
    # the last untyped one is where the chain starts.
    # @rbs file: Hash[String, untyped]
    # @rbs entry: Hash[String, untyped]
    # @rbs node: untyped
    # @rbs parents: Hash[untyped, untyped]
    #: (Hash[String, untyped], Hash[String, untyped], untyped, Hash[untyped, untyped]) -> Origin
    def origin_at(file, entry, node, parents)
      return Origin.new(kind: "self", name: "self", owner: nil, declared: nil, calls: []) unless node

      untyped = (entry["receiver_chain"] || []).take_while { _1["type"] == "untyped" }
      (untyped.size - 1).times { node = receiver_node(node) || break }
      context = untyped.last&.fetch("context", nil)
      case node.type
      when :ivar
        declared = context && !untyped.last["in_type_env"] ? [] : nil #: Array[String]?
        Origin.new(kind: "instance_variable", name: node.children[0].to_s, owner: context && context["self_type"], declared: declared,
                   calls: instance_variable_calls(node, parents))
      when :lvar then block_origin_at(file, node, parents) || local_origin_at(node, parents, context)
      when :send, :csend, :block, :numblock
        call = %i[block numblock].include?(node.type) ? node.children[0] : node
        found = entry_of(file, call)
        names = found && found["kind"] == "typed" ? found["method_decls"].to_a.uniq : [] #: Array[String]
        Origin.new(kind: "call", name: call.children[1].to_s, owner: names.size == 1 ? names.first : nil, declared: nil, calls: [])
      when :const then Origin.new(kind: "constant", name: one_line(node), owner: nil, declared: nil, calls: [])
      when :self then Origin.new(kind: "self", name: "self", owner: nil, declared: nil, calls: [])
      else Origin.new(kind: "expression", name: one_line(node), owner: nil, declared: nil, calls: [])
      end
    end

    # A parameter of a block, as Project#block_origin says, from the
    # document's entry of the call the block is passed to.
    # @rbs file: Hash[String, untyped]
    # @rbs node: untyped
    # @rbs parents: Hash[untyped, untyped]
    #: (Hash[String, untyped], untyped, Hash[untyped, untyped]) -> Origin?
    def block_origin_at(file, node, parents)
      block = binding_block(node, parents) or return
      call = block.children[0]
      return unless %i[send csend].include?(call.type)

      found = entry_of(file, call)
      calls = local_calls(node, parents)
      name = node.children[0].to_s
      if call.children[0] && found && found["kind"] != "typed" && found["receiver_type"] == "untyped"
        return Origin.new(kind: "untyped_receiver_block_parameter", name: name, owner: call.children[1].to_s, declared: nil, calls: calls)
      end

      names = found && found["kind"] == "typed" ? found["method_decls"].to_a.uniq : [] #: Array[String]
      return unless names.size == 1

      Origin.new(kind: "block_parameter", name: name, owner: names.first, declared: nil, calls: calls)
    end

    # @rbs node: untyped
    # @rbs parents: Hash[untyped, untyped]
    # @rbs context: Hash[String, untyped]?
    #: (untyped, Hash[untyped, untyped], Hash[String, untyped]?) -> Origin
    def local_origin_at(node, parents, context)

      name = node.children[0].to_s
      calls = local_calls(node, parents)
      return Origin.new(kind: "local_variable", name: name, owner: nil, declared: nil, calls: calls) unless parameter?(node, parents)

      signature = context && context["method_signature"]
      declared =
        if signature.nil? then nil
        elsif signature["files"] then signature["files"]
        elsif !signature["method_type"] then []
        end #: Array[String]?
      Origin.new(kind: "parameter", name: name, owner: signature && context && method_of(context["self_type"], context["method_name"]),
                 declared: declared, calls: calls)
    end

    # The method a context is in, spelled as Steep spells it, from the text
    # of the type of self there.
    # @rbs self_type: String
    # @rbs name: String
    #: (String, String) -> String?
    def method_of(self_type, name)
      case self_type
      when /\Asingleton\((::[\w:]+)\)\z/ then "#{$1}.#{name}"
      when /\A(::[\w:]+)(\[.*\])?\z/ then "#{$1}##{name}"
      end
    end
  end
end
