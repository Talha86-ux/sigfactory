# frozen_string_literal: true

# Lists the premises each contract under verification/ ties its Lean model
# to, by kind, read from the contract's own source with Prism:
#
# - marker: a stripped line that must be somewhere in a locked file. A path
#   key such as "lib/active_record/transactions.rb", or a constant named
#   *MARKERS or *SOURCES, holds them. An inner array is one marker that one
#   version or another writes.
# - digest: the SHA-256 of a locked file on a reviewed list. Several digests
#   under one key are the versions reviewed for one premise.
# - derived: a premise the contract reads from the locked code itself, named
#   in the contract's DERIVED_PREMISES constant, or after `derives` in a
#   contract class.
#
# A marker can stay while another line of its method changes. So a marker
# that sits in a def is held to that def's body: premises.lock.json lists
# the bodies that were reviewed (dependencies/method_review.rb keeps it),
# and such a marker counts as the kind `method`. What is left as `marker`
# is a line in a class body, or one that no reviewed method holds. It is
# the weakest kind; `--check` fails when its count rises above the ratchet,
# and when more methods of the list have no claim than the ratchet holds.
#
# A reviewed body can read a value that is set when the app runs: a table
# in a constant, an option of the library. The body is the same and the
# types can still differ with the value. So a contract with marker premises
# names those values in RUN_TIME_VALUES, each with how its model holds it:
#
#   "argument"       the model takes the value, read from the app
#   "guarded: ..."   the model takes one value for granted, and a check
#                    stops the contract when the app has another
#   "assumed: ..."   the model takes one value for granted, unchecked
#   "free: ..."      no value changes what the contract types, and why
#
# An empty RUN_TIME_VALUES says that the methods read none. `--check`
# fails on an entry of another form, and when more contracts have no
# RUN_TIME_VALUES than the ratchet holds.
#
# A reviewed body ties a contract to one release of the library, so each
# release with another body needs a reader. A conformance does not: it calls the
# public API on the app's own gems and the result must fit the model. So a
# contract with marker premises names the conformances that observe it:
#
#   OBSERVED_BY = %w[model_query_conformance].freeze
#
# the names of conformance scripts, as their run evidence is named. Where a
# pipeline checks it (dependencies/method_digests.rb), a body that nobody
# read does not stop such a contract when one of its conformances ran the
# method. `--check` fails when more contracts with marker premises name no
# conformance than the ratchet holds.
require "json"
require "prism"
require_relative "../dependencies/method_digests"

module Premises
  ROOT = File.expand_path("..", __dir__)
  RATCHET = File.join(__dir__, "premises.ratchet.json")
  LOCK = File.join(__dir__, "premises.lock.json")
  PATH_KEY = %r{\A(?:lib|app|exe|ext)/[\w./-]+\.rb\z}
  DIGEST = /\A\h{64}\z/
  HOLDER = /(?:MARKERS|SOURCES)\z/
  LOCAL = /(?:markers|patterns|requirements)\z/

  # computed marks a marker the contract builds with code: its text here is
  # that code, not a line of the library.
  # observers is the OBSERVED_BY of the premise's contract, or nil.
  # partial marks a marker that the contract looks up as a part of a line
  # (`stands_on ..., partial: true`), not as a whole line.
  Premise = Struct.new(:file, :line, :kind, :key, :values, :computed, :observers, :partial, :alternatives, :branch, keyword_init: true)

  def self.files(root = ROOT)
    Dir[File.join(root, "**", "*.rb")].sort.reject do |path|
      path.include?("/targets/") || path.end_with?("_test.rb") || path == __FILE__
    end
  end

  def self.list(root = ROOT)
    files(root).flat_map { |path| of(path.delete_prefix("#{root}/"), File.read(path, encoding: "UTF-8")) }
  end

  def self.of(file, source)
    found = []
    seen = {}.compare_by_identity
    visit = lambda do |node, holder, partial|
      partial ||= partial_word?(node)
      case node
      when Prism::ConstantWriteNode
        value = node.value
        value = value.receiver if value.is_a?(Prism::CallNode) && value.name == :freeze
        if node.name == :DERIVED_PREMISES && value.is_a?(Prism::ArrayNode)
          value.elements.each do |element|
            found << Premise.new(file:, line: element.location.start_line, kind: "derived", key: nil, values: [text(element)])
          end
          return
        end
        holder = node.name.to_s.match?(HOLDER)
        if holder && value.is_a?(Prism::ArrayNode)
          lines(value, file, nil, found, seen)
          return
        end
      when Prism::LocalVariableWriteNode
        # A list written inline, as markers = ["def x", ...] before the
        # lines are looked up.
        if node.name.to_s.match?(LOCAL) && node.value.is_a?(Prism::ArrayNode) &&
           node.value.elements.all? { _1.is_a?(Prism::StringNode) || _1.is_a?(Prism::ArrayNode) }
          lines(node.value, file, nil, found, seen)
          return
        end
      when Prism::AssocNode
        key = node.key
        path = key.is_a?(Prism::StringNode) && key.unescaped.match?(PATH_KEY)
        if (path || (holder && key.is_a?(Prism::ConstantReadNode))) && node.value.is_a?(Prism::ArrayNode)
          lines(node.value, file, text(key), found, seen, partial)
          return
        end
      when Prism::StringNode
        if node.unescaped.match?(DIGEST) && !seen[node]
          found << Premise.new(file:, line: node.location.start_line, kind: "digest", key: nil, values: [node.unescaped])
        end
      end
      node.compact_child_nodes.each { visit.(_1, holder, partial) }
    end
    tree = Prism.parse(source).value
    visit.(tree, false, false)
    # A contract class names a derived premise with `derives`.
    words(tree, :derives).flat_map { _1.arguments.arguments }.grep(Prism::StringNode).each do |sentence|
      found << Premise.new(file:, line: sentence.location.start_line, kind: "derived", key: nil, values: [sentence.unescaped])
    end
    observers = observed_by(tree)
    found.each { _1.observers = observers }
  end

  # The calls of one word in the head of a contract class (contracts/contract.rb).
  def self.words(tree, name)
    found = []
    tree.breadth_first_search { found << _1 if _1.is_a?(Prism::CallNode) && _1.name == name && !_1.receiver && _1.arguments; false }
    found
  end

  # The conformance names in a contract's OBSERVED_BY or after its
  # `observed_by`, or nil when it has none.
  def self.observed_by(tree)
    # `on: :target` says where a conformance runs, not which one.
    named = words(tree, :observed_by).flat_map { _1.arguments.arguments }.grep_v(Prism::KeywordHashNode)
    return named.map(&:unescaped) if named.any? && named.all?(Prism::StringNode)
    node = tree.breadth_first_search { _1.is_a?(Prism::ConstantWriteNode) && _1.name == :OBSERVED_BY } or return
    value = node.value
    value = value.receiver if value.is_a?(Prism::CallNode) && value.name == :freeze
    return unless value.is_a?(Prism::ArrayNode) && value.elements.all?(Prism::StringNode)
    value.elements.map(&:unescaped)
  end

  # Who may stand for the methods that these marker texts sit in, in the
  # locked file at path: each contract that holds one of the texts, with
  # the conformances it names. nil when no contract holds a text or one of the
  # contracts names no conformance, because a body then needs a reader.
  def self.observers(premises, path, texts)
    holders = premises.select do |premise|
      premise.kind == "marker" && premise.values.intersect?(texts) && (!premise.key&.match?(PATH_KEY) || premise.key == path)
    end
    return if holders.empty? || holders.any? { _1.observers.nil? }
    holders.to_h { [_1.file, _1.observers] }.sort.to_h
  end

  # The contracts with marker premises that name no conformance.
  def self.unobserved(root = ROOT)
    list(root).select { _1.kind == "marker" && _1.observers.nil? }.map(&:file).uniq.sort
  end

  # Whether a node is a `stands_on` of a contract class that says
  # `partial: true`.
  def self.partial_word?(node)
    return false unless node.is_a?(Prism::CallNode) && node.name == :stands_on && !node.receiver && node.arguments
    node.arguments.arguments.grep(Prism::KeywordHashNode).flat_map(&:elements).any? do |pair|
      pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode) && pair.key.unescaped == "partial" && pair.value.is_a?(Prism::TrueNode)
    end
  end

  # The elements of one premise array. Digests under one key are one premise
  # with several reviewed versions; every other element is one marker.
  def self.lines(array, file, key, found, seen, partial = false)
    array.breadth_first_search { seen[_1] = true if _1.is_a?(Prism::StringNode); false }
    digests, markers = array.elements.partition { _1.is_a?(Prism::StringNode) && _1.unescaped.match?(DIGEST) }
    unless digests.empty?
      found << Premise.new(file:, line: array.location.start_line, kind: "digest", key:, values: digests.map(&:unescaped))
    end
    markers.each do |element|
      parts = element.is_a?(Prism::ArrayNode) ? element.elements : [element]
      if parts.first.is_a?(Prism::ArrayNode)
        # Count each line of each path. Keep the sets for a reader of
        # one archive, which needs only the path its caller takes.
        alternatives = parts.map { |set| set.elements.map(&:unescaped) }
        parts.each_with_index do |set, branch|
          set.elements.each do |node|
            found << Premise.new(file:, line: node.location.start_line, kind: "marker", key:, values: [node.unescaped],
                                 alternatives:, branch:, partial: partial || nil)
          end
        end
        next
      end
      computed = true unless parts.all?(Prism::StringNode)
      found << Premise.new(file:, line: element.location.start_line, kind: "marker", key:, values: parts.map { text(_1) }, computed:,
        partial: partial || nil)
    end
  end

  def self.text(node)
    node.is_a?(Prism::StringNode) ? node.unescaped : node.slice
  end

  def self.locked(path = LOCK) = MethodDigests.read_list(path)

  # The marker premises that a method with a reviewed body holds: one of
  # the premise's texts is a marker of such a method, in the premise's file
  # when it names one.
  def self.held(premises, lock)
    paths = {}
    lock.each do |key, entry|
      next if entry.fetch("reviewed").empty?
      entry.fetch("markers").each { (paths[_1] ||= []) << key.split(" ", 3)[1] }
    end
    premises.select do |premise|
      premise.kind == "marker" && premise.values.any? do |text|
        found = paths[text] or next false
        !premise.key&.match?(PATH_KEY) || found.include?(premise.key)
      end
    end
  end

  def self.counts(root = ROOT, lock = locked)
    premises = list(root)
    counts = %w[derived digest marker].to_h { |kind| [kind, premises.count { _1.kind == kind }] }
    held = held(premises, lock).size
    { "derived" => counts["derived"], "digest" => counts["digest"], "method" => held, "marker" => counts["marker"] - held }
  end

  # The methods of the list, and those with no claim yet: a claim says what
  # the contracts take from the method, which a reader of a changed body
  # needs.
  def self.methods(lock = locked)
    { "listed" => lock.size, "unclaimed" => lock.count { |_, entry| !entry["claim"] } }
  end

  HOLDS = /\A(?:argument\z|(?:guarded|assumed|free): \S.{11,})/

  # The RUN_TIME_VALUES of each contract that has one: { file => { value
  # name => how the model holds it } }.
  def self.run_time_values(root = ROOT)
    files(root).filter_map do |path|
      tree = Prism.parse(File.read(path, encoding: "UTF-8")).value
      # `at_run_time "value", :argument` or `at_run_time "value", guarded: "..."`.
      said = words(tree, :at_run_time).to_h do |call|
        value, how = call.arguments.arguments
        held = how.is_a?(Prism::KeywordHashNode) ? how.elements.map { "#{_1.key.unescaped}: #{text(_1.value)}" }.join : text(how).delete_prefix(":")
        [text(value), held]
      end
      next [path.delete_prefix("#{root}/"), said] unless said.empty?
      node = tree.breadth_first_search { _1.is_a?(Prism::ConstantWriteNode) && _1.name == :RUN_TIME_VALUES } or next
      value = node.value
      value = value.receiver if value.is_a?(Prism::CallNode) && value.name == :freeze
      next unless value.is_a?(Prism::HashNode)
      [path.delete_prefix("#{root}/"), value.elements.to_h { [text(_1.key), text(_1.value)] }]
    end.to_h
  end

  # How the contracts hold what their reviewed methods read at run time:
  # the values by the way each is held, the contracts with marker premises
  # that name none yet, and the entries that are not in one of the forms.
  def self.run_time(root = ROOT)
    declared = run_time_values(root)
    contracts = list(root).select { _1.kind == "marker" }.map(&:file).uniq
    entries = declared.flat_map { |file, values| values.map { |name, how| [file, name, how] } }
    { "held" => %w[argument guarded assumed free].to_h { |way| [way, entries.count { _3.start_with?(way) && _3.match?(HOLDS) }] },
      "undeclared" => (contracts - declared.keys).sort,
      "malformed" => entries.reject { _3.match?(HOLDS) }.map { "#{_1}: #{_2}" } }
  end

  # Fails when a count rises above the ratchet, and asks for the ratchet to
  # come down when one falls below it.
  def self.check(root = ROOT, ratchet = RATCHET, lock = locked)
    held = JSON.parse(File.read(ratchet))
    values = run_time(root)
    malformed = values.fetch("malformed")
    return [false, "RUN_TIME_VALUES entries that are not \"argument\", \"guarded: ...\", \"assumed: ...\", or \"free: ...\": #{malformed.join(', ')}"] unless malformed.empty?
    now = { "marker" => counts(root, lock).fetch("marker"), "unclaimed" => methods(lock).fetch("unclaimed"),
            "undeclared" => values.fetch("undeclared").size, "unobserved" => unobserved(root).size }
    advice = { "marker" => "write the marker as \"Owner#name: line\" and put the method on the list, or derive the premise",
               "unclaimed" => "give each new method a claim with method_review.rb claim",
               "undeclared" => "give each new contract a RUN_TIME_VALUES; method_review.rb reads lists what its methods read",
               "unobserved" => "give each new contract an OBSERVED_BY that names the conformances that run its methods; method_review.rb observed lists them" }
    held.each do |name, limit|
      count = now.fetch(name)
      return [false, "#{name} rose from #{limit} to #{count}: #{advice.fetch(name)}"] if count > limit
      return [false, "#{name} fell from #{limit} to #{count}: lower #{File.basename(ratchet)} to #{count}"] if count < limit
    end
    [true, "#{held.map { |name, limit| "#{limit} #{name}" }.join(', ')}, as the ratchet holds"]
  end
end

if $PROGRAM_NAME == __FILE__
  case ARGV.first
  when "--check"
    ok, message = Premises.check
    (ok ? $stdout : $stderr).puts(message)
    exit(ok ? 0 : 1)
  when "--json"
    puts JSON.pretty_generate(Premises.list.map { _1.to_h.compact })
  else
    all = Premises.list
    held = Premises.held(all, Premises.locked).to_h { [_1, true] }.compare_by_identity
    all.group_by(&:file).each do |file, premises|
      counts = premises.map { held[_1] ? "method" : _1.kind }.tally.sort.map { |kind, n| "#{kind} #{n}" }.join(", ")
      puts "#{file}: #{counts}"
    end
    puts "total: #{Premises.counts.map { |kind, n| "#{kind} #{n}" }.join(', ')}"
    puts "methods: #{Premises.methods.map { |name, n| "#{name} #{n}" }.join(', ')}"
    values = Premises.run_time
    puts "run-time values: #{values.fetch('held').map { |way, n| "#{way} #{n}" }.join(', ')}; #{values.fetch('undeclared').size} contracts name none yet"
    unobserved = Premises.unobserved
    puts "conformances: #{all.select { _1.kind == 'marker' }.map(&:file).uniq.size - unobserved.size} contracts name the conformances that observe them; #{unobserved.size} name none yet"
  end
end
