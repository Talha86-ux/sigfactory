# frozen_string_literal: true

require "test_helper"

load File.expand_path("../bin/review-pending", __dir__)

# bin/review-pending stops a release while a merged change waits for its
# review, so it must find each labelled pull request once, only after the
# release, and fail loudly when GitHub does not answer.
class ReviewPendingToolTest < Minitest::Test
  def with_answers(answers)
    asked = []
    original = ReviewPending.method(:gh)
    ReviewPending.define_singleton_method(:gh) do |*args|
      asked << args
      key = args.find { _1.start_with?("q=") } || args.first
      answers.fetch(answers.keys.find { key.include?(_1) }) { raise "unexpected #{args.inspect}" }
    end
    yield asked
  ensure
    ReviewPending.define_singleton_method(:gh, original)
  end

  def item(number, labels) = { "number" => number, "title" => "t#{number}", "labels" => labels.map { { "name" => _1 } }, "html_url" => "u#{number}" }

  def test_a_pull_request_with_both_labels_is_listed_once_after_the_release
    answers = {
      "releases" => [{ "tag_name" => "v1.0.0" }],
      "commits/v1.0.0" => { "commit" => { "committer" => { "date" => "2026-12-13T12:00:00Z" } } },
      %(label:"review: soundness") => { "items" => [item(5, ["review: soundness", "review: runtime"]), item(3, ["review: soundness"])] },
      %(label:"review: runtime") => { "items" => [item(5, ["review: soundness", "review: runtime"])] },
      "pulls/5" => { "merged_at" => "2026-12-19T10:00:00Z", "merge_commit_sha" => "b" },
      "pulls/3" => { "merged_at" => "2026-12-19T09:00:00Z", "merge_commit_sha" => "a" }
    }
    with_answers(answers) do |asked|
      tag, since = ReviewPending.last_release("o/r")
      rows = ReviewPending.pending("o/r", since)
      assert_equal "v1.0.0", tag
      assert_equal [3, 5], rows.map { _1["number"] }
      assert_equal ["review: soundness", "review: runtime"], rows.last["labels"]
      assert(asked.any? { |args| args.any? { _1.include?("merged:>2026-12-13T12:00:00Z") } })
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
