# frozen_string_literal: true

# Which assertions the contract types as returning true: those whose body
# ends in `true`, or in a tail call to one that does, read from the
# candidates and the plain aliases that the evidence blocks of the
# contract derived. The contract writes them, and the conformance runs
# them, so both take the list from here.
#
# Boundary: plain Ruby over the evidence of the plan, with no gem. The
# conformance requires this file in a child Ruby that holds only the
# locked gems.

module Contracts
  module AssertionTails
    # The collection assertions have their own, narrower signatures in
    # contracts/gems/minitest/assertion_calls; a second definition here would clash.
    CALL_CONTRACTS = %i[assert_match assert_empty assert_includes assert_no_match].freeze

    # The assertions of Minitest and of Active Support, by name, each with
    # its line, its number of required arguments, and the method its tail
    # calls (`true` for none). The evidence rows have symbol keys.
    def self.typed(minitest, rails, aliases)
      mt = resolve(minitest, {})
      own = resolve(rails, mt)
      own.merge!(resolve_aliases(aliases, mt.merge(own)))
      [mt, own].each { |rows| CALL_CONTRACTS.each { rows.delete(_1) } }
      [mt, own]
    end

    # The candidates whose tail reaches true, with the method each calls,
    # in the order the tail calls resolve.
    def self.resolve(candidates, known)
      results = {}
      loop do
        size = results.size
        candidates.each do |row|
          name = row.fetch(:name).to_sym
          next if results.key?(name)
          via = row.fetch(:ends)
          next unless via == "true" || known.key?(via.to_sym) || results.key?(via.to_sym)
          results[name] = { line: row.fetch(:line), arity: row.fetch(:arity), via: }
        end
        break if results.size == size
      end
      results
    end

    # An alias of a known assertion runs the same body, so it is one more
    # tail call to it.
    def self.resolve_aliases(rows, known)
      rows.each_with_object({}) do |row, found|
        target = known[row.fetch(:old).to_sym]
        found[row.fetch(:name).to_sym] = { line: row.fetch(:line), arity: target[:arity], via: row.fetch(:old) } if target
      end
    end
  end
end
