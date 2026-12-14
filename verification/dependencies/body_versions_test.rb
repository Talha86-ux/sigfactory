# frozen_string_literal: true

require "minitest/autorun"
require "prism"
require_relative "body_versions"

class BodyVersionsTest < Minitest::Test
  def digest(source)
    BodyVersions.digest_of(Prism.parse(source).value.compact_child_nodes.first)
  end

  def test_a_comment_or_whitespace_does_not_change_the_body
    commented = digest("def m(x) # note\n  x\nend")
    plain = digest("def m(x)\n  x\nend")
    changed = digest("def m(x)\n  x + 1\nend")
    assert_equal commented, plain
    refute_equal commented, changed
  end

  def test_a_rails_path_names_its_gem
    assert_equal "activerecord", BodyVersions.gem_of("lib/active_record/relation.rb")
    assert_equal "actionpack", BodyVersions.gem_of("lib/action_controller/metal.rb")
    assert_nil BodyVersions.gem_of("lib/rails/dom/testing/assertions.rb")
  end
end
