# frozen_string_literal: true

# Holds a marker premise to the method it sits in. A marker line can stay
# while another line of its method changes (between Rails 8.1.3 and 8.1.4.1,
# 6 of the 184 methods the markers sit in did so), so a marker alone lets an
# unreviewed body through. Here each marker found inside a def names that
# def, and the def's body digest must be on the reviewed list in
# metrics/premises.lock.json. A marker in a class body names no method and
# stays a bare marker: it is a fact about the class's shape.
#
# The digest is the SHA-256 of the def's tokens with comments and line
# breaks left out, so whitespace and comments do not count. Tokens and not
# the printed Prism tree: the printed tree changes with Prism's version, and
# the reviewed list must not.
#
# The digest covers the method, not what it calls. The conformances on the app's
# locked gems are the check for callees.
#
# A reviewed body is the strong grade: someone read it against the claim.
# It is not the only way a contract applies, or every release of the
# library with another body would wait for a reader. A contract can name
# the conformances that observe it (OBSERVED_BY, see metrics/premises.rb). In a
# pipeline that sets SIGFACTORY_OBSERVED, a body that nobody read does not
# stop such a contract. The lookup writes the method to that file as a
# question, and the pipeline must answer each one from the run evidence:
# one of the named conformances ran the method with this body
# (evidence_check.rb). A body that was read and refused always stops.
require "digest"
require "json"
require "prism"

module MethodDigests
  LOCK = File.expand_path("../metrics/premises.lock.json", __dir__)
  # Set to a file to append each method a lookup reaches instead of
  # stopping; method_review.rb absorbs the file into the lock.
  RECORD = "SIGFACTORY_METHOD_RECORD"
  # Set to a file to append each stop as one JSON line, in the form of a
  # record line, so a run leaves its stops as a list a tool can read. The
  # line on stderr is for a person.
  STOPS = "SIGFACTORY_PREMISE_STOPS"
  # Set to a file by a pipeline that holds each line of it to the run
  # evidence. Without it nobody answers the question, so an unreviewed
  # body stops.
  OBSERVED = "SIGFACTORY_OBSERVED"
  SKIPPED = %i[COMMENT EMBDOC_BEGIN EMBDOC_LINE EMBDOC_END NEWLINE IGNORED_NEWLINE EOF __END__].freeze

  Method = Struct.new(:key, :digest, :first, :last, :range, keyword_init: true)

  # Every def of a source, keyed by its nesting, its name, and its place
  # among defs of the same name: "ActionController::Parameters#[]@0".
  def self.methods(source)
    @methods ||= {}
    @methods[Digest::SHA256.hexdigest(source)] ||= begin
      result = Prism.parse_lex(source)
      tokens = result.value.last.filter_map { |token, _| token unless SKIPPED.include?(token.type) }
      found = []
      walk = lambda do |node, nesting|
        case node
        when Prism::ClassNode, Prism::ModuleNode
          inner = nesting + [node.constant_path.slice]
          node.compact_child_nodes.each { walk.(_1, inner) }
          next
        when Prism::SingletonClassNode
          inner = nesting + ["<<#{node.expression.slice}"]
          node.compact_child_nodes.each { walk.(_1, inner) }
          next
        when Prism::DefNode
          base = "#{nesting.join('::')}#{node.receiver ? '.' : '#'}#{node.name}"
          index = found.count { _1.key.sub(/@\d+\z/, "") == base }
          location = node.location
          found << Method.new(key: "#{base}@#{index}", first: location.start_line, last: location.end_line,
                              range: location.start_offset...location.end_offset)
        end
        node.compact_child_nodes.each { walk.(_1, nesting) }
      end
      walk.(result.value.first, [])
      # The tokens come in the order of the source, so the tokens of a def
      # are one run of them. A file of Rails has thousands of tokens and a
      # run evidence digests every file that ran, so a scan of all tokens
      # for each def costs seconds.
      offsets = tokens.map { _1.location.start_offset }
      ordered = offsets.each_cons(2).all? { _1 <= _2 }
      found.each do |method|
        inside = if ordered
          from = offsets.bsearch_index { _1 >= method.range.begin } || tokens.size
          tokens[from...(offsets.bsearch_index { _1 >= method.range.end } || tokens.size)]
        else
          tokens.select { method.range.cover?(_1.location.start_offset) }
        end
        method.digest = Digest::SHA256.hexdigest(inside.map(&:value).join("\0"))
      end
      found
    end
  end

  # The innermost def around a 1-based line, or nil in a class body.
  def self.around(source, line)
    methods(source).select { (_1.first.._1.last).cover?(line) }.min_by { _1.last - _1.first }
  end

  # A marker written as "Owner#name: line" is looked up in that method
  # alone, so the same line in another method of the file is not taken for
  # it. Owner is the whole nesting, as in a key of the reviewed list; "@1"
  # after the name picks the second def of that name.
  SCOPED = /\A((?:<<\w+|[A-Z]\w*)(?:::(?:<<\w+|[A-Z]\w*))*[#.][^\s@:]+)(@\d+)?: (.+)\z/m

  # The 0-based line a marker is on, or nil. A plain marker is the first
  # line that is the text, anywhere in the file. With part, a line that
  # holds the text and is not a comment counts.
  def self.find(source, marker, part: false)
    lines = source.lines
    first, last, text = 0, lines.size - 1, marker
    if (scoped = SCOPED.match(marker))
      method = methods(source).find { _1.key == "#{scoped[1]}#{scoped[2] || '@0'}" } or return
      first, last, text = method.first - 1, method.last - 1, scoped[3]
    end
    (first..last).find do |index|
      line = lines[index]
      part ? !line.lstrip.start_with?("#") && line.include?(text) : line.strip == text
    end
  end

  def self.gem_name(gem)
    gem[/\A(.+?)-\d[^-]*(?:-.+)?\z/, 1] || gem
  end

  def self.key(gem, path, method) = "#{gem_name(gem)} #{path} #{method.key}"

  class << self
    # The file of the reviewed list; a test points it at a list of its own.
    attr_writer :lock_path

    def lock_path = @lock_path || LOCK
  end

  def self.lock
    @locks ||= {}
    @locks[lock_path] ||= File.exist?(lock_path) ? JSON.parse(File.read(lock_path)) : {}
  end

  # Drops what was read of the list, after a tool wrote it.
  def self.reload = @locks = {}

  # The defs that found markers sit in, each with the texts of its markers.
  # markers and lines run in step: lines are the 1-based lines each marker
  # was found on. A marker in a class body names no def and is left out.
  def self.reached(source, markers, lines)
    by_method = {}
    markers.zip(lines).each do |marker, line|
      method = around(source, line) or next
      (by_method[method] ||= []).concat(Array(marker))
    end
    by_method.transform_values(&:uniq)
  end

  def self.append(file, key, method, gem, markers)
    File.open(file, "a") { _1.puts(JSON.generate({ key:, digest: method.digest, gem:, markers: })) }
  end

  # Each contract that reads the method these marker texts sit in, with the
  # conformances that may stand for an unreviewed body of it, or nil. Asked only on an unreviewed
  # body, so a run on reviewed bodies does not read the contracts.
  def self.observers(path, texts)
    require_relative "method_review"
    MethodReview.observers(path, texts)
  end

  # True when every def that a found marker sits in may stand: its body is
  # reviewed, or a conformance is asked to observe it (see the top of the file).
  # A stop names the method on stderr with the command that shows its diff,
  # so the stop is a work item.
  def self.reviewed?(gem, path, source, markers, lines)
    record = ENV[RECORD].to_s
    stops = ENV[STOPS].to_s
    observed = ENV[OBSERVED].to_s
    reached(source, markers, lines).map do |method, texts|
      name = key(gem, path, method)
      unless record.empty?
        append(record, name, method, gem, texts)
        next true
      end
      next true if lock.dig(name, "reviewed")&.key?(method.digest)
      refused = lock.dig(name, "refused")&.key?(method.digest)
      standing = observers(path, texts) unless observed.empty? || refused
      if standing
        File.open(observed, "a") { _1.puts(JSON.generate({ key: name, digest: method.digest, gem:, markers: texts, observers: standing })) }
        next true
      end
      append(stops, name, method, gem, texts) unless stops.empty?
      warn "premise stopped: #{name} has the unreviewed body #{method.digest[0, 12]} in #{gem}. " \
           "Read it with: ruby verification/dependencies/method_review.rb diff <Gemfile.lock> <cache> [<cache with the reviewed gem>...]"
      false
    end.all?
  end
end
