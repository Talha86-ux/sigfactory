# frozen_string_literal: true

# Keeps metrics/premises.lock.json, the reviewed bodies of the library
# methods that marker premises sit in (see method_digests.rb). An entry
# holds, for one method:
#
#   markers   the marker texts that sit in it
#   claim     what the contracts take from the method, in one sentence
#   reviewed  each body digest that may stand, with the gem it was read in
#   notes     for a digest accepted from a diff, why the claim holds for
#             that body. A digest with no note came from a run whose
#             replays passed.
#
# The claim is what makes a changed body a bounded question: the reader
# asks whether the diff touches the claim, not what the method means. So a
# body is accepted only with a claim on the entry and a note for the body.
#
#   diff LOCKFILE CACHE [CACHE...] [--stops FILE]
#       each method of the lock's gems that a marker premise sits in and
#       whose body is not on the list, with its claim, the contracts that
#       hold the markers, and its diff from a reviewed body found in any
#       of the caches. --stops adds the stops a run wrote (the file that
#       SIGFACTORY_PREMISE_STOPS names). Needs no run of the app.
#   accept LOCKFILE CACHE KEY --note TEXT [--claim TEXT] [--stops FILE]
#       add the locked body of the method, after its diff was read against
#       the contracts and their Lean models
#   claim KEY TEXT
#       write or correct the claim of a method on the list
#   absorb RECORD...
#       add the methods that runs with SIGFACTORY_METHOD_RECORD reached and
#       that are not on the list; only for locks whose replays pass
#   baseline LOCKFILE CACHE
#       the same from the contracts' sources, with no run
#
# The list grows with changed bodies, not with releases: a release that
# leaves a method alone adds nothing.
require "json"
require "open3"
require "tmpdir"
require_relative "inventory"
require_relative "method_digests"
require_relative "../metrics/premises"

module MethodReview
  FIELDS = %w[markers claim reviewed notes].freeze

  Row = Struct.new(:key, :digest, :gem, :path, :markers, :body, :contracts, keyword_init: true)

  def self.read = File.exist?(MethodDigests::LOCK) ? JSON.parse(File.read(MethodDigests::LOCK)) : {}

  # One method a line, sorted, so two agents adding methods touch two lines.
  def self.write(lock)
    lines = lock.sort.map { |key, entry| "  #{JSON.generate(key)}: #{JSON.generate(entry.slice(*FIELDS))}" }
    File.write(MethodDigests::LOCK, "{\n#{lines.join(",\n")}\n}\n")
  end

  # Adds methods that are not on the list, with the body a passing run
  # reached. A second body of a listed method is refused: only accept adds
  # one, so no changed body gets on the list unread.
  def self.absorb(files)
    lock = read
    changed = []
    files.each do |file|
      File.foreach(file) do |line|
        row = JSON.parse(line)
        key, digest = row.fetch_values("key", "digest")
        entry = lock[key] ||= { "markers" => [], "reviewed" => { digest => row.fetch("gem") } }
        next changed << "#{key} (#{digest[0, 12]} in #{row['gem']})" unless entry["reviewed"].key?(digest)
        entry["markers"] = (entry["markers"] | row.fetch("markers")).sort
      end
    end
    abort "these bodies differ from the reviewed ones; read each with diff and add it with accept:\n  #{changed.uniq.join("\n  ")}" unless changed.empty?
    write(lock)
    lock.size
  end

  # Adds each reached method of a lock that is not on the list, for a lock
  # whose replays pass. Bodies that differ from a reviewed one stay for diff.
  def self.baseline(lockfile, cache)
    lock = read
    added = reached(lockfile, cache).first.values.reject { lock.key?(_1.key) }.each do |row|
      lock[row.key] = { "markers" => row.markers.sort, "reviewed" => { row.digest => row.gem } }
    end
    write(lock)
    added.size
  end

  # The 0-based line a lookup finds a marker premise on: the first line
  # that is one of its texts, in the order the premise lists them, as
  # PortableParameters.source_evidence reads. A lookup that takes a text as
  # a part of a line (PortableEffects) is the second try.
  def self.line(lines, texts)
    stripped = lines.map(&:strip)
    texts.filter_map { stripped.index(_1) }.first ||
      texts.filter_map { |text| lines.index { !_1.lstrip.start_with?("#") && _1.include?(text) } }.first
  end

  # The marker premises by the file each is looked up in. A premise under a
  # path key names its file. One in a list with no path key names none, so
  # its files are those of the methods on the list that hold one of its
  # texts: a run has to reach it once before it is seen here.
  def self.premises_by_path
    by_path = Hash.new { |hash, key| hash[key] = [] }
    listed = Hash.new { |hash, key| hash[key] = [] }
    read.each { |key, entry| entry.fetch("markers").each { listed[_1] |= [key.split(" ", 3)[1]] } }
    Premises.list.each do |premise|
      next unless premise.kind == "marker"
      paths = premise.key&.match?(Premises::PATH_KEY) ? [premise.key] : premise.values.flat_map { listed[_1] }.uniq
      # A text that several files hold does not say which file lost it.
      paths.each { by_path[_1] << [premise, paths.one?] }
    end
    by_path
  end

  # Every def of the lock's gems that a marker premise sits in, by key, and
  # the premises whose file is in a gem while none of their texts is:
  # [rows, lost]. Read from the contracts' own sources, so it needs no run.
  def self.reached(lockfile, cache)
    premises = premises_by_path
    rows = {}
    lost = []
    Inventory.packages(File.read(lockfile), cache).each do |gem|
      id = gem[:id] or next
      Inventory.sources(File.join(cache, "#{id}.gem")) do |path, entry|
        wanted = premises[path] or next
        source = entry.read
        lines = source.lines
        wanted.each do |premise, sure|
          index = line(lines, premise.values)
          next (lost << [id, path, premise] if sure && !premise.computed) unless index
          method = MethodDigests.around(source, index + 1) or next
          key = MethodDigests.key(id, path, method)
          row = rows[key] ||= Row.new(key:, digest: method.digest, gem: id, path:, markers: [], contracts: [],
                                      body: source.byteslice(method.range))
          row.markers |= premise.values
          row.contracts |= ["#{premise.file}:#{premise.line}"]
        end
      end
    end
    [rows, lost]
  end

  def self.body(caches, gem, path, method_key)
    cache = caches.find { File.exist?(File.join(_1, "#{gem}.gem")) } or return
    Inventory.sources(File.join(cache, "#{gem}.gem")) do |name, entry|
      next unless name == path
      source = entry.read
      method = MethodDigests.methods(source).find { _1.key == method_key } or return
      return source.byteslice(method.range)
    end
    nil
  end

  # The reached methods, and the stops of a run, whose body is not on the
  # list: [rows, lost].
  def self.unreviewed(lockfile, cache, stops = [])
    lock = read
    rows, lost = reached(lockfile, cache)
    stops.each do |file|
      File.foreach(file) do |line|
        stop = JSON.parse(line)
        _, path, method_key = stop.fetch("key").split(" ", 3)
        row = rows[stop.fetch("key")] ||= Row.new(key: stop["key"], digest: stop.fetch("digest"), gem: stop.fetch("gem"),
                                                 path:, markers: [], contracts: [],
                                                 body: body([cache], stop["gem"], path, method_key))
        row.markers |= stop.fetch("markers")
      end
    end
    [rows.values.reject { lock.dig(_1.key, "reviewed")&.key?(_1.digest) }.sort_by(&:key), lost]
  end

  def self.diff(lockfile, caches, stops = [])
    rows, lost = unreviewed(lockfile, caches.first, stops)
    lock = read
    rows.each do |row|
      entry = lock[row.key]
      puts "== #{row.key}"
      puts entry ? "   #{row.gem}: the body #{row.digest[0, 12]} is not reviewed" : "   #{row.gem}: no contract reached this method before"
      puts "   claim: #{entry&.fetch('claim', nil) || 'none yet. Pass --claim: what the contracts take from this method.'}"
      puts "   markers: #{row.markers.map(&:inspect).join(', ')}"
      puts "   contracts: #{row.contracts.join(', ')}" unless row.contracts.empty?
      reviewed_gem = entry&.fetch("reviewed")&.values&.last
      before = reviewed_gem && body(caches, reviewed_gem, row.path, row.key.split(" ", 3).last)
      if before
        Dir.mktmpdir do |dir|
          File.write(a = File.join(dir, "a"), "#{before}\n")
          File.write(b = File.join(dir, "b"), "#{row.body}\n")
          out, = Open3.capture2("diff", "-u", "--label", "#{reviewed_gem} #{row.path}", "--label", "#{row.gem} #{row.path}", a, b)
          puts out
        end
      else
        puts "   (put #{reviewed_gem}.gem in one of the caches to see the diff)" if reviewed_gem
        puts row.body
      end
    end
    lost.each do |gem, path, premise|
      puts "-- not in #{gem} #{path}: #{premise.values.map(&:inspect).join(' or ')} (#{premise.file}:#{premise.line})"
    end
    puts "#{lost.size} markers are not in this lock's gems; a contract that needs one does not apply" unless lost.empty?
    puts "#{rows.size} methods to review"
    rows.size
  end

  def self.sentence!(name, text)
    abort "#{name} is one line that says something" if text.to_s.strip.size < 12 || text.include?("\n")
    text.strip
  end

  def self.accept(lockfile, cache, key, note:, claim: nil, stops: [])
    row = unreviewed(lockfile, cache, stops).first.find { _1.key == key } or
      abort "not an unreviewed method of #{lockfile}: #{key}"
    lock = read
    entry = lock[key] ||= { "markers" => [], "reviewed" => {} }
    entry["claim"] = sentence!("--claim", claim) if claim
    abort "#{key} has no claim yet: pass --claim with what the contracts take from this method" unless entry["claim"]
    entry["markers"] = (entry["markers"] | row.markers).sort
    entry["reviewed"][row.digest] = row.gem
    (entry["notes"] ||= {})[row.digest] = sentence!("--note", note)
    write(lock)
  end

  def self.claim(key, text)
    lock = read
    entry = lock.fetch(key) { abort "not on the list: #{key}" }
    entry["claim"] = sentence!("the claim", text)
    write(lock)
  end

  # What is wrong with the list as a file, as sentences; none when it is sound.
  def self.faults(lock = read)
    lock.flat_map do |key, entry|
      faults = []
      faults << "#{key}: no reviewed body" if entry.fetch("reviewed", {}).empty?
      faults << "#{key}: no marker" if entry.fetch("markers", []).empty?
      notes = entry.fetch("notes", {})
      faults << "#{key}: a note for a body that is not reviewed" unless (notes.keys - entry.fetch("reviewed", {}).keys).empty?
      faults << "#{key}: a body accepted from a diff with no claim" if !notes.empty? && !entry["claim"]
      faults << "#{key}: an unknown field" unless (entry.keys - FIELDS).empty?
      faults
    end
  end
end

if $PROGRAM_NAME == __FILE__
  args = ARGV.dup
  options = {}
  %w[--note --claim --stops].each do |name|
    while (index = args.index(name))
      (options[name] ||= []) << args.delete_at(index + 1)
      args.delete_at(index)
    end
  end
  command, *rest = args
  stops = options.fetch("--stops", [])
  case command
  when "absorb" then puts "#{MethodReview.absorb(rest)} methods in #{MethodDigests::LOCK}"
  when "baseline"
    abort "usage: method_review.rb baseline LOCKFILE CACHE" unless rest.size == 2
    puts "#{MethodReview.baseline(*rest)} methods added to #{MethodDigests::LOCK}"
  when "diff"
    abort "usage: method_review.rb diff LOCKFILE CACHE [CACHE...] [--stops FILE]" if rest.size < 2
    exit(MethodReview.diff(rest.first, rest.drop(1), stops).zero? ? 0 : 1)
  when "accept"
    lockfile, cache, key = rest
    abort "usage: method_review.rb accept LOCKFILE CACHE KEY --note TEXT [--claim TEXT] [--stops FILE]" unless rest.size == 3 && options["--note"]
    MethodReview.accept(lockfile, cache, key, note: options["--note"].last, claim: options["--claim"]&.last, stops:)
  when "claim"
    abort "usage: method_review.rb claim KEY TEXT" unless rest.size == 2
    MethodReview.claim(*rest)
  else
    abort "usage: method_review.rb diff LOCKFILE CACHE... | accept LOCKFILE CACHE KEY --note TEXT | claim KEY TEXT | absorb RECORD... | baseline LOCKFILE CACHE"
  end
end
