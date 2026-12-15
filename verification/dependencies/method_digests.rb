# frozen_string_literal: true

# Holds a marker premise to the method it sits in. A marker line can stay
# while another line of its method changes (between Rails 8.1.3 and 8.1.4.1,
# 6 of the 184 methods the markers sit in did so), so a marker alone lets an
# unreviewed body through. Here each marker found inside a def names that
# def, and the def's body digest must be on the reviewed list in
# metrics/premises.lock.json. A marker in a class body names no method and
# stays a bare marker: it is a fact about the class's shape.
#
# The digest is the def's syntax tree read through a frozen form
# (tree_digest.rb), so whitespace and comments do not count, and another
# Prism version does not move it. The list names the form it was written
# in; a list of another form is refused, not read.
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
require_relative "tree_digest"
require_relative "../../lib/sigfactory/bodies"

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

  # The defs of a text and the place of a marker line are read in lib/,
  # where the gem reads them too (Sigfactory::Bodies).
  Method = Sigfactory::Bodies::Method
  SCOPED = Sigfactory::Bodies::SCOPED

  def self.methods(source) = Sigfactory::Bodies.of(source)

  def self.around(source, line) = Sigfactory::Bodies.around(source, line)

  def self.find(source, marker, part: false) = Sigfactory::Bodies.find(source, marker, part:)

  def self.gem_name(gem)
    gem[/\A(.+?)-\d[^-]*(?:-.+)?\z/, 1] || gem
  end

  def self.key(gem, path, method) = "#{gem_name(gem)} #{path} #{method.key}"

  class << self
    # The file of the reviewed list; a test points it at a list of its own.
    attr_writer :lock_path

    def lock_path = @lock_path || LOCK
  end

  # The first entry of the list names the form its digests are in, with
  # the Prism version it was written with as a note. Not a method key.
  FORM = "form"

  # The list in another form holds digests no lookup can give, so it is
  # refused whole rather than read as a list of unreviewed bodies.
  WrongForm = Class.new(StandardError)

  # The methods of the list, without its form entry.
  def self.lock
    @locks ||= {}
    @locks[lock_path] ||= read_list(lock_path)
  end

  def self.read_list(path)
    return {} unless File.exist?(path)
    list = JSON.parse(File.read(path))
    form = list.delete(FORM)
    return list if list.empty? || form&.fetch("name") == TreeDigest.form_name
    raise WrongForm, "#{path} holds digests in the form #{form ? form.fetch('name') : 'of tokens (no form entry)'}, " \
                     "not #{TreeDigest.form_name}; carry it to #{TreeDigest.form_name} before it is read"
  end

  def self.form_entry = { "name" => TreeDigest.form_name, "prism" => Prism::VERSION }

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
      unless method.digest
        warn "premise stopped: #{name} in #{gem} has no body digest: #{method.reason}"
        next false
      end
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
