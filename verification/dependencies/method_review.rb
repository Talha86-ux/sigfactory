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
#             conformances passed.
#   refused   each body that was read and found not to keep the claim, or
#             to be the wrong method for the marker, with the reason. The
#             contracts stop on it, on purpose, until a contract changes.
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
#   refuse LOCKFILE CACHE KEY --note TEXT [--stops FILE]
#       keep the locked body of the method off the list, with the reason
#   claim KEY TEXT
#       write or correct the claim of a method on the list
#   reached LOCKFILE CACHE
#       print each method of the lock's gems that a marker premise sits in,
#       with the digest of its body in the archive, one a line. A conformance
#       takes the file as SIGFACTORY_REACHED (see run_evidence.rb), so the
#       check at its end is about the methods this lock reaches
#   check
#       fail when an entry of the list is not sound as a record
#   absorb RECORD...
#       add the methods that runs with SIGFACTORY_METHOD_RECORD reached and
#       that are not on the list; only for locks whose conformances pass
#   baseline LOCKFILE CACHE
#       the same from the contracts' sources, with no run
#   unclaimed LOCKFILE CACHE [CONTRACT...]
#       each method with no claim that a marker of the contracts sits in,
#       with what the writer of a claim reads: the contracts, the markers,
#       and the body
#   scoped LOCKFILE CACHE [CONTRACT...]
#       each marker that is written with no owner and sits in a def, with
#       the form to write in its place: "Owner#name: line"
#   reads LOCKFILE CACHE [CONTRACT...]
#       for each contract, what the methods its markers sit in read that is
#       neither an argument nor the object's own state: the candidates for
#       the contract's RUN_TIME_VALUES (see metrics/premises.rb)
#   observed LOCKFILE CACHE EVIDENCE
#       for each contract, the methods its markers sit in on the lock and
#       how many of them a conformance it names ran, from the run evidence of a
#       pipeline on that lock (see run_evidence.rb). A method that such a
#       conformance ran needs no reader when its body changes; the others do.
#
# The list grows with changed bodies, not with releases: a release that
# leaves a method alone adds nothing.
require "json"
require "open3"
require "tmpdir"
require_relative "inventory"
require_relative "method_digests"
require_relative "evidence_check"
require_relative "../metrics/premises"

module MethodReview
  FIELDS = %w[markers claim reviewed notes refused].freeze

  Row = Struct.new(:key, :digest, :gem, :path, :markers, :body, :contracts, keyword_init: true)

  def self.read = MethodDigests.read_list(MethodDigests.lock_path)

  # One method a line, sorted, so two agents adding methods touch two lines.
  def self.write(lock)
    lines = ["  #{JSON.generate(MethodDigests::FORM)}: #{JSON.generate(MethodDigests.form_entry)}"] +
            lock.sort.map { |key, entry| "  #{JSON.generate(key)}: #{JSON.generate(entry.slice(*FIELDS))}" }
    File.write(MethodDigests.lock_path, "{\n#{lines.join(",\n")}\n}\n")
    MethodDigests.reload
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
  # whose conformances pass, and the new marker texts of a method whose body is
  # reviewed. Bodies that differ from a reviewed one stay for diff.
  def self.baseline(lockfile, cache)
    lock = read
    known, added = reached(lockfile, cache).first.values.partition { lock.key?(_1.key) }
    added.each { lock[_1.key] = { "markers" => _1.markers.sort, "reviewed" => { _1.digest => _1.gem } } }
    known.each do |row|
      entry = lock.fetch(row.key)
      entry["markers"] = (entry["markers"] | row.markers).sort if entry["reviewed"].key?(row.digest)
    end
    write(lock)
    added.size
  end

  # Whether a lookup takes a marker as a part of a line: a contract class
  # says so itself, beside the lines (`partial: true`).
  def self.part?(premise) = premise.partial == true

  # The 0-based line a lookup finds a marker premise on: the first of its
  # texts that is a line, in the order the premise lists them, as
  # LockedFiles.file_evidence reads.
  def self.line(source, premise)
    premise.values.filter_map { MethodDigests.find(source, _1, part: part?(premise)) }.first
  end

  # The marker premises by the file each is looked up in. A premise under a
  # path key names its file. One in a list with no path key names none, so
  # its files are those of the methods on the list that hold one of its
  # texts: a run has to reach it once before it is seen here.
  class << self
    # The contracts' premises; a test gives the premises of a contract of
    # its own.
    def premises=(list)
      @premises = list
      @listed = nil
    end

    def premises = @premises || Premises.list

    # See Premises.observers. The contracts are read once for a process.
    def observers(path, texts) = Premises.observers(@listed ||= premises, path, texts)
  end

  def self.premises_by_path(premises = self.premises)
    by_path = Hash.new { |hash, key| hash[key] = [] }
    listed = Hash.new { |hash, key| hash[key] = [] }
    read.each { |key, entry| entry.fetch("markers").each { listed[_1] |= [key.split(" ", 3)[1]] } }
    premises.each do |premise|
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
        wanted.each do |premise, sure|
          if (sets = premise.alternatives)
            branch = sets.index { |set| set.all? { MethodDigests.find(source, _1, part: part?(premise)) } }
            next if branch && premise.branch != branch
          end
          index = line(source, premise)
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

  Observed = Struct.new(:contract, :conformances, :methods, :ran, keyword_init: true)

  # For each contract whose markers sit in a method of the lock's gems: the
  # conformances it names, those methods, and the ones a named conformance ran with
  # the archive's body, from the run evidence in folder.
  # rows is reached(lockfile, cache).first when the caller has it already.
  def self.observed(lockfile, cache, folder, rows: nil)
    closures = EvidenceCheck.closures(folder)
    names = premises.to_h { [_1.file, _1.observers] }
    by_contract = Hash.new { |hash, key| hash[key] = [] }
    (rows || reached(lockfile, cache).first).each_value do |row|
      row.contracts.map { _1.split(":").first }.uniq.each { by_contract[_1] << row }
    end
    by_contract.sort.map do |contract, rows|
      conformances = names[contract]
      ran = rows.select { |row| conformances&.any? { closures.dig(_1, row.key) == row.digest } }
      Observed.new(contract:, conformances:, methods: rows.map(&:key).sort, ran: ran.map(&:key).sort)
    end
  end

  # The reached methods as the lines ActiveDefinitions.reached reads.
  def self.reached_lines(lockfile, cache)
    reached(lockfile, cache).first.values.sort_by(&:key).map { "#{_1.key} #{_1.digest}\n" }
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
  # list, the refused ones among them last: [rows, lost, refused].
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
    open = rows.values.reject { lock.dig(_1.key, "reviewed")&.key?(_1.digest) }.sort_by(&:key)
    refused, open = open.partition { lock.dig(_1.key, "refused")&.key?(_1.digest) }
    [open, lost, refused]
  end

  def self.diff(lockfile, caches, stops = [])
    rows, lost, refused = unreviewed(lockfile, caches.first, stops)
    lock = read
    rows.each do |row|
      entry = lock[row.key]
      puts "== #{row.key}"
      puts entry&.fetch("reviewed")&.any? ? "   #{row.gem}: the body #{row.digest[0, 12]} is not reviewed" : "   #{row.gem}: no contract reached this method before"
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
    refused.each do |row|
      puts "-- refused #{row.key} (#{row.digest[0, 12]} in #{row.gem}): #{lock.dig(row.key, 'refused', row.digest)}"
    end
    puts "#{refused.size} bodies are refused; a contract that reaches one stops on this lock" unless refused.empty?
    puts "#{rows.size} methods to review"
    rows.size
  end

  def self.of_contracts?(row, contracts)
    contracts.empty? || row.contracts.any? { contracts.include?(_1.sub(/:\d+\z/, "")) }
  end

  # The reached methods of a lock that have no claim yet.
  def self.unclaimed(lockfile, cache, contracts = [])
    lock = read
    reached(lockfile, cache).first.values.select { !lock.dig(_1.key, "claim") && of_contracts?(_1, contracts) }.sort_by(&:key)
  end

  # [place in the contract, marker text, the text with its owner] for each
  # marker of the lock's gems that names no owner and sits in a def. The
  # owner is the def that the lookup finds today, which is the wrong one
  # when the same line is in an earlier method: read before you write.
  def self.scoped_forms(lockfile, cache, contracts = [])
    premises = premises_by_path
    forms = []
    Inventory.packages(File.read(lockfile), cache).each do |gem|
      id = gem[:id] or next
      Inventory.sources(File.join(cache, "#{id}.gem")) do |path, entry|
        wanted = premises[path] or next
        source = entry.read
        wanted.each do |premise, _|
          next if premise.computed || !(contracts.empty? || contracts.include?(premise.file))
          premise.values.each do |text|
            next if MethodDigests::SCOPED.match?(text)
            index = MethodDigests.find(source, text, part: part?(premise)) or next
            method = MethodDigests.around(source, index + 1) or next
            forms << ["#{premise.file}:#{premise.line}", text, "#{method.key.delete_suffix('@0')}: #{text}"]
          end
        end
      end
    end
    forms.uniq.sort
  end

  SETTINGS = /\A(?:config|self\.class|Rails\.application\.config|Rails\.configuration)\z/

  # The names a body reads from outside its arguments and its object: each
  # constant, and each call with no argument on a constant, on config, or
  # on self.class, which is how a library reads an option.
  def self.reads(body)
    names = []
    walk = lambda do |node|
      case node
      when Prism::ConstantPathNode, Prism::ConstantReadNode
        next names << node.slice
      when Prism::CallNode
        receiver = node.receiver
        option = receiver && node.arguments.nil? && node.block.nil? &&
                 (receiver.is_a?(Prism::ConstantPathNode) || receiver.is_a?(Prism::ConstantReadNode) || receiver.slice.match?(SETTINGS))
        next names << "#{receiver.slice}.#{node.name}" if option
      end
      node.compact_child_nodes.each(&walk)
    end
    walk.(Prism.parse(body).value)
    names.uniq
  end

  # { contract file => { method key => names } } for the methods of a lock
  # that read something.
  def self.reads_by_contract(lockfile, cache, contracts = [])
    by_contract = Hash.new { |hash, key| hash[key] = {} }
    reached(lockfile, cache).first.each_value do |row|
      names = reads(row.body)
      next if names.empty?
      row.contracts.map { _1.sub(/:\d+\z/, "") }.uniq.each do |contract|
        by_contract[contract][row.key] = names if contracts.empty? || contracts.include?(contract)
      end
    end
    by_contract.sort.to_h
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
    entry["refused"]&.delete(row.digest)
    entry.delete("refused") if entry["refused"]&.empty?
    write(lock)
  end

  def self.refuse(lockfile, cache, key, note:, stops: [])
    row = unreviewed(lockfile, cache, stops).first.find { _1.key == key } or
      abort "not an unreviewed method of #{lockfile}: #{key}"
    lock = read
    entry = lock[key] ||= { "markers" => [], "reviewed" => {} }
    entry["markers"] = (entry["markers"] | row.markers).sort
    (entry["refused"] ||= {})[row.digest] = sentence!("--note", note)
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
      faults << "#{key}: no reviewed or refused body" if entry.fetch("reviewed", {}).empty? && entry.fetch("refused", {}).empty?
      faults << "#{key}: a body both reviewed and refused" unless (entry.fetch("reviewed", {}).keys & entry.fetch("refused", {}).keys).empty?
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
  when "absorb" then puts "#{MethodReview.absorb(rest)} methods in #{MethodDigests.lock_path}"
  when "baseline"
    abort "usage: method_review.rb baseline LOCKFILE CACHE" unless rest.size == 2
    puts "#{MethodReview.baseline(*rest)} methods added to #{MethodDigests.lock_path}"
  when "diff"
    abort "usage: method_review.rb diff LOCKFILE CACHE [CACHE...] [--stops FILE]" if rest.size < 2
    exit(MethodReview.diff(rest.first, rest.drop(1), stops).zero? ? 0 : 1)
  when "accept"
    lockfile, cache, key = rest
    abort "usage: method_review.rb accept LOCKFILE CACHE KEY --note TEXT [--claim TEXT] [--stops FILE]" unless rest.size == 3 && options["--note"]
    MethodReview.accept(lockfile, cache, key, note: options["--note"].last, claim: options["--claim"]&.last, stops:)
  when "check"
    faults = MethodReview.faults
    faults.each { warn _1 }
    puts "#{MethodReview.read.size} methods on the list, #{faults.size} faults"
    exit(faults.empty? ? 0 : 1)
  when "refuse"
    lockfile, cache, key = rest
    abort "usage: method_review.rb refuse LOCKFILE CACHE KEY --note TEXT [--stops FILE]" unless rest.size == 3 && options["--note"]
    MethodReview.refuse(lockfile, cache, key, note: options["--note"].last, stops:)
  when "claim"
    abort "usage: method_review.rb claim KEY TEXT" unless rest.size == 2
    MethodReview.claim(*rest)
  when "reached"
    abort "usage: method_review.rb reached LOCKFILE CACHE" unless rest.size == 2
    print MethodReview.reached_lines(*rest).join
  when "observed"
    abort "usage: method_review.rb observed LOCKFILE CACHE EVIDENCE" unless rest.size == 3
    contracts = MethodReview.observed(*rest)
    contracts.each do |row|
      puts(row.conformances ? "#{row.contract}: #{row.ran.size} of #{row.methods.size} methods run by #{row.conformances.join(', ')}" : "#{row.contract}: #{row.methods.size} methods, and the contract names no conformance")
      (row.methods - row.ran).each { puts "   needs a reader when it changes: #{_1.split(' ', 3).last}" }
    end
    named = contracts.select(&:conformances)
    methods = contracts.flat_map(&:methods).uniq
    ran = named.flat_map(&:ran).uniq - contracts.flat_map { _1.methods - _1.ran }
    puts "#{ran.size} of #{methods.size} methods need no reader when their body changes; #{contracts.size - named.size} of #{contracts.size} contracts name no conformance"
  when "unclaimed"
    abort "usage: method_review.rb unclaimed LOCKFILE CACHE [CONTRACT...]" if rest.size < 2
    rows = MethodReview.unclaimed(rest[0], rest[1], rest.drop(2))
    rows.each do |row|
      puts "== #{row.key}", "   contracts: #{row.contracts.join(', ')}", "   markers: #{row.markers.map(&:inspect).join(', ')}", row.body
    end
    puts "#{rows.size} methods with no claim"
  when "scoped"
    abort "usage: method_review.rb scoped LOCKFILE CACHE [CONTRACT...]" if rest.size < 2
    forms = MethodReview.scoped_forms(rest[0], rest[1], rest.drop(2))
    forms.each { |place, text, scoped| puts "#{place}\n   #{text.inspect}\n   #{scoped.inspect}" }
    puts "#{forms.size} markers to write with an owner"
  when "reads"
    abort "usage: method_review.rb reads LOCKFILE CACHE [CONTRACT...]" if rest.size < 2
    MethodReview.reads_by_contract(rest[0], rest[1], rest.drop(2)).each do |contract, methods|
      puts "== #{contract}"
      methods.sort.each { |key, names| puts "   #{key.split(' ', 3).last}: #{names.join(', ')}" }
    end
  else
    abort "usage: method_review.rb diff LOCKFILE CACHE... | accept LOCKFILE CACHE KEY --note TEXT | refuse LOCKFILE CACHE KEY --note TEXT | claim KEY TEXT | absorb RECORD... | baseline LOCKFILE CACHE | reached LOCKFILE CACHE | observed LOCKFILE CACHE EVIDENCE | unclaimed LOCKFILE CACHE [CONTRACT...] | scoped LOCKFILE CACHE [CONTRACT...] | reads LOCKFILE CACHE [CONTRACT...] | check"
  end
end
