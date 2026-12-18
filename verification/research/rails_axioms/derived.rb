# frozen_string_literal: true

# Counts the types sigfactory derives for an app's own methods, from the
# decisions of one run (.sigfactory/results.json) and the methods the
# booted app defines (.sigfactory/facts.json). It counts the slots of each
# method the app's own files define: its result and each parameter. A slot
# is derived when the run decided a type for it; every other slot counts
# as not derived, also where the run made no decision at all (a public
# method's parameters), so the denominator is every slot.
#
#   ruby derived.rb <facts.json> <results.json> [<results.json of a base run>]
#
# With a base run it also prints the difference and each method whose slots
# changed. It reads JSON only.
require "json"

module Derived
  module_function

  # [owner, singleton, name] => { "result" => bool, "params" => { name => bool } }
  def slots(facts, results)
    returns = {}
    results.fetch("methods").each do |m|
      returns[[m.fetch("owner"), m.fetch("singleton"), m.fetch("name")]] = m
    end
    params = {}
    results.fetch("parameters").each do |p|
      (params[[p.fetch("owner"), p.fetch("method")]] ||= {})[p.fetch("parameter")] = p
    end
    table = {}
    facts.fetch("namespaces").each do |namespace|
      owner = "::#{namespace.fetch("name")}"
      namespace.fetch("defined_methods").each do |method|
        key = [owner, method.fetch("singleton"), method.fetch("name")]
        decided = returns[key]
        names = method.fetch("parameters").filter_map { _1[1] if _1[0] != "block" }
        # A class method decision names it `self.name` (SIGFACTORY_CLASS_METHODS).
        given = params[[owner, method.fetch("singleton") ? "self.#{method.fetch("name")}" : method.fetch("name")]] || {}
        table[key] = {
          "result" => !decided.nil? && !decided["type"].nil?,
          "reason" => decided&.fetch("reason", nil),
          "params" => names.to_h { |name| [name.to_s, !given.dig(name.to_s, "type").nil?] }
        }
      end
    end
    table
  end

  def summary(table)
    slots = table.values.sum { 1 + _1["params"].size }
    derived = table.values.sum { (_1["result"] ? 1 : 0) + _1["params"].values.count(true) }
    full = table.values.count { _1["result"] && _1["params"].values.all? }
    partial = table.values.count { !(_1["result"] && _1["params"].values.all?) && (_1["result"] || _1["params"].values.any?) }
    { "methods" => table.size, "full" => full, "partial" => partial, "none" => table.size - full - partial,
      "slots" => slots, "derived" => derived, "results" => table.values.count { _1["result"] },
      "params" => table.values.sum { _1["params"].size }, "derived_params" => table.values.sum { _1["params"].values.count(true) } }
  end

  # The first clause of a reason, with names and places taken out, so
  # reasons of one kind count together.
  def cause(reason)
    return "no decision" if reason.nil?
    reason[/because (.*?)(?: \(|,|\z)/, 1].to_s.gsub(/`[^`]*`/, "_").gsub(/line \d+/, "line _")[0, 90]
  end
end

if $PROGRAM_NAME == __FILE__
  facts = JSON.parse(File.read(ARGV.fetch(0)))
  after = Derived.slots(facts, JSON.parse(File.read(ARGV.fetch(1))))
  s = Derived.summary(after)
  puts "| | count |", "| --- | ---: |"
  s.each { puts "| #{_1} | #{_2} |" }
  puts "rate: #{(100.0 * s["derived"] / s["slots"]).round(1)}% of slots, #{(100.0 * s["full"] / s["methods"]).round(1)}% of methods fully typed"
  causes = after.values.reject { _1["result"] }.map { Derived.cause(_1["reason"]) }.tally.sort_by { -_2 }.first(12)
  puts "", "untyped results by cause:"
  causes.each { puts "  #{_2}  #{_1}" }
  if (base_path = ARGV[2])
    before = Derived.slots(facts, JSON.parse(File.read(base_path)))
    b = Derived.summary(before)
    puts "", "| | base | after | diff |", "| --- | ---: | ---: | ---: |"
    s.each_key { puts "| #{_1} | #{b[_1]} | #{s[_1]} | #{s[_1] - b[_1]} |" }
    puts "", "changed methods:"
    after.each do |key, slot|
      old = before[key]
      next if old == slot
      puts "  #{key[0]}#{key[1] ? "." : "#"}#{key[2]}: result #{old["result"]}->#{slot["result"]}, params #{old["params"].values.count(true)}->#{slot["params"].values.count(true)}"
    end
  end
end
