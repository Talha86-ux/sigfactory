# frozen_string_literal: true

# The type slots of one target and what keeps each untyped one untyped, as
# the slots group of the KPIs reads them (docs/metrics.md). A slot is a
# method's result, a parameter, or an instance variable of the app's own
# classes, as `.sigfactory/results.json` holds them after a run with
# types_from_bodies on.
#
#   ruby verification/targets/slots.rb <results.json> <output folder> [--ledger LEDGER_TSV] [--gamma SPLIT_JSON] [--roles FILE]
#
# It writes slots.json (the shape of the KPI group) and slots.tsv (one row
# a cause). --roles names a tab-separated file of cause and owner, which
# only the TSV gets a column for.
#
# A slot's reason says either why a rule refused it, which is a cause, or
# which name's type it lost, which leads to that name's own slot, or, when
# no slot of the app holds the name, to a library method the app's
# signatures leave untyped. A slot's causes are the causes its reason
# reaches through those links; freed_alone counts the slots whose only
# cause is that one, the slots that removing it alone would leave with no
# known reason to stay untyped. The links come from the reason's text, not
# from the checker, so a name is matched by the owner first and then by
# the name across the app: an estimate, which says so under "estimate".
#
# Γ comes from gamma_split.rb's split.json (--gamma): a typed method's
# result is unconditional when it stays typed with every hypothesis
# withdrawn, and conditional when it is typed only while they hold.
# gamma_split.rb measures methods alone, so a typed parameter or instance
# variable, and a method its run did not see typed, is counted as
# unsplit, and the three add up to typed. Without the file gamma is null
# with the reason, and never zero.
require "json"
require "fileutils"
require "optparse"
require "set"

module Slots
  VERSION = 1
  NO_GAMMA = "the run has no split of the typed methods by the hypotheses they stand on (gamma_split.rb)"
  UNSPLIT = "Only method results are split, so typed parameters and instance variables are unsplit, and unconditional is an upper bound while query method types from the registry, which stand on a premise no hypothesis names yet, are being fixed."

  # A rule that refuses a slot on its own, by the reason's text. The name is
  # what the public page prints.
  RULES = [
    [/checker read no def of it/, "def the checker does not read (define_method, unread file)"],
    [/instance_variable_set at /, "instance_variable_set on an object the checker does not follow"],
    [/a local it reads is written again/, "local written again in a block, loop, or rescue"],
    [/attribute reader of @\w+, for which sigfactory decides no type/, "attribute reader with no decided variable type"],
    [/the helper \S+ writes it on the view/, "instance variable a helper writes on the view"],
    [/renders a template the text does not name/, "render of a template the text does not name"],
    [/renders \S+ outside an action/, "render outside an action"],
    [/a render sigfactory cannot read may run/, "render sigfactory cannot read"],
    [/could not resolve the call at/, "unresolved call that may reach the method"],
    [/does not keep the keys of this hash/, "hash whose keys the checker drops"],
    [/a module writes it/, "instance variable a module writes"],
    [/written outside an instance method/, "instance variable written outside an instance method"],
    [/mutable array is untyped/, "mutable array the checker widens"],
[/may replace it/, "method a dynamic definition may replace"],
[/names it, and something may call it by that name/, "method a symbol names, which something may call"],
[/can end before it writes @\w+/, "action that can end before it writes the variable"],
[/runs the action \S+ too/, "view that several actions run"],
[/renders \S+ from its code/, "partial rendered from controller code"],
[/inherits from \S+, whose code may build it/, "class a library may build"],
[/a call of send at .* names its method at run time/, "send of a computed name"],
[/may write any instance variable by a name/, "instance variable written by a computed name"],
[/a template writes it too/, "instance variable a template writes too"],
[/overrides \S+, whose result a signature/, "override of a method a signature types"],
[/attribute writer on \S+ can store other values/, "attribute writer that may store other values"],
  ].freeze

  # A reason that names what the slot lost its type to.
  LINKS = [
    /\A(\S+) leaves (@\w+) untyped/,
    /which stays untyped: .*first unknown: `([^`]+)`/,
    /it calls \S+ on (@\w+), which stays untyped/,
    /attribute reader of (@\w+), which stays untyped/,
    /because the result of `([^`]+)`/,
    /because the receiver `([^`]+)`/,
    /first unknown: `([^`]+)`/,
  ].freeze

  # A reason that says the value is untyped and names nothing to follow.
  UNNAMED = [
    [/value passed at \S+ is untyped/, "argument the checker typed untyped at a call"],
    [/value written at \S+ is untyped/, "value written that the checker typed untyped"],
    [/is untyped \(the def at/, "body value the checker typed untyped"],
  ].freeze

  Slot = Struct.new(:kind, :owner, :name, :method, :typed, :reason, :singleton, keyword_init: true)

  def self.slots(results)
    methods = results.fetch("methods", []).map { Slot.new(kind: "results", owner: _1["owner"], name: _1["name"], singleton: _1["singleton"] == true, typed: typed?(_1), reason: _1["reason"]) }
    params = results.fetch("parameters", []).map { Slot.new(kind: "parameters", owner: _1["owner"], name: _1["parameter"], method: _1["method"], typed: typed?(_1), reason: _1["reason"]) }
    ivars = results.fetch("variables", []).map { Slot.new(kind: "ivars", owner: _1["owner"], name: _1["name"], typed: typed?(_1), reason: _1["reason"]) }
    methods + params + ivars
  end

  def self.typed?(row) = !row["type"].nil? && row["type"] != "untyped"

  # The cause a reason names itself, or the name it lost its type to.
  def self.read(reason)
    text = reason.to_s
    RULES.each { |pattern, name| return [:cause, name] if text.match?(pattern) }
    LINKS.each do |pattern|
      m = text.match(pattern) or next
      return m.size > 2 ? [:name, m[2], "::#{m[1].delete_prefix("::")}"] : [:name, m[1], nil]
    end
    UNNAMED.each { |pattern, name| return [:cause, name] if text.match?(pattern) }
    [:cause, "other: #{text.gsub(/`[^`]*`/, "`…`").gsub(/\S+\.(rb|erb):\d+/, "…").gsub(/\d+/, "N")[0, 80]}"]
  end

  # The name an expression's type was lost at: the last method of a chain,
  # or the variable itself.
  def self.last_name(expression)
    expression.strip.split(/\.|&\./).last.to_s[/\A@?\w+[?!]?/] || expression
  end

  def self.report(results, split = nil, ledger = nil)
    all = slots(results)
    untyped = all.reject(&:typed)
    methods = Hash.new { |h, k| h[k] = [] }
    all.each { methods[_1.name] << _1 if _1.kind == "results" }
    ivars = all.select { _1.kind == "ivars" }.to_h { [[_1.owner, _1.name], _1] }
    links = {}
    direct = {}
    untyped.each do |slot|
      kind, value, owner = read(slot.reason)
      owner ||= slot.owner
      if kind == :cause
        direct[slot] = value
        next
      end
      name = last_name(value)
      targets =
        if name.start_with?("@")
          [ivars[[owner, name]]].compact
        else
          found = methods[name]
          same = found.select { _1.owner == owner }
          same.empty? ? found : same
        end
      targets = targets.reject { _1.equal?(slot) }
      if targets.empty?
        direct[slot] = name.start_with?("@") ? "instance variable read before any write the checker follows" : "library method with no type: #{name}"
      elsif targets.all?(&:typed)
        direct[slot] = "value lost after a call to a typed method"
      else
        links[slot] = targets.reject(&:typed)
      end
    end
if ledger
  ids = untyped.to_h { [id(_1), _1] }
  untyped.each do |slot|
    next if RULES.any? { |pattern, _| slot.reason.to_s.match?(pattern) }

    ups = ledger.fetch(id(slot), []).filter_map { ids[_1] }.reject { _1.equal?(slot) }
    next if ups.empty?

    direct.delete(slot)
    links[slot] = ups
  end
end
    memo = {}
    causes_of = lambda do |slot, seen|
      return memo[slot] if memo.key?(slot)
      return Set["cycle between untyped slots"] if seen.include?(slot)

      found = direct.key?(slot) ? Set[direct[slot]] : links.fetch(slot).map { causes_of.(_1, seen | [slot]) }.reduce(Set.new, :|)
      memo[slot] = found
    end
    counts = Hash.new { |h, k| h[k] = { "untyped" => 0, "freed_alone" => 0 } }
    untyped.each do |slot|
      found = causes_of.(slot, Set.new)
      found.each { counts[_1]["untyped"] += 1 }
      counts[found.first]["freed_alone"] += 1 if found.size == 1
    end
    by_kind = %w[results parameters ivars].to_h do |kind|
      of = all.select { _1.kind == kind }
      [kind, { "total" => of.size, "typed" => of.count(&:typed) }]
    end
    {
      "version" => VERSION,
      "total" => all.size,
      "typed" => all.count(&:typed),
      "by_kind" => by_kind,
      "gamma" => split && gamma(all, split),
      "causes" => counts.sort_by { |name, c| [-c["freed_alone"], -c["untyped"], name] }.map { |name, c| { "cause" => name, **c } },
      "estimate" => ledger ? "causes follow the untyped slots each def reads, as the rounds ledger records them" : "causes follow the names in each reason's text, matched by owner and then across the app",
      "reasons" => { "gamma" => split ? UNSPLIT : NO_GAMMA },
    }
  end

  # The id the rounds ledger (SIGFACTORY_LEDGER=1, .sigfactory/ledger.tsv)
  # gives a slot.
  def self.id(slot)
    case slot.kind
    when "results" then "m:#{slot.owner}#{slot.singleton ? "." : "#"}#{slot.name}"
    when "ivars" then "v:#{slot.owner}#{slot.name}"
    else "p:#{slot.owner}##{slot.method}(#{slot.name})"
    end
  end

  # Each row's deps, from the ledger's text.
  def self.ledger(text)
    text.lines(chomp: true).drop(1).to_h do |line|
      id, _layer, _assumes, deps = line.split("\t", -1)
      [id, deps.to_s.split(",")]
    end
  end

  def self.gamma(all, split)
    unconditional = split.dig("methods", "unconditional").to_set
    conditional = split.dig("methods", "conditional").map { _1.fetch("method") }.to_set
    typed = all.select(&:typed)
    keys = typed.select { _1.kind == "results" }.map { "#{_1.owner}#{_1.singleton ? "." : "#"}#{_1.name}" }
    u = keys.count { unconditional.include?(_1) }
    c = keys.count { conditional.include?(_1) }
    { "unconditional" => u, "conditional" => c, "unsplit" => typed.size - u - c }
  end

  def self.tsv(report, roles = {})
    lines = ["cause\tuntyped\tfreed_alone\trole"]
    report["causes"].each { lines << [_1["cause"], _1["untyped"], _1["freed_alone"], roles[_1["cause"]].to_s].join("\t") }
    "#{lines.join("\n")}\n"
  end
end

if $PROGRAM_NAME == __FILE__
  roles = {}
  split = nil
  ledger = nil
  OptionParser.new do |o|
    o.banner = "usage: ruby verification/targets/slots.rb RESULTS_JSON OUTPUT_FOLDER [--ledger LEDGER_TSV] [--gamma SPLIT_JSON] [--roles FILE]"
    o.on("--ledger FILE") { |file| ledger = Slots.ledger(File.read(file)) }
    o.on("--gamma FILE") { |file| split = JSON.parse(File.read(file)) }
    o.on("--roles FILE") { |file| File.readlines(file, chomp: true).each { cause, role = _1.split("\t", 2); roles[cause] = role.to_s } }
  end.parse!(ARGV)
  abort "usage: ruby verification/targets/slots.rb RESULTS_JSON OUTPUT_FOLDER [--ledger LEDGER_TSV] [--gamma SPLIT_JSON] [--roles FILE]" unless ARGV.size == 2
  results, out = ARGV
  report = Slots.report(JSON.parse(File.read(results)), split, ledger)
  FileUtils.mkdir_p(out)
  File.write(File.join(out, "slots.json"), "#{JSON.pretty_generate(report)}\n")
  File.write(File.join(out, "slots.tsv"), Slots.tsv(report, roles))
  puts "#{report["typed"]}/#{report["total"]} slots typed; #{report["causes"].size} causes"
end
