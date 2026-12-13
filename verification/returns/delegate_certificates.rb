# frozen_string_literal: true

# Reconstruct positional counts from the trace, independently of the
# reported minimum. Both a missing result and an extra result fail closed.
require "json"

def shape(params)
  kinds = params.map(&:first)
  return if kinds.any? { !%w[req opt rest block].include?(_1) }
  before = kinds.index { _1 != "req" } || kinds.size
  [before, kinds.count("opt"), kinds.include?("rest"), kinds.drop(before).count("req")]
end

root = ARGV.fetch(0)
rows = JSON.parse(File.read("#{root}/dynamic_trace.json")).fetch("rows").select { _1.fetch("kind") == "delegate" }
results = JSON.parse(File.read("#{root}/delegates.json")).fetch("results")
raise unless rows.size == results.size
lines = ["import Delegates", "open Sigfactory Sigfactory.Delegates"]
rows.zip(results).each_with_index do |(row, result), index|
  raise unless row.fetch("key") == result.fetch("key")
  target = row["target"] && shape(row["target"].fetch("parameters"))
  wrapper = row.fetch("wrapper").fetch("parameters")
  forward = wrapper == [%w[rest *], %w[keyrest **], %w[block &]]
  unless target && (forward || (shape(wrapper) == [1, 0, false, 0] && target == shape(wrapper)))
    raise unless result.fetch("reason") && !result.key?("shape")
    next
  end
  raise unless target == result.fetch("shape")
  t = "⟨#{target.join(', ')}⟩"
  w = forward ? "forward" : t
  lines << "theorem safe_#{index} : ∀ n, Accepts #{t} n → Through #{w} #{t} n := (inclusion _ _ _).mpr (by decide)"
  n = result.fetch("first_rejected")
  if n.nil?
    lines << "theorem same_#{index} : Compatible #{w} #{t} := (correct _ _).mp (by decide)"
  else
    raise unless forward && Integer === n && n >= 0
    lines << "theorem gap_#{index} : ¬ Through forward #{t} #{n} ∧ ∀ k < #{n}, Through forward #{t} k := firstRejected (by decide)"
  end
end
File.write("#{root}/DelegateChecks.lean", lines.join("\n") + "\n")
