# frozen_string_literal: true

require "test_helper"
require "time"
require "uri"
require "tmpdir"
require "fileutils"

load File.expand_path("../bin/queue", __dir__)

# bin/queue lets agents share a list of work on GitHub, so two
# agents must never both hold one item, a claim must run out when its agent
# stops, and only the holder may finish the item.
class QueueToolTest < Minitest::Test
  T0 = Time.parse("2026-12-19T12:00:00Z")

  def marker(event, by, at, till = nil)
    data = { "event" => event, "by" => by, "at" => at.utc.iso8601 }
    data["until"] = till.utc.iso8601 if till
    { "id" => rand(1_000_000), "body" => "<!-- bin/queue #{JSON.generate(data)} -->\ntext" }
  end

  def test_the_earlier_of_two_claims_holds_the_item
    comments = [marker("claim", "a", T0, T0 + 3600), marker("claim", "b", T0 + 1, T0 + 3601)]
    assert_equal "a", WorkQueue.holder(comments, T0 + 60).by
  end

  def test_a_claim_runs_out_and_another_agent_may_take_it
    comments = [marker("claim", "a", T0, T0 + 3600)]
    assert_nil WorkQueue.holder(comments, T0 + 3601)
    comments << marker("claim", "b", T0 + 4000, T0 + 7600)
    assert_equal "b", WorkQueue.holder(comments, T0 + 4001).by
  end

  def test_done_by_the_holder_frees_the_item_and_done_by_another_does_not
    comments = [marker("claim", "a", T0, T0 + 3600), marker("done", "b", T0 + 10)]
    assert_equal "a", WorkQueue.holder(comments, T0 + 20).by
    comments << marker("done", "a", T0 + 30)
    assert_nil WorkQueue.holder(comments, T0 + 40)
  end

  def test_the_holder_extends_its_own_claim
    comments = [marker("claim", "a", T0, T0 + 600), marker("claim", "a", T0 + 300, T0 + 3900)]
    assert_equal T0 + 3900, WorkQueue.holder(comments, T0 + 1000).until
  end

  def test_comments_without_a_marker_count_for_nothing
    comments = [{ "id" => 1, "body" => "LGTM" }, { "id" => 2, "body" => "<!-- bin/queue {bad -->" }]
    assert_nil WorkQueue.holder(comments, T0)
  end

  def test_a_queue_is_named_and_reads_issues
    assert_equal({ issues: ["queue: soundness"] }, WorkQueue.queue("soundness"))
    assert_equal({ issues: ["queue: soundness", "queue: runtime"] }, WorkQueue.queue("review"))
    assert_equal({ issues: ["queue: contract"] }, WorkQueue.queue("contract"))
    assert_raises(ArgumentError) { WorkQueue.queue("queue: x") }
  end

  # A fake GitHub that keeps the comments and labels of one item.
  def with_github(comments: [], labels: [])
    asked = []
    original = WorkQueue.method(:gh)
    WorkQueue.define_singleton_method(:gh) do |*args|
      asked << args
      path = args.find { _1.start_with?("repos/") }
      method = args[args.index("-X") + 1] if args.include?("-X")
      body = args.find { _1.start_with?("body=") }&.delete_prefix("body=")
      case [method, path]
      in [nil, %r{/comments\?}] then comments.dup
      in ["POST", %r{/comments\z}]
        posted = { "id" => comments.size + 100, "body" => body }
        comments << posted
        posted
      in ["DELETE", %r{issues/comments/(\d+)}] then comments.reject! { _1["id"] == Regexp.last_match(1).to_i } && nil
      in ["POST", %r{/labels\z}] then labels << args.find { _1.start_with?("labels[]=") }.delete_prefix("labels[]=")
      in ["DELETE", %r{/labels/(.+)\z}] then labels.delete(URI.decode_www_form_component(Regexp.last_match(1))) && []
      in ["PATCH", _] then labels << :closed
      end
    end
    yield comments, labels, asked
  ensure
    WorkQueue.define_singleton_method(:gh, original)
  end

  def test_claim_posts_a_marker_and_the_label
    with_github do |comments, labels|
      held = WorkQueue.claim("o/r", 7, by: "r6", minutes: 30, now: T0)
      assert_equal "r6", held.by
      assert_equal T0 + 1800, held.until
      assert_match(/Taken by r6 until 2026-12-19T12:30Z/, comments.last["body"])
      assert_equal ["claimed"], labels
    end
  end

  def test_claim_refuses_an_item_someone_else_holds
    with_github(comments: [marker("claim", "r7", T0, T0 + 3600)]) do |comments|
      error = assert_raises(WorkQueue::Taken) { WorkQueue.claim("o/r", 7, by: "r6", now: T0 + 60) }
      assert_match(/held by r7 until 2026-12-19T13:00Z/, error.message)
      assert_equal 1, comments.size
    end
  end

  def test_a_claim_on_a_held_item_posts_nothing
    with_github do |comments, labels|
      comments << marker("claim", "r7", T0, T0 + 3600)
      error = assert_raises(WorkQueue::Taken) { WorkQueue.claim("o/r", 7, by: "r6", now: T0 - 1) }
      assert_match(/held by r7/, error.message)
      assert_equal ["r7"], WorkQueue.events(comments).map { _1["by"] }
      assert_empty labels
    end
  end

  def test_a_claim_that_loses_the_race_after_posting_is_withdrawn
    rival = marker("claim", "r7", T0, T0 + 3600)
    with_github do |comments, labels|
      original = WorkQueue.method(:comment)
      WorkQueue.define_singleton_method(:comment) do |*args, **kw|
        comments << rival # the rival posted first, between our read and our post
        original.call(*args, **kw)
      end
      error = assert_raises(WorkQueue::Taken) { WorkQueue.claim("o/r", 7, by: "r6", now: T0 + 1) }
      assert_match(/taken by r7 at the same moment/, error.message)
      assert_equal ["r7"], WorkQueue.events(comments).map { _1["by"] }
      assert_empty labels
    ensure
      WorkQueue.define_singleton_method(:comment, original)
    end
  end

  def test_done_removes_the_labels_and_only_the_holder_may_finish
    with_github(comments: [marker("claim", "r6", T0, T0 + 3600)], labels: ["claimed", "review: soundness"]) do |comments, labels|
      assert_raises(WorkQueue::Taken) { WorkQueue.finish("o/r", 7, by: "r7", event: "done", now: T0 + 60) }
      WorkQueue.finish("o/r", 7, by: "r6", event: "done", remove: ["review: soundness"], note: "No new hole.", now: T0 + 60)
      assert_empty labels
      assert_match(/Done by r6\. Removed `review: soundness`\.\n\nNo new hole\./, comments.last["body"])
      assert_nil WorkQueue.holder(comments, T0 + 61)
    end
  end

  def test_the_footer_goes_under_the_comment
    with_github do |comments|
      WorkQueue.claim("o/r", 7, by: "r6", now: T0, footer: "---\nfoot")
      assert comments.last["body"].end_with?("\n\n---\nfoot")
    end
  end
  def test_fill_adds_the_library_rows_of_every_table_largest_first
    one = { "causes" => [{ "cause" => "library method with no type: cache", "untyped" => 20, "freed_alone" => 19 },
                         { "cause" => "render outside an action", "untyped" => 99, "freed_alone" => 99 }] }
    two = { "kpi" => { "slots" => { "causes" => [{ "cause" => "library method with no type: cache", "untyped" => 2, "freed_alone" => 2 },
                                                 { "cause" => "library method with no type: params", "untyped" => 30, "freed_alone" => 30 }] } } }
    assert_equal [["params", { "untyped" => 30, "freed_alone" => 30, "tables" => 1 }], ["cache", { "untyped" => 22, "freed_alone" => 21, "tables" => 2 }]],
                 WorkQueue.contract_wants([one, two])
  end

  def test_nearby_contracts_are_the_folders_that_name_the_method
    Dir.mktmpdir do |dir|
      root = File.join(dir, "verification/contracts")
      FileUtils.mkdir_p("#{root}/gems/g/one")
      FileUtils.mkdir_p("#{root}/gems/g/two")
      File.write("#{root}/README.md", "Owner#cache")
      File.write("#{root}/gems/g/one/contract.rb", %("Store#cache: 3"))
      File.write("#{root}/gems/g/two/contract.rb", %("Store#cached: 3"))
      assert_equal ["verification/contracts/gems/g/one"], WorkQueue.nearby_contracts("cache", root: root)
    end
  end

  def test_the_contract_issue_names_the_method_and_its_slots
    title, body = WorkQueue.contract_issue("cache", { "untyped" => 22, "freed_alone" => 21, "tables" => 2 }, [])
    assert_equal "Contract wanted: cache", title
    assert_includes body, "22 slots in the measured apps (2 cause tables), 21 of them held by this cause alone."
    assert_includes body, "No contract names `#cache` yet."
  end

  def test_add_opens_an_issue_once_per_title
    issues = [{ "number" => 4, "title" => "Contract wanted: cache", "state" => "closed" }]
    original = WorkQueue.method(:gh)
    WorkQueue.define_singleton_method(:gh) do |*args|
      if args.include?("POST")
        issue = { "number" => 9, "title" => args.find { _1.start_with?("title=") }.delete_prefix("title="), "labels" => args.grep(/\Alabels/) }
        issues << issue
        issue
      else
        issues.dup
      end
    end
    queue = WorkQueue.queue("contract")
    found, fresh = WorkQueue.add("o/r", queue, title: "Contract wanted: cache", body: "b")
    assert_equal [4, false], [found["number"], fresh]
    made, fresh = WorkQueue.add("o/r", queue, title: "Contract wanted: params", body: "b")
    assert_equal [9, true, ["labels[]=queue: contract"]], [made["number"], fresh, made["labels"]]
    assert_raises(ArgumentError) { WorkQueue.add("o/r", WorkQueue.queue("review"), title: "t", body: "b") }
  ensure
    WorkQueue.define_singleton_method(:gh, original)
  end
  def test_a_contributor_without_write_access_still_claims_and_finishes
    with_github(comments: [], labels: []) do |comments|
      original = WorkQueue.method(:gh)
      WorkQueue.define_singleton_method(:gh) do |*args|
        raise "gh api: Resource not accessible by integration (HTTP 403)" if args.any? { _1.include?("/labels") } || args.include?("PATCH")

        original.call(*args)
      end
      _, err = capture_io do
        assert_equal "fork", WorkQueue.claim("o/r", 7, by: "fork", now: T0).by
        WorkQueue.finish("o/r", 7, by: "fork", event: "done", remove: ["review: soundness"], close: true, now: T0 + 60)
      end
      assert_match(/not allowed to label #7 claimed; the comment stands/, err)
      assert_match(/not allowed to close #7/, err)
      assert_nil WorkQueue.holder(comments, T0 + 61)
    ensure
      WorkQueue.define_singleton_method(:gh, original)
    end
  end
  def test_a_token_that_cannot_comment_or_open_an_issue_stops_the_command
    original = WorkQueue.method(:gh)
    WorkQueue.define_singleton_method(:gh) do |*args|
      raise "gh api: Resource not accessible by integration (HTTP 403)" if args.include?("POST")

      []
    end
    error = assert_raises(WorkQueue::NotAllowed) { WorkQueue.claim("o/r", 7, by: "r6", now: T0) }
    assert_match(/may not comment on #7.*stop and tell your user/, error.message)
    error = assert_raises(WorkQueue::NotAllowed) { WorkQueue.add("o/r", WorkQueue.queue("contract"), title: "t", body: "b") }
    assert_match(/may not open an issue/, error.message)
  ensure
    WorkQueue.define_singleton_method(:gh, original)
  end

  def test_the_command_exits_4_when_the_token_cannot_write
    Dir.mktmpdir do |dir|
      gh = File.join(dir, "gh")
      File.write(gh, "#!/bin/sh\ncase \"$*\" in *POST*) echo 'gh: Resource not accessible by integration (HTTP 403)' >&2; exit 1;; *) echo '[]';; esac\n")
      File.chmod(0o755, gh)
      _, err, status = Open3.capture3({ "PATH" => "#{dir}:#{ENV.fetch("PATH")}" }, RbConfig.ruby, "bin/queue", "contract", "claim", "7", "--as", "r6")
      assert_equal 4, status.exitstatus, err
      assert_match(/stop and tell your user/, err)
    end
  end

  def probe_row(base, now, base_type: nil, now_type: nil)
    { "file" => "test/probes/k/cases.rb", "label" => "c", "target" => "Q#get", "checker" => "scarp",
      "base" => { "verdict" => base, "type" => base_type }, "now" => { "verdict" => now, "type" => now_type } }
  end

  def test_a_type_that_appears_or_changes_is_high_risk
    kind, gained, = WorkQueue.risk(probe_changes: [probe_row("untyped", "ok", now_type: "::Integer")], signature_diff: "")
    assert_equal ["high", 1], [kind, gained.size]
    kind, = WorkQueue.risk(probe_changes: [probe_row("ok", "HOLE", base_type: "::Integer", now_type: "::String")], signature_diff: "")
    assert_equal "high", kind
  end

  def test_a_type_that_only_goes_away_is_medium_risk
    kind, gained, lost = WorkQueue.risk(probe_changes: [probe_row("ok", "untyped", base_type: "::Integer")], signature_diff: "")
    assert_equal ["medium", 0, 1], [kind, gained.size, lost.size]
  end

  def test_no_change_of_type_asks_for_no_review
    kind, = WorkQueue.risk(probe_changes: [probe_row("error", "untyped")], signature_diff: "")
    assert_nil kind
  end

  def test_the_fixture_signatures_count_too
    diff = <<~DIFF
      --- a/test/fixture/shop/sig/sigfactory/order.rbs
      +++ b/test/fixture/shop/sig/sigfactory/order.rbs
      -  def total: () -> untyped
      +  def total: () -> ::Integer
    DIFF
    assert_equal "high", WorkQueue.risk(probe_changes: [], signature_diff: diff).first
    assert_equal "medium", WorkQueue.risk(probe_changes: [], signature_diff: diff.tr("-+", "+-").sub("+++", "---").sub("---", "+++")).first
  end

  def test_a_missing_probe_file_reads_as_a_gained_type
    assert_equal "high", WorkQueue.risk(probe_changes: [{ "file" => "x.json", "label" => "no probe changes file", "now" => { "verdict" => "ok" } }], signature_diff: "").first
  end
  def test_a_high_risk_change_opens_a_soundness_and_a_runtime_issue_that_refer_to_it
    made = []
    original = WorkQueue.method(:add)
    WorkQueue.define_singleton_method(:add) { |_repo, queue, title:, body:| made << [queue, title, body]; [{ "number" => made.size }, true] }
    WorkQueue.open_reviews("o/r", { "number" => 5, "title" => "Type x" }, "high", gained: ["case: untyped -> ::Integer"])
    assert_equal [["queue: soundness"], ["queue: runtime"]], made.map(&:first).map { _1[:issues] }
    assert_equal "Soundness review of #5: Type x", made.first[1]
    assert made.all? { _1[2].start_with?("Refs #5\n") }
    assert_includes made.first[2], "- `case: untyped -> ::Integer`"
  ensure
    WorkQueue.define_singleton_method(:add, original)
  end
end
