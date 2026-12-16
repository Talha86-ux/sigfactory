# frozen_string_literal: true

# The calls the type checker could not resolve on a target: every call in the
# calls JSON whose kind is not `typed` or `untyped` (`no_method`, `error`),
# for scarp (the calls.json renamable.rb wrote) and, with --tydy, for Steep
# (tydy's in-process calls, which read the same checked folder). Each row
# says whether a rename refused on it: tydy refuses a method when a call with
# its name did not resolve. It writes unresolved.json beside the renamable
# output, for a ticket that sorts these calls by cause; nothing here decides
# a cause, because that takes reading the code at each place.
# A call with no kind is a send scarp's typing holds no call for, such as a
# send in a block Steep's rules leave unchecked or the writer of a multiple
# assignment; Steep writes no call there either, so it is counted apart
# (`without_call`) and not as unresolved. The files each checker typed are
# counted by status, with Steep's signature errors, since a checker that
# typed no file resolves every call it never saw.
# Steep reads the checked folder in the app's bundle (--gemfile), with the
# rbs that wrote its signatures: a newer rbs can declare a constant the
# signatures declare too, and Steep then types no file at all.
#   ruby verification/targets/unresolved_calls.rb <rename run folder> <renamable output> [--tydy <tydy checkout> --gemfile <app Gemfile>]
require "json"
require "open3"
require "optparse"
require_relative "renamable"

module UnresolvedCalls
  RESOLVED = %w[typed untyped].freeze
  REFUSAL = "the type checker could not resolve the call"

  # Each unresolved call of a calls document, in a stable order.
  def self.rows(document)
    document.fetch("files").flat_map do |file|
      Array(file["calls"]).reject { RESOLVED.include?(_1["kind"]) || _1["kind"].nil? }.map do |call|
        start = call.fetch("start")
        { "path" => file.fetch("path"), "line" => start.fetch("line"), "column" => start.fetch("column"),
          "method_name" => call.fetch("method_name"), "kind" => call.fetch("kind"),
          "receiver_type" => call["receiver_type"], "method_decls" => Array(call["method_decls"]) }
      end
    end.sort_by { [_1["path"], _1["line"], _1["column"], _1["method_name"]] }
  end

  # How the checker read the files of a calls document: the Ruby files by
  # status (a file with no status had calls, as scarp writes it), the sends
  # with no call, and each signature error, at most LISTED of them.
  LISTED = 20

  def self.files(document)
    files = document.fetch("files")
    ruby = files.reject { _1["kind"] == "signature" || _1["path"].to_s.end_with?(".rbs") }
    errors = files.select { _1["kind"] == "signature" || _1["path"].to_s.end_with?(".rbs") }.flat_map do |file|
      Array(file["diagnostics"]).map { { "path" => file["path"], "line" => _1.dig("start", "line"), "code" => _1["code"], "message" => _1["message"].to_s.lines.first.to_s.chomp } }
    end
    {
      "ruby" => ruby.map { _1["status"] || "typed" }.tally.sort.to_h,
      "without_call" => ruby.sum { |file| Array(file["calls"]).count { _1["kind"].nil? } },
      "signature_errors" => errors.size,
      "signature_error_list" => errors.first(LISTED)
    }
  end

  def self.place(row) = [row["path"], row["line"], row["column"], row["method_name"]]

  # The methods whose rename an unresolved call refused, by the call's path
  # and line; tydy names no column.
  def self.refusals(answers)
    answers.each_with_object(Hash.new { |h, k| h[k] = [] }) do |answer, found|
      answer.blockers.each do |row|
        found[[row["path"], row["line"]]] << answer.target if row["reason"].start_with?(REFUSAL)
      end
    end
  end

  def self.report(scarp, steep, refused, files = {})
    mark = ->(rows) { rows.map { _1.merge("blocks" => refused.fetch([_1["path"], _1["line"]], []).uniq.sort) } }
    out = { "scarp" => mark.(scarp), "refused_methods" => refused.values.flatten.uniq.size, "files" => files }
    return out unless steep

    left = scarp.to_h { [place(_1), _1] }
    right = steep.to_h { [place(_1), _1] }
    out.merge(
      "steep" => mark.(steep),
      "only_scarp" => (left.keys - right.keys).map { left[_1] },
      "only_steep" => (right.keys - left.keys).map { right[_1] },
      "other_kind" => (left.keys & right.keys).reject { left[_1]["kind"] == right[_1]["kind"] }.map { [left[_1], right[_1]] }
    )
  end

  # Steep's calls of the checked folder, from tydy's code in the bundle the
  # Gemfile names, tydy's own unless the caller gives the app's.
  def self.steep_calls(root, tydy, gemfile = nil)
    script = 'require "tydy"; require "json"; print JSON.generate(Tydy::SteepCalls.check(ARGV.fetch(0)).json)'
    out, err, status = Open3.capture3({ "BUNDLE_GEMFILE" => gemfile || "#{tydy}/Gemfile" }, "bundle", "exec", "ruby", "-I#{tydy}/lib", "-e", script, root)
    abort "Steep's calls failed in #{root}:\n#{err.lines.last(10).join}" unless status.success?
    JSON.parse(out)
  end

  def self.run(run_folder, output, tydy: nil, gemfile: nil)
    root = File.expand_path("checked", run_folder)
    scarp_document = JSON.parse(File.read(File.join(output, "calls.json")))
    steep_document = tydy && steep_calls(root, tydy, gemfile)
    files = { "scarp" => files(scarp_document), "steep" => steep_document && files(steep_document) }.compact
    files.each do |checker, read|
      next unless read["ruby"].fetch("typed", 0).zero?
      warn "#{checker} typed no Ruby file: #{read["ruby"]}, #{read["signature_errors"]} signature errors"
      read["signature_error_list"].each { warn "  #{_1.values_at("path", "line", "code", "message").join(" ")}" }
    end
    report = report(rows(scarp_document), steep_document && rows(steep_document),
                     refusals(Renamable.read_answers(run_folder, output)), files)
    File.write(File.join(output, "unresolved.json"), JSON.pretty_generate(report) + "\n")
    report
  end
end

if $PROGRAM_NAME == __FILE__
  options = {}
  OptionParser.new do |o|
    o.on("--tydy DIR") { options[:tydy] = File.expand_path(_1) }
    o.on("--gemfile FILE") { options[:gemfile] = File.expand_path(_1) }
  end.parse!
  run_folder, output = ARGV
  abort "usage: unresolved_calls.rb <rename run folder> <renamable output> [--tydy DIR --gemfile FILE]" unless output
  report = UnresolvedCalls.run(run_folder, output, **options)
  counts = report.slice("only_scarp", "only_steep", "other_kind").transform_values(&:size)
  puts "unresolved calls: scarp #{report["scarp"].size}#{report["steep"] ? ", steep #{report["steep"].size}" : ""}, " \
       "refusing #{report["refused_methods"]} methods #{counts}"
end
