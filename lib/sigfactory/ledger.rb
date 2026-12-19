# frozen_string_literal: true
# rbs_inline: enabled

require "prism"
require "set"

module Sigfactory
  # Pure: what the last round of the rounds saw and decided in, a ledger
  # out. Each decision (a method's result, an instance variable, a
  # parameter) is one row with the hypotheses it stands on (`assumes`) and
  # the other rows its type reads (`deps`), so a type is a conditional
  # theorem whose context is what the rows reach. A checker of the ledger
  # (verification/lean/LedgerCheck.lean) withdraws exactly the rows whose
  # context holds a refuted hypothesis.
  #
  # The deps are wider than what the checker used, never narrower: a row
  # takes every call, instance variable read, and parameter of each def
  # that gives it a value, not only the ones its value flows from. A wider
  # set withdraws more than it must; a narrower one would keep a type
  # standing on a refuted hypothesis. A typed row with no evidence found
  # assumes `untraced`, so the reader sees where the ledger cannot say.
  #
  # Knows Prism and the values Project and Results answer with. Knows
  # nothing of Steep, files, or Rails.
  module Ledger
    # One row. layer is 0 for a row that stands on hypotheses alone and one
    # more than its highest dep otherwise, so every dep sits on a lower
    # layer, as the checker requires. kind is method, variable, parameter,
    # or group: a group stands for rows whose types read each other (a
    # recursion), which the checker cannot hold apart, and its members
    # depend on it alone.
    Row = Data.define(
      :id, #: String
      :kind, #: String
      :layer, #: Integer
      :assumes, #: Array[String]
      :deps, #: Array[String]
      :type, #: String?
      :reason #: String?
    )

    # An untyped row whose deps are all typed: the place where a type is
    # first lost. below is how many other untyped rows read it, directly
    # or through others, which a type here may settle.
    Root = Data.define(
      :id, #: String
      :below, #: Integer
      :reason #: String?
    )

    # A def of a text, by its lines, with the instance variables it reads.
    Def = Data.define(
      :path, #: String
      :first, #: Integer
      :last, #: Integer
      :reads #: Array[String]
    )

    # The hypothesis a typed row assumes where the ledger found no def,
    # write, or call that gives it its type.
    UNTRACED = "untraced" #: String

    # The columns LedgerCheck reads, and after them what a person reads.
    HEAD = %w[row_id layer assumes deps kind type reason].freeze #: Array[String]

    # The id of a method's row.
    # @rbs owner: String
    # @rbs name: String
    # @rbs singleton: bool
    #: (String, String, bool) -> String
    def self.method_id(owner, name, singleton) = "m:#{owner}#{singleton ? "." : "#"}#{name}"

    # The rows of one settled run. hypotheses maps a declaration's method
    # name, as the checker prints it ("::Owner#name"), to the hypotheses a
    # type of it stands on, such as the shipped contract that gives it.
    # @rbs decisions: Results::Decisions
    # @rbs results: Array[Results::Result]
    # @rbs calls: Array[Parameters::Call]
    # @rbs assignments: Array[Results::Assignment]
    # @rbs texts: Hash[String, String]
    # @rbs readers: Hash[[String, String], String]
    # @rbs delegations: Array[Results::Delegation]
    # @rbs aliases: Hash[[String, String, bool], String]
    # @rbs hypotheses: Hash[String, Array[String]]
    #: (decisions: Results::Decisions, results: Array[Results::Result], calls: Array[Parameters::Call], assignments: Array[Results::Assignment], texts: Hash[String, String], ?readers: Hash[[String, String], String], ?delegations: Array[Results::Delegation], ?aliases: Hash[[String, String, bool], String], ?hypotheses: Hash[String, Array[String]]) -> Array[Row]
    def self.rows(decisions:, results:, calls:, assignments:, texts:, readers: {}, delegations: [], aliases: {}, hypotheses: {})
      defs = texts.flat_map { |path, text| defs_of(path, text) }
      by_path = defs.group_by(&:path)
      calls_in = calls.group_by { |call| innermost(by_path.fetch(call.path, []), call.line) }

      methods = decisions.methods.to_h { [method_id(_1.owner, _1.name, _1.singleton), _1] }
      variables = decisions.variables.to_h { ["v:#{_1.owner}@#{_1.name.delete_prefix("@")}", _1] }
      parameters = decisions.parameters.to_h { ["p:#{_1.owner}##{_1.method}(#{_1.parameter})", _1] }
      by_name = methods.keys.group_by { _1.sub(/\Am:.*?[#.]/, "") }
      variable_names = variables.keys.group_by { _1.sub(/\Av:.*@/, "") }
      own = methods.keys.to_set

      # What a def reads: the rows and hypotheses of its calls, its
      # instance variables, and its owner's parameters of the method.
      read = lambda do |definition, owner, method|
        found = Set.new #: Set[String]
        taken = Set.new #: Set[String]
        calls_in.fetch(definition, []).each do |call|
          call.reached.each do |name|
            id = "m:#{name}"
            if own.include?(id)
              found << id
            else
              taken << "sig:#{name}"
              hypotheses.fetch(name, []).each { taken << _1 }
            end
          end
        end
        definition&.reads&.each do |name|
          ids = variable_names.fetch(name, [])
          mine = ids.select { _1.start_with?("v:#{owner}@") }
          (mine.empty? ? ids : mine).each { found << _1 }
        end
        parameters.each_key { found << _1 if _1.start_with?("p:#{owner}##{method}(") } if method
        [found, taken] #: [Set[String], Set[String]]
      end #: ^(Def?, String?, String?) -> [Set[String], Set[String]]

      assumed = Hash.new { |hash, key| hash[key] = Set.new } #: Hash[String, Set[String]]
      reading = Hash.new { |hash, key| hash[key] = Set.new } #: Hash[String, Set[String]]
      traced = Set.new #: Set[String]

      results.each do |row|
        id = method_id(row.owner.to_s, row.name, row.singleton)
        next unless methods.key?(id)

        definition = by_path.fetch(row.path, []).find { _1.first == row.line }
        found, taken = read.call(definition, row.owner.to_s, row.name)
        reading[id].merge(found)
        assumed[id].merge(taken)
        traced << id
      end
      methods.each_value do |decision|
        id = method_id(decision.owner, decision.name, decision.singleton)
        if (variable = readers[[decision.owner, decision.name]]) && !decision.singleton
          reading[id] << "v:#{decision.owner}@#{variable.delete_prefix("@")}"
          traced << id
        end
        if (copied = aliases[[decision.owner, decision.name, decision.singleton]])
          reading[id] << method_id(decision.owner, copied, decision.singleton)
          traced << id
        end
      end
      delegations.each do |delegation|
        id = method_id(delegation.owner, delegation.name, false)
        next unless methods.key?(id)

        by_name.fetch(delegation.method, []).each { reading[id] << _1 }
        target = delegation.to.delete_prefix("@")
        by_name.fetch(target, []).each { reading[id] << _1 } unless delegation.to.start_with?("@")
        variable_names.fetch(target, []).each { reading[id] << _1 } if delegation.to.start_with?("@")
        traced << id
      end

      assignments.each do |write|
        id = "v:#{write.owner}@#{write.name.delete_prefix("@")}"
        next unless variables.key?(id)

        definition = innermost(by_path.fetch(write.path, []), write.line)
        found, taken = read.call(definition, write.owner.to_s, write.within)
        reading[id].merge(found)
        assumed[id].merge(taken)
        traced << id
      end

      parameters.each do |id, decision|
        # A call of new reaches the class's new, which hands its arguments
        # to initialize: the checker names the one it reached.
        names = ["#{decision.owner}##{decision.method}"]
        names << "#{decision.owner}.new" if decision.method == "initialize"
        calls.each do |call|
          next unless call.reached.intersect?(names)

          definition = innermost(by_path.fetch(call.path, []), call.line)
          found, taken = read.call(definition, nil, nil)
          reading[id].merge(found)
          assumed[id].merge(taken)
          traced << id
        end
      end

      kinds = methods.transform_values { "method" }.merge(variables.transform_values { "variable" }, parameters.transform_values { "parameter" })
      types = methods.transform_values(&:type).merge(variables.transform_values(&:type), parameters.transform_values(&:type))
      reasons = methods.transform_values(&:reason).merge(variables.transform_values(&:reason), parameters.transform_values(&:reason))
      kinds.each_key do |id|
        hypotheses.fetch(id, []).each { assumed[id] << _1 } if types[id]
        assumed[id] << UNTRACED if types[id] && !traced.include?(id)
        reading[id] = reading[id].select { kinds.key?(_1) && _1 != id }.to_set
      end
      layered(kinds.keys.sort, kinds, types, reasons, assumed, reading)
    end

    # The rows with their layers: each group of rows that read each other
    # becomes a group row, and every row sits one layer above its deps.
    # @rbs ids: Array[String]
    # @rbs kinds: Hash[String, String]
    # @rbs types: Hash[String, String?]
    # @rbs reasons: Hash[String, String?]
    # @rbs assumed: Hash[String, Set[String]]
    # @rbs reading: Hash[String, Set[String]]
    #: (Array[String], Hash[String, String], Hash[String, String?], Hash[String, String?], Hash[String, Set[String]], Hash[String, Set[String]]) -> Array[Row]
    def self.layered(ids, kinds, types, reasons, assumed, reading)
      groups = components(ids, reading)
      group_of = {} #: Hash[String, String]
      group_rows = [] #: Array[[String, Array[String]]]
      groups.each do |members|
        next if members.size == 1

        id = "g:#{members.min}"
        members.each { group_of[_1] = id }
        group_rows << [id, members]
      end
      deps = {} #: Hash[String, Array[String]]
      own = {} #: Hash[String, Array[String]]
      ids.each do |id|
        # Hash#[] is typed as never nil, so the test asks for the key.
        if group_of.key?(id)
          deps[id] = [group_of.fetch(id)]
          own[id] = []
        else
          deps[id] = reading[id].map { group_of.fetch(_1, _1) }.uniq.sort
          own[id] = assumed[id].to_a.sort
        end
      end
      group_rows.each do |id, members|
        deps[id] = members.flat_map { |member| reading[member].map { group_of.fetch(_1, _1) } }.uniq.reject { _1 == id }.sort
        own[id] = members.flat_map { assumed[_1].to_a }.uniq.sort
      end
      layers = {} #: Hash[String, Integer]
      # The groups make the deps a dag, so the depth is finite; a stack
      # keeps a long chain from overflowing Ruby's.
      (ids + group_rows.map(&:first)).each do |start|
        stack = [start]
        until stack.empty?
          top = stack.last
          if layers.key?(top)
            stack.pop
            next
          end
          open = deps.fetch(top).reject { layers.key?(_1) }
          if open.empty?
            layers[top] = deps.fetch(top).map { layers.fetch(_1) + 1 }.max || 0
            stack.pop
          else
            stack.concat(open)
          end
        end
      end
      rows = ids.map do |id|
        Row.new(id:, kind: kinds.fetch(id), layer: layers.fetch(id), assumes: own.fetch(id), deps: deps.fetch(id), type: types[id], reason: reasons[id])
      end
      rows + group_rows.map { |id, _| Row.new(id:, kind: "group", layer: layers.fetch(id), assumes: own.fetch(id), deps: deps.fetch(id), type: nil, reason: nil) }
    end

    # The strongly connected components of the reading graph (Tarjan's),
    # walked with a stack of its own.
    # @rbs ids: Array[String]
    # @rbs reading: Hash[String, Set[String]]
    #: (Array[String], Hash[String, Set[String]]) -> Array[Array[String]]
    def self.components(ids, reading)
      index = {} #: Hash[String, Integer]
      low = {} #: Hash[String, Integer]
      on = Set.new #: Set[String]
      stack = [] #: Array[String]
      found = [] #: Array[Array[String]]
      counter = 0
      ids.each do |start|
        next if index.key?(start)

        work = [[start, reading[start].to_a.sort, 0]] #: Array[[String, Array[String], Integer]]
        index[start] = low[start] = counter
        counter += 1
        stack << start
        on << start
        until work.empty?
          node, edges, at = work.last
          if at < edges.size
            work.last[2] = at + 1
            nxt = edges[at]
            if !index.key?(nxt)
              index[nxt] = low[nxt] = counter
              counter += 1
              stack << nxt
              on << nxt
              work << [nxt, reading[nxt].to_a.sort, 0]
            elsif on.include?(nxt)
              low[node] = [low.fetch(node), index.fetch(nxt)].min
            end
          else
            work.pop
            if (parent = work.last)
              low[parent[0]] = [low.fetch(parent[0]), low.fetch(node)].min
            end
            next unless low[node] == index[node]

            members = [] #: Array[String]
            loop do
              member = stack.pop or break
              on.delete(member)
              members << member
              break if member == node
            end
            found << members.sort
          end
        end
      end
      found
    end

    # The untyped rows where a type is first lost, the ones that the most
    # other untyped rows read first.
    # @rbs rows: Array[Row]
    #: (Array[Row]) -> Array[Root]
    def self.roots(rows)
      by_id = rows.to_h { [_1.id, _1] }
      # A member of a group reads the group: what it reads is the group's deps.
      reads = rows.to_h { |row| [row.id, row.deps.flat_map { |dep| by_id.fetch(dep).kind == "group" ? by_id.fetch(dep).deps : [dep] }] }
      untyped = rows.select { _1.kind != "group" && _1.type.nil? }
      readers = Hash.new { |hash, key| hash[key] = [] } #: Hash[String, Array[String]]
      reads.each { |id, deps| deps.each { readers[_1] << id } }
      untyped.select { |row| reads.fetch(row.id).none? { by_id.fetch(_1).type.nil? && by_id.fetch(_1).kind != "group" } }.map do |row|
        seen = Set.new #: Set[String]
        queue = [row.id]
        until queue.empty?
          readers[queue.shift].each do |reader|
            next if seen.include?(reader)

            seen << reader
            queue << reader
          end
        end
        Root.new(id: row.id, below: seen.count { by_id.fetch(_1).type.nil? && by_id.fetch(_1).kind != "group" }, reason: row.reason)
      end.sort_by { [-_1.below, _1.id] }
    end

    # The ledger as LedgerCheck reads it: tab-separated, with a head line.
    # A tab or a line break in a reason would split a row, so they read as
    # spaces.
    # @rbs rows: Array[Row]
    #: (Array[Row]) -> String
    def self.tsv(rows)
      lines = rows.sort_by { [_1.layer, _1.id] }.map do |row|
        [row.id, row.layer.to_s, row.assumes.join(","), row.deps.join(","), row.kind, row.type.to_s, row.reason.to_s].map { _1.tr("\t\n", "  ") }.join("\t")
      end
      ([HEAD.join("\t")] + lines).join("\n") + "\n"
    end

    # The roots as a person reads them.
    # @rbs roots: Array[Root]
    #: (Array[Root]) -> String
    def self.roots_tsv(roots)
      (["row_id\tbelow\treason"] + roots.map { [_1.id, _1.below.to_s, _1.reason.to_s.tr("\t\n", "  ")].join("\t") }).join("\n") + "\n"
    end

    # The defs of a text, each with its lines and the instance variables
    # its own body reads (a def inside it reads for itself).
    # @rbs path: String
    # @rbs text: String
    #: (String, String) -> Array[Def]
    def self.defs_of(path, text)
      found = [] #: Array[Def]
      # @type var walk: ^(Prism::Node, Array[String]?) -> void
      walk = lambda do |node, reads|
        case node
        when Prism::DefNode
          own = [] #: Array[String]
          node.compact_child_nodes.each { walk.call(_1, own) }
          found << Def.new(path:, first: node.location.start_line, last: node.location.end_line, reads: own.uniq.sort)
        when Prism::InstanceVariableReadNode, Prism::InstanceVariableOperatorWriteNode, Prism::InstanceVariableOrWriteNode, Prism::InstanceVariableAndWriteNode
          reads&.push(node.name.to_s.delete_prefix("@"))
          node.compact_child_nodes.each { walk.call(_1, reads) }
        else
          node.compact_child_nodes.each { walk.call(_1, reads) }
        end
      end
      walk.call(Prism.parse(text).value, nil)
      found
    end

    # The def that holds a line most closely, or nil at the top of a text
    # or in a class body.
    # @rbs defs: Array[Def]
    # @rbs line: Integer
    #: (Array[Def], Integer) -> Def?
    def self.innermost(defs, line)
      defs.select { _1.first <= line && line <= _1.last }.min_by { _1.last - _1.first }
    end
  end
end
