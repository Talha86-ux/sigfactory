# frozen_string_literal: true

# Loaded by test_helper.rb only when SIGFACTORY_ACCEPT names a file, as
# bin/accept sets it. Each assert_equal that fails with a literal as its
# expected value writes, as one JSON line in that file, where the literal
# sits and the text that would make it equal the actual value. The test
# still fails: bin/accept writes the texts after the run, and a person reads
# the diff, since an expected value is a claim and only a reader can say
# that the new one is right.
#
# Boundary: it rewrites a plain string, a heredoc, or an integer written
# as the first argument of an assert_equal call in a file under test/, and
# writes nothing for any other expected value, such as a constant or a
# built one, which it lists as not rewritten.

require "prism"
require "json"

module Accept
  TEST_ROOT = File.expand_path(__dir__)
  OUT = ENV.fetch("SIGFACTORY_ACCEPT")

  module_function

  def record(locations, expected, actual)
    location = locations.find { _1.absolute_path.to_s.start_with?(TEST_ROOT) && _1.absolute_path != __FILE__ }
    return unless location

    path = location.absolute_path
    source = File.binread(path)
    call = calls(Prism.parse(source).value).select { _1.location.start_line <= location.lineno && location.lineno <= _1.location.end_line }.min_by { _1.location.length }
    literal = call&.arguments&.arguments&.first
    edit = literal && replacement(source, literal, expected, actual)
    row = edit ? { path: path, start: edit[0], end: edit[1], text: edit[2] } : { path: path, line: location.lineno, skipped: literal ? literal.class.name.split("::").last : "no assert_equal call" }
    File.open(OUT, "a") { |file| file.flock(File::LOCK_EX) && file.puts(JSON.generate(row)) }
  end

  def calls(node, found = [])
    found << node if node.is_a?(Prism::CallNode) && node.name == :assert_equal && node.receiver.nil?
    node.compact_child_nodes.each { calls(_1, found) }
    found
  end

  # The byte range of the literal and its new text, or nil where the new
  # value cannot be written in the literal's own form.
  def replacement(source, literal, expected, actual)
    case literal
    when Prism::IntegerNode
      return unless actual.is_a?(Integer) && expected.is_a?(Integer)

      [literal.location.start_offset, literal.location.end_offset, actual.to_s]
    when Prism::StringNode
      return unless actual.is_a?(String) && expected.is_a?(String)

      heredoc(source, literal, actual) || plain(literal, actual)
    when Prism::InterpolatedStringNode
      # Prism reads a squiggly heredoc of several lines as parts, one a
      # line; with no interpolation among them it is still a literal.
      return unless actual.is_a?(String) && expected.is_a?(String) && literal.parts.all?(Prism::StringNode)

      heredoc(source, literal, actual)
    end
  end

  def plain(literal, actual)
    return if literal.opening_loc.nil? || literal.opening_loc.slice.start_with?("<<")

    [literal.location.start_offset, literal.location.end_offset, actual.inspect]
  end

  # A heredoc keeps its form: the body is rewritten line by line at the
  # indentation its lines had. A value a heredoc cannot hold as it is (no
  # final newline, or an escape or interpolation in one that reads them)
  # is left for a person.
  def heredoc(source, literal, actual)
    opening = literal.opening_loc&.slice
    return unless opening&.start_with?("<<")
    return if opening.start_with?("<<-") || !opening.start_with?("<<~")
    return unless actual.end_with?("\n")

    quoted = opening.include?("'")
    return if !quoted && (actual.include?("\\") || actual.include?("\#{"))

    body = literal.respond_to?(:content_loc) ? literal.content_loc : literal.parts.first.location.join(literal.parts.last.location)
    lines = body.slice.lines
    indent = lines.reject { _1.strip.empty? }.map { _1[/\A */].size }.min ||
             source.byteslice(0, literal.closing_loc.start_offset).lines.last.to_s[/\A */].size + 2
    text = actual.lines.map { _1.strip.empty? ? "\n" : (" " * indent) + _1 }.join
    [body.start_offset, body.end_offset, text]
  end
end

module Accept
  # Prepended into Minitest::Test, so it runs in place of the assertion the
  # test calls, and the failure goes on as it was.
  module Hook
    def assert_equal(expected, actual, message = nil)
      super
    rescue Minitest::Assertion
      Accept.record(caller_locations, expected, actual)
      raise
    end
  end
end

Minitest::Test.prepend(Accept::Hook)
