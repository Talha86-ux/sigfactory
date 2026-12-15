# frozen_string_literal: true

require "minitest/autorun"
require_relative "tree_digest"

# The digest itself is tested with the gem, which ships it. Here: the
# table the gem ships is the one this Prism would write.
class TreeDigestFormTest < Minitest::Test
  # A new Prism that adds or changes a node type or a field shows here
  # first. The fix is a new form, not an edit of this one: the lock's
  # digests are in tree-1.
  def test_the_form_is_the_one_the_bundles_prism_would_write
    table = TreeDigest.form.fetch("nodes")
    fresh = TreeDigestForm.from_reflection.fetch("nodes")
    lacking = fresh.reject { table[_1] == _2 }.keys
    assert_empty lacking, "node types tree-1 does not know as this Prism reads them: #{lacking.join(', ')}"
    assert_empty table.keys - fresh.keys
  end
end
