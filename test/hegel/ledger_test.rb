# frozen_string_literal: true

require "test_helper"
require "hegel"
require "set"
require "sigfactory/ledger"

# A ledger is checked by layer: every dep must sit lower. Rows that read
# each other become a group, and the group must withdraw what the rows
# would have withdrawn by reaching each other: no more, no less.
class LedgerPropertyTest < Minitest::Test
  include Hegel::Syntax::Methods

  def test_layers_fall_along_deps_and_withdrawal_follows_reach
    Hegel.test(test_cases: 80, seed: 11) do |tc|
      count = tc.draw(integers(min_value: 1, max_value: 8))
      ids = (0...count).map { "m:::Box#m#{_1}" }
      reading = ids.to_h { |id| [id, tc.draw(arrays(sampled_from(ids), max_size: 4)).reject { _1 == id }.to_set] }
      assumed = ids.to_h { |id| [id, tc.draw(arrays(sampled_from(%w[h1 h2 h3]), max_size: 2)).to_set] }
      refuted = tc.draw(arrays(sampled_from(%w[h1 h2 h3]), max_size: 2)).to_set
      rows = Sigfactory::Ledger.layered(ids, ids.to_h { [_1, "method"] }, ids.to_h { [_1, "::Integer"] }, ids.to_h { [_1, nil] }, assumed, reading)
      by_id = rows.to_h { [_1.id, _1] }

      rows.each { |row| row.deps.each { assert_operator by_id.fetch(_1).layer, :<, row.layer } }

      withdrawn = Set.new
      rows.sort_by(&:layer).each { |row| withdrawn << row.id if row.assumes.intersect?(refuted.to_a) || row.deps.any? { withdrawn.include?(_1) } }
      ids.each do |id|
        seen = Set[id]
        queue = [id]
        queue.concat(reading.fetch(queue.shift).reject { seen.include?(_1) }.each { seen << _1 }) until queue.empty?
        reaches = seen.any? { assumed.fetch(_1).intersect?(refuted) }
        assert_equal reaches, withdrawn.include?(id), id
      end
    end
  end
end
