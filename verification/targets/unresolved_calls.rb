# frozen_string_literal: true

# The calls the type checker could not resolve on a target: every call in the
# calls JSON whose kind is not `typed` or `untyped` (`no_method`, `error`),
# for scarp (the calls.json renamable.rb wrote) and, with --tydy, for Steep
# (tydy's in-process calls, which read the same checked folder). Each row
# says whether a rename refused on it: tydy refuses a method when a call with
# its name did not resolve. It writes unresolved.json beside the renamable
# output, for a ticket that sorts these calls by cause; nothing here decides
# a cause, because that takes reading the code at each place.
#   ruby verification/targets/unresolved_calls.rb <rename run folder> <renamable output> [--tydy <tydy checkout>]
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
      Array(file["calls"]).reject { RESOLVED.include?(_1["kind"]) }.map do |call|
        start = call.fetch("start")
        { "path" => file.fetch("path"), "line" => start.fetch("line"), "column" => start.fetch("column"),
          "method_name" => call.fetch("method_name"), "kind" => call.fetch("kind"),
          "receiver_type" => call["receiver_type"], "method_decls" => Array(call["method_decls"]) }
      end
    end.sort_by { [_1["path"], _1["line"], _1["column"], _1["method_name"]] }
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

  def self.report(scarp, steep, refused)
    mark = ->(rows) { rows.map { _1.merge("blocks" => refused.fetch([_1["path"], _1["line"]], []).uniq.sort) } }
    out = { "scarp" => mark.(scarp), "refused_methods" => refused.values.flatten.uniq.size }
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

  # Steep's calls of the checked folder, from tydy in its own bundle, as
  # renamable.rb asks tydy.
  def self.steep_calls(root, tydy)
    script = 'require "tydy"; require "json"; print JSON.generate(Tydy::SteepCalls.check(ARGV.fetch(0)).json)'
    out, err, status = Open3.capture3({ "BUNDLE_GEMFILE" => "#{tydy}/Gemfile" }, "bundle", "exec", "ruby", "-I#{tydy}/lib", "-e", script, root)
    abort "Steep's calls failed in #{root}:\n#{err.lines.last(10).join}" unless status.success?
    JSON.parse(out)
  end

  def self.run(run_folder, output, tydy: nil)
    root = File.expand_path("checked", run_folder)
    scarp = rows(JSON.parse(File.read(File.join(output, "calls.json"))))
    steep = tydy && rows(steep_calls(root, tydy))
    report = report(scarp, steep, refusals(Renamable.read_answers(run_folder, output)))
    File.write(File.join(output, "unresolved.json"), JSON.pretty_generate(report) + "\n")
    report
  end
end

if $PROGRAM_NAME == __FILE__
  options = {}
  OptionParser.new { |o| o.on("--tydy DIR") { options[:tydy] = File.expand_path(_1) } }.parse!
  run_folder, output = ARGV
  abort "usage: unresolved_calls.rb <rename run folder> <renamable output> [--tydy DIR]" unless output
  report = UnresolvedCalls.run(run_folder, output, **options)
  counts = report.slice("only_scarp", "only_steep", "other_kind").transform_values(&:size)
  puts "unresolved calls: scarp #{report["scarp"].size}#{report["steep"] ? ", steep #{report["steep"].size}" : ""}, " \
       "refusing #{report["refused_methods"]} methods #{counts}"
end
