# frozen_string_literal: true

# A ticket sorts the unresolved calls by cause from this file, so every
# such call must be there, marked with the renames it refused, and the two
# checkers' lists must line up by place.
require "minitest/autorun"
require_relative "unresolved_calls"

class UnresolvedCallsTest < Minitest::Test
  def call(name, line, kind, receiver: "::Parcel")
    { "method_name" => name, "start" => { "line" => line, "column" => 4 }, "kind" => kind, "receiver_type" => receiver }
  end

  def document(*calls) = { "files" => [{ "path" => "app/models/parcel.rb", "calls" => calls }, { "path" => "sig/parcel.rbs" }] }

  def test_only_calls_that_did_not_resolve_are_kept
    rows = UnresolvedCalls.rows(document(call("label", 3, "typed"), call("weight", 4, "untyped"),
                                         call("lable", 5, "no_method"), call("ship", 6, "error")))
    assert_equal [["lable", "no_method"], ["ship", "error"]], rows.map { _1.values_at("method_name", "kind") }
    assert_equal [], rows.first["method_decls"]
  end

  def test_a_send_with_no_call_is_counted_apart
    rows = UnresolvedCalls.rows(document(call("lable", 5, "no_method"), call("current_box=", 6, nil, receiver: nil)))
    assert_equal ["lable"], rows.map { _1["method_name"] }
    assert_equal 1, UnresolvedCalls.files(document(call("current_box=", 6, nil, receiver: nil)))["without_call"]
  end

  def test_the_files_say_when_a_checker_typed_none
    read = UnresolvedCalls.files({ "files" => [
      { "path" => "app/models/parcel.rb", "kind" => "ruby", "status" => "error", "diagnostics" => [] },
      { "path" => "app/models/box.rb", "kind" => "ruby", "status" => "unread" },
      { "path" => "sig/parcel.rbs", "kind" => "signature",
        "diagnostics" => [{ "code" => "RBS::DuplicatedDeclaration", "start" => { "line" => 2, "column" => 0 }, "message" => "::Parcel is declared twice\nmore" }] }
    ] })
    assert_equal({ "error" => 1, "unread" => 1 }, read["ruby"])
    assert_equal 1, read["signature_errors"]
    assert_equal [{ "path" => "sig/parcel.rbs", "line" => 2, "code" => "RBS::DuplicatedDeclaration", "message" => "::Parcel is declared twice" }],
                 read["signature_error_list"]
  end

  def test_a_row_names_the_methods_it_refused_and_the_checkers_line_up
    answer = Struct.new(:target, :blockers)
    refused = UnresolvedCalls.refusals([
      answer.new("::Parcel#lable", [{ "path" => "app/models/parcel.rb", "line" => 5, "reason" => "the type checker could not resolve the call (no_method) on ::Parcel" }]),
      answer.new("::Parcel#label", [{ "path" => "app/models/parcel.rb", "line" => 3, "reason" => "the receiver is untyped, so the call may reach ::Parcel#label" }])
    ])
    scarp = UnresolvedCalls.rows(document(call("lable", 5, "no_method"), call("ship", 6, "error")))
    steep = UnresolvedCalls.rows(document(call("lable", 5, "no_method"), call("ship", 6, "no_method"), call("box", 7, "no_method", receiver: "(::Parcel | nil)")))
    report = UnresolvedCalls.report(scarp, steep, refused)
    assert_equal [["::Parcel#lable"], []], report["scarp"].map { _1["blocks"] }
    assert_equal 1, report["refused_methods"]
    assert_equal [], report["only_scarp"]
    assert_equal ["box"], report["only_steep"].map { _1["method_name"] }
    assert_equal [%w[error no_method]], report["other_kind"].map { |a, b| [a["kind"], b["kind"]] }
  end

  def test_without_steep_there_is_no_comparison
    report = UnresolvedCalls.report([], nil, {})
    assert_equal %w[files refused_methods scarp], report.keys.sort
  end
end
