# frozen_string_literal: true

require "test_helper"
require "open3"
require "tmpdir"

# bin/typediff is the research tool that says what a change does to the
# types written for one project. A row that gained or lost its type must
# land in its section, and the untyped must count together by the rule
# that keeps them, whatever place or name the reason holds.
class TypediffToolTest < Minitest::Test
  TOOL = File.expand_path("../bin/typediff", __dir__)

  def results(dir, name, methods)
    path = File.join(dir, name)
    rows = methods.map { |key, (type, reason)| { "owner" => "::Q", "name" => key, "singleton" => false, "type" => type, "reason" => reason } }
    File.write(path, JSON.generate("methods" => rows, "variables" => [], "parameters" => []))
    path
  end

  def test_sections_and_reason_families
    Dir.mktmpdir do |dir|
      before = results(dir, "before.json", "a" => [nil, "define_method at lib/q.rb:3 may replace it"], "b" => ["::Integer", nil], "c" => ["::String", nil])
      after = results(dir, "after.json", "a" => ["::Integer", nil], "b" => [nil, "public_send of a computed name at lib/q.rb:9 may replace it"],
                                         "c" => ["::String | nil", nil])
      out, status = Open3.capture2e(RbConfig.ruby, TOOL, before, after)
      assert status.success?, out
      assert_match(/^methods    typed 2\/3 -> 2\/3 \(\+1 -1, 1 changed\)$/, out)
      assert_match(/^gained a type \(1\):\n  method ::Q#a: ::Integer$/, out)
      assert_match(/^lost its type \(1\):\n  method ::Q#b: was ::Integer; public_send of a computed name at lib\/q.rb:9 may replace it$/, out)
      assert_match(/^changed type \(1\):\n  method ::Q#c: ::String -> ::String \| nil$/, out)
      assert_match(/^    1  public_send of a computed name at …:N may replace it$/, out)

      out, status = Open3.capture2e(RbConfig.ruby, TOOL, "--names", before, after)
      assert status.success?, out
      assert_equal "Q#a,Q#b,Q#c\n", out

      out, status = Open3.capture2e(RbConfig.ruby, TOOL, "--reasons", after)
      assert status.success?, out
      assert_match(/^1 untyped of 3$/, out)
    end
  end
end
