# frozen_string_literal: true

require "test_helper"

load File.expand_path("../bin/review-pending", __dir__)

# bin/review-pending stops a release while a merged change waits for its
# review, so it must find each open review issue, name the change it refers
# to once with its merge commit, and fail loudly when GitHub does not answer.
class ReviewPendingToolTest < Minitest::Test
  def with_answers(answers)
    asked = []
    original = ReviewPending.method(:gh)
    ReviewPending.define_singleton_method(:gh) do |*args|
      asked << args
      key = args.first
      answers.fetch(answers.keys.find { key.include?(_1) }) { raise "unexpected #{args.inspect}" }
    end
    yield asked
  ensure
    ReviewPending.define_singleton_method(:gh, original)
  end

  def issue(number, body, created = "2026-12-19T12:00:00Z") = { "number" => number, "title" => "i#{number}", "body" => body, "html_url" => "i#{number}", "created_at" => created }

  def test_both_reviews_of_one_change_make_one_row_and_a_commit_counts_too
    sha = "a" * 40
    answers = {
      "queue%3A%20soundness" => [issue(20, "Refs #5\n\ntext"), issue(22, "Refs #{sha}\n\ntext"), { "number" => 9, "pull_request" => {} }],
      "queue%3A%20runtime" => [issue(21, "Refs #5\n\ntext")],
      "pulls/5" => { "title" => "t5", "merged_at" => "2026-12-19T10:00:00Z", "merge_commit_sha" => "b5", "html_url" => "u5" }
    }
    with_answers(answers) do
      rows = ReviewPending.pending("o/r")
      assert_equal [5, 22], rows.map { _1["number"] }
      assert_equal [["queue: soundness", "queue: runtime"], [20, 21], "b5"], rows.first.values_at("labels", "issues", "merge_commit_sha")
      assert_equal sha, rows.last["merge_commit_sha"]
    end
  end

  def test_a_failed_request_raises
    error = assert_raises(RuntimeError) { ReviewPending.gh("repos/meganemura/sigfactory/no-such-endpoint-for-test") }
    assert_match(/gh api/, error.message)
  rescue Errno::ENOENT
    skip "gh is not installed"
  end

  def test_age_reads_minutes_then_hours
    now = Time.parse("2026-12-19T12:00:00Z")
    assert_equal "45m", ReviewPending.age("2026-12-19T11:15:00Z", now)
    assert_equal "3h05m", ReviewPending.age("2026-12-19T08:55:00Z", now)
  end
end
