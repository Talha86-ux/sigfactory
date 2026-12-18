# frozen_string_literal: true

# Follows each untyped result of an app's own method to its root: the first
# place the reason names that is not another of the app's untyped methods.
# A reason names a call by its method name only, so a name that several of
# the app's methods share is followed to each of them, and the root counts
# once per method that started the walk. This is a research count for
# choosing the next axiom; it reads JSON only and changes nothing.
#
#   ruby roots.rb <facts.json> <results.json> [--list]
#
# The kinds: "call NAME" (a call whose result is untyped), "receiver NAME"
# (an untyped receiver: a local, an instance variable, super), "body" (the
# body's own form), "no def", "attribute reader", "override", "block",
# "other". --list prints each method with its root.
require "json"
require_relative "derived"

module Roots
  module_function

  def step(reason)
    return ["no def", nil] if reason.nil? || reason.include?("the checker read no def")
    return ["call", Regexp.last_match(1)] if reason =~ /because the result of `([^`]+)` on line/
    return ["receiver", Regexp.last_match(1)] if reason =~ /because the receiver `([^`]+)` on line/
    return ["attribute reader", reason[/@\w+/]] if reason.include?("attribute reader")
    return ["override", reason[/overrides (\S+),/, 1]] if reason.include?("it overrides")
    return ["block", nil] if reason.include?("defined in a block")
    return ["body", reason[/ is (void|self)/, 1] || "untyped value"] if reason.include?("the value its body ends with")

    ["other", reason[0, 60]]
  end

  def roots(facts, results)
    table = Derived.slots(facts, results)
    untyped = table.reject { _2["result"] }
    by_name = untyped.keys.group_by { _1[2] }
    memo = {}
    walk = lambda do |key, seen|
      return memo[key] if memo.key?(key)
      kind, name = step(untyped.fetch(key)["reason"])
      found =
        if kind == "call" && (nexts = by_name[name]) && !(nexts - seen).empty?
          (nexts - seen).flat_map { walk.call(_1, seen + [key]) }.uniq
        else
          [[kind, name]]
        end
      memo[key] = found
    end
    untyped.keys.to_h { [_1, walk.call(_1, [])] }
  end
end

if $PROGRAM_NAME == __FILE__
  facts = JSON.parse(File.read(ARGV.fetch(0)))
  roots = Roots.roots(facts, JSON.parse(File.read(ARGV.fetch(1))))
  if ARGV.include?("--list")
    roots.each { |key, found| puts "#{key[0]}#{key[1] ? "." : "#"}#{key[2]}\t#{found.map { _1.compact.join(" ") }.join(" | ")}" }
  else
    puts "#{roots.size} untyped results"
    roots.values.flatten(1).tally.sort_by { -_2 }.first(60).each { puts "#{_2}\t#{_1.compact.join(" ")}" }
  end
end
