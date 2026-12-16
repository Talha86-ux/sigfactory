# frozen_string_literal: true

# The ledger of graded check lines: what a person or an agent decided
# about each place `sigfactory check` prints with every switch on (real,
# false, unsure, or asks for a type), so that a later run counts its verdicts without a
# second grading.
#
#   ruby verification/targets/ledger.rb add <ledger.jsonl> <target> <checkout> --by NAME [--at TIME] < comment
#   ruby verification/targets/ledger.rb ungraded <ledger.jsonl> <target> <checkout> <full_check.json>
#   ruby verification/targets/ledger.rb rekey <ledger.jsonl> <target> <checkout>
#
# The ledger lives on the targets branch, one file per target
# (ledger/<target>.jsonl), and the Targets run reads it. A place is keyed
# by its file, its diagnostic, and the code around it, never by its line
# number: a line that moved keeps its verdict, and a line that changed, or
# whose next lines changed, is ungraded again.
#
# `add` reads the ```tsv tables of a ticket comment. The first row names
# the columns: target, path, line, code, message, and verdict are needed;
# cause, ticket, column, and source are read when they are there. A row
# whose source is not the line of the checkout is refused, since the
# checkout is then at another commit than the graded run.
#
# `ungraded` prints the places of a full check that the ledger does not
# grade, as a table in the same form, for the next grading.
#
# `rekey` keys the entries again after the key changed, on the checkout
# they were graded on.

require "digest"
require "json"
require "time"

module Ledger
  VERDICTS = %w[real false unsure asks].freeze
  NEEDED = %w[target path line code message verdict].freeze
  COLUMNS = %w[target path line code message verdict cause ticket column source].freeze

  # The key of one place. lines: the file's lines, or nil when the file is
  # not in the checkout. line is 1-based; column is the place on the line
  # as `check --json` gives it, taken from the line's first non-blank
  # character, so a change of indentation keeps the key. Line 0 is a place
  # in a template whose line the handler did not give: it is keyed by the
  # whole file, so any change to the file ungrades it.
  def self.key(target:, path:, code:, message:, line:, column:, lines:)
    place_key(target:, path:, code:, message: shape(message), line:, column:, lines:)
  end

  def self.place_key(target:, path:, code:, message:, line:, column:, lines:)
    return nil unless lines && line.between?(0, lines.size)
    return digest([target, path, code, message, column, lines.map(&:strip)]) if line.zero?

    near = (line - 1..line + 1).map { |at| at.between?(1, lines.size) ? lines[at - 1].strip : "" }
    indent = lines[line - 1][/\A\s*/].size
    from_text = column && (column - indent)
    digest([target, path, code, message, from_text, near])
  end

  def self.digest(parts) = Digest::SHA256.hexdigest(JSON.generate(parts)).slice(0, 16)

  # The message as the key reads it. Between two runs the checker can
  # print one type in two ways: the members of a union or an intersection
  # in another order, and a fresh type variable with another number, since
  # the counter moves with all the code checked before. The key reads
  # neither, so a place keeps its verdict when only those moved.
  #
  # It numbers the fresh variables of the whole message by where they
  # first stand, sorts the members of each type, and does both again,
  # since sorting can move the first.
  def self.shape(message)
    2.times { message = fresh(message).gsub(/`([^`]*)`/) { "`#{sorted(Regexp.last_match(1))}`" } }
    message
  end

  def self.fresh(text)
    numbers = {}
    text.gsub(/\b([A-Z]\w*)\((\d+)\)/) { "#{$1}(#{numbers[$2] ||= numbers.size + 1})" }
  end

  OPENING = { "(" => ")", "[" => "]", "{" => "}" }.freeze

  # The text with the members of each union and intersection sorted, in
  # every group and at the top. Text whose brackets do not close is kept
  # as it is.
  def self.sorted(text)
    out = +""
    at = 0
    while at < text.size
      char = text[at]
      unless OPENING.key?(char)
        out << char
        at += 1
        next
      end
      close = closing(text, at)
      return text unless close

      out << char << members(sorted(text[at + 1...close])) << text[close]
      at = close + 1
    end
    members(out)
  end

  def self.closing(text, from)
    stack = []
    (from...text.size).each do |at|
      char = text[at]
      if OPENING.key?(char)
        stack << OPENING[char]
      elsif OPENING.value?(char)
        return nil unless stack.pop == char
        return at if stack.empty?
      end
    end
    nil
  end

  # A group's members in order, when the group is one union or one
  # intersection. A list (parameters, type arguments) is not reordered.
  def self.members(text)
    return text unless split(text, ", ").size == 1

    [" | ", " & "].each do |sign|
      parts = split(text, sign)
      return parts.sort.join(sign) if parts.size > 1
    end
    text
  end

  # The parts of text between each sign that is outside every bracket.
  def self.split(text, sign)
    parts = [+""]
    depth = 0
    at = 0
    while at < text.size
      char = text[at]
      depth += 1 if OPENING.key?(char)
      depth -= 1 if OPENING.value?(char)
      if depth.zero? && text[at, sign.size] == sign
        parts << +""
        at += sign.size
        next
      end
      parts.last << char
      at += 1
    end
    parts
  end

  # The lines of a file of the checkout, cached by path.
  class Checkout
    def initialize(root) = (@root = root; @files = {})

    def lines(path)
      @files.fetch(path) do
        file = File.join(@root, path)
        @files[path] = File.file?(file) ? File.readlines(file, chomp: true, encoding: "UTF-8") : nil
      end
    end

    def key(target:, path:, code:, message:, line:, column:)
      Ledger.key(target:, path:, code:, message:, line:, column:, lines: lines(path))
    end
  end

  def self.read(path) = File.file?(path) ? File.readlines(path, chomp: true).reject(&:empty?).map { JSON.parse(_1) } : []

  # The verdict of each key, for one target.
  # An empty literal warning asks for a type. Count it apart even when
  # the grader marked the code correct. A changed place still has to
  # match a ledger key before it gets any verdict.
  def self.verdicts(entries, target)
    entries.select { _1["target"] == target }.to_h do |entry|
      grade = entry.fetch("verdict")
      grade = "asks" if grade == "false" && entry["code"] == "Ruby::UnannotatedEmptyCollection"
      [entry.fetch("key"), grade]
    end
  end

  # The rows of every ```tsv table in a text, as hashes by column.
  def self.tables(text)
    text.scan(/^```tsv\n(.*?)^```/m).flat_map do |(body)|
      header, *rows = body.lines(chomp: true).reject(&:empty?).map { _1.split("\t", -1) }
      missing = NEEDED - header
      raise ArgumentError, "a table has no #{missing.join(", ")} column" unless missing.empty?

      rows.map { |cells| header.zip(cells).to_h }
    end
  end

  # Grades the rows against the checkout. Gives the new entries and the
  # rows that were refused, each with why.
  def self.grade(rows, target:, checkout:, by:, at:)
    refused = []
    entries = rows.filter_map do |row|
      why = refusal(row, target, checkout)
      if why
        refused << row.merge("why" => why)
        next
      end

      line = Integer(row.fetch("line"))
      column = row["column"].to_s.empty? ? nil : Integer(row["column"])
      key = checkout.key(target:, path: row.fetch("path"), code: row.fetch("code"), message: row.fetch("message"), line:, column:)
      { "key" => key, "target" => target, "path" => row.fetch("path"), "line" => line, "column" => column,
        "code" => row.fetch("code"), "message" => row.fetch("message"), "source" => line.zero? ? nil : checkout.lines(row.fetch("path"))[line - 1].strip,
        "verdict" => row.fetch("verdict"), "cause" => blank(row["cause"]), "ticket" => blank(row["ticket"]),
        "graded_by" => by, "graded_at" => at }
    end
    [entries, refused]
  end

  def self.refusal(row, target, checkout)
    return "another target" unless row.fetch("target") == target
    return "verdict #{row["verdict"].inspect} is not one of #{VERDICTS.join(", ")}" unless VERDICTS.include?(row["verdict"])
    return "line #{row["line"].inspect} is not a number" unless row["line"].to_s.match?(/\A(0|[1-9]\d*)\z/)
    return "column #{row["column"].inspect} is not a number" unless row["column"].to_s.match?(/\A\d*\z/)

    lines = checkout.lines(row.fetch("path"))
    return "the checkout has no #{row["path"]}" unless lines
    return "the checkout's #{row["path"]} has no line #{row["line"]}" unless Integer(row["line"]) <= lines.size

    source = row["source"].to_s
    return nil if source.empty? || Integer(row["line"]).zero? || source.strip == lines[Integer(row["line"]) - 1].strip

    "the checkout's line is not the graded source"
  end

  # The ledger with the new entries: a key graded again takes the new
  # verdict. Two new entries with one key and two verdicts are an error,
  # since the ledger could then keep only one of them.
  def self.merge(entries, added)
    clashes = added.group_by { _1["key"] }.select { |_, same| same.map { _1["verdict"] }.uniq.size > 1 }
    unless clashes.empty?
      places = clashes.values.map { |same| same.map { "#{_1["path"]}:#{_1["line"]}:#{_1["column"]} #{_1["verdict"]}" }.join(" and ") }
      raise ArgumentError, "one key, two verdicts: #{places.join("; ")}"
    end

    kept = entries.to_h { [_1.fetch("key"), _1] }
    added.each { kept[_1.fetch("key")] = _1 }
    ordered(kept.values)
  end

  def self.ordered(entries) = entries.sort_by { [_1["target"], _1["path"], _1["line"], _1["column"].to_i, _1["code"], _1["message"], _1["key"]] }

  # The ledger with each entry of the target keyed as `key` keys it now,
  # where the checkout still holds the code it was graded on: the key
  # read from the message as written matches. An entry whose code changed
  # keeps its key, which no place matches. When two entries come to one
  # key, the one graded last stands.
  def self.rekey(entries, target:, checkout:)
    rekeyed = entries.map do |entry|
      next entry unless entry["target"] == target

      place = { target:, path: entry.fetch("path"), code: entry.fetch("code"), line: entry.fetch("line"),
                column: entry["column"], lines: checkout.lines(entry.fetch("path")) }
      next entry unless place_key(**place, message: entry.fetch("message")) == entry.fetch("key")

      entry.merge("key" => key(**place, message: entry.fetch("message")))
    end
    ordered(rekeyed.sort_by { _1["graded_at"].to_s }.to_h { [_1.fetch("key"), _1] }.values)
  end

  def self.write(path, entries)
    File.write(path, entries.map { JSON.generate(_1) + "\n" }.join)
  end

  # Each place of a full check (full_check.rb's diagnostics) with its key,
  # or nil when the checkout cannot say.
  def self.places(diagnostics, target:, checkout:)
    diagnostics.map do |row|
      [row, checkout.key(target:, path: row.fetch("path"), code: row.fetch("id"), message: row.fetch("message"),
                         line: row.fetch("line"), column: row["column"])]
    end
  end

  # The places of a full check by verdict. A place with no key, or a key
  # the ledger lacks, is ungraded.
  def self.count(diagnostics, target:, checkout:, entries:)
    known = verdicts(entries, target)
    found = VERDICTS.to_h { [_1, 0] }.merge("ungraded" => 0)
    places(diagnostics, target:, checkout:).each { |_, key| found[known.fetch(key, "ungraded")] += 1 }
    found
  end

  # The places the ledger does not grade, as one table to fill in.
  def self.ungraded(diagnostics, target:, checkout:, entries:)
    known = verdicts(entries, target)
    rows = places(diagnostics, target:, checkout:).reject { |_, key| known.key?(key) }.map do |row, _|
      source = row["line"].zero? ? "" : checkout.lines(row["path"])&.[](row["line"] - 1).to_s.strip
      [target, row["path"], row["line"], row["id"], row["message"], "", "", "", row["column"], source].join("\t")
    end
    "```tsv\n#{COLUMNS.join("\t")}\n#{rows.map { "#{_1}\n" }.join}```\n"
  end

  def self.blank(value) = value.to_s.empty? ? nil : value
end

if $PROGRAM_NAME == __FILE__
  usage = "usage: ledger.rb add <ledger.jsonl> <target> <checkout> --by NAME [--at TIME] < comment\n" \
          "       ledger.rb ungraded <ledger.jsonl> <target> <checkout> <full_check.json>\n" \
          "       ledger.rb rekey <ledger.jsonl> <target> <checkout>"
  args = ARGV.dup
  option = ->(name) { (at = args.index(name)) && args.slice!(at, 2).last }
  command = args.shift
  case command
  when "add"
    by = option.("--by")
    at = option.("--at") || Time.now.utc.iso8601
    abort usage unless by && args.size == 3
    file, target, root = args
    entries, refused = Ledger.grade(Ledger.tables($stdin.read), target:, checkout: Ledger::Checkout.new(root), by:, at:)
    refused.each { warn "refused #{_1["path"]}:#{_1["line"]}: #{_1["why"]}" }
    before = Ledger.read(file)
    after = Ledger.merge(before, entries)
    Ledger.write(file, after)
    warn "graded #{entries.size}, refused #{refused.size}; the ledger holds #{after.size} (was #{before.size})"
    exit(refused.empty? ? 0 : 1)
  when "ungraded"
    abort usage unless args.size == 4
    file, target, root, full = args
    diagnostics = JSON.parse(File.read(full)).fetch("diagnostics")
    print Ledger.ungraded(diagnostics, target:, checkout: Ledger::Checkout.new(root), entries: Ledger.read(file))
  when "rekey"
    abort usage unless args.size == 3
    file, target, root = args
    before = Ledger.read(file)
    after = Ledger.rekey(before, target:, checkout: Ledger::Checkout.new(root))
    Ledger.write(file, after)
    changed = (after.map { _1["key"] } - before.map { _1["key"] }).size
    warn "keyed again #{changed}; the ledger holds #{after.size} (was #{before.size})"
  else
    abort usage
  end
end
