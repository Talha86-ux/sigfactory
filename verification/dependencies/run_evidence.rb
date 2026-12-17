# frozen_string_literal: true

# Writes what a conformance stood on when the conformance ends. Load it before the
# conformance, in the bundle the conformance runs in:
#
#   SIGFACTORY_RUN_EVIDENCE=<folder> SIGFACTORY_REACHED=<file> \
#     bundle exec ruby -r <this file> <conformance> ...
#
# SIGFACTORY_REACHED names the methods that the markers reach on the lock
# of this bundle, as `method_review.rb reached LOCKFILE CACHE` prints
# them. The facts about the reviewed list are then about those methods
# alone. Without it they are about every method on the list, and a method
# that only another lock's markers sit in can read as displaced; the
# evidence says which of the two was judged.
#
# A reviewed method body (method_digests.rb) does not say what ran. The
# same body can act in another way when another definition answers for
# its name, when a method it calls changed, or when Ruby itself did. So a
# run leaves these facts, in <folder>/<conformance name>.json:
#
#   ruby         the Ruby that ran
#   definitions  which methods were judged ("reached", or "listed" with no
#                SIGFACTORY_REACHED), how many are the active definition
#                here, and each one that another definition displaced
#                (active_definitions.rb)
#   closure      the methods of gems and of the standard library that ran:
#                how many, how many of them are on the list and how many
#                the lock reaches, the digest of them all, and each judged
#                method that ran with a body that is not on the list or,
#                for a reached method, is not the body in the gem's archive
#   loaded       each gem the run loaded a file of, by its id, with what
#                it is (loaded_gems.rb): the SHA-256 of its archive from
#                the inventory that SIGFACTORY_INVENTORY names or from the
#                lock the process ran on, its git revision, or the Ruby of
#                a default gem (null without an inventory)
#   loaded_outside  the loaded gems none of those name, by root folder,
#                with a count of files
#   locks        the SHA-256 of each lock a process of the run ran on
#   repository   the files of this repository the processes of the run
#                loaded, read, or listed, each with its state at the end
#                (repository_inputs.rb), which a kept result is keyed on
#
# and the closure itself in <folder>/<conformance name>.closure, one method a
# line with its body digest, sorted, so two runs compare with diff. A
# closure that is the same on two locks says that the conformance ran the same
# Ruby code on both.
#
# The closure holds what ran, not what could run: a callee that only other
# arguments reach is not in it.
#
# This file requires nothing until the conformance ends, so it does not choose a
# version of a gem before the conformance does.
#
# A conformance that runs its cases in a child Ruby, on gems installed from the
# archives, starts the child with RunEvidence.child. The child loads this
# file too and leaves its part under the conformance's name; the conformance merges
# the parts with its own when it ends, and writes one closure and one set
# of facts. So the evidence of a conformance is one file pair whatever processes
# it used, and evidence_check.rb reads no part as a conformance.
module RunEvidence
  FOLDER = "SIGFACTORY_RUN_EVIDENCE"
  REACHED = "SIGFACTORY_REACHED"
  # Set by RunEvidence.child: the name of the conformance whose child this is.
  PART = "SIGFACTORY_RUN_EVIDENCE_PART"
  # Set by RunEvidence.child: the Prism version the conformance loaded, so a
  # child loads the same one and not the newest on its gem path.
  PRISM = "SIGFACTORY_RUN_EVIDENCE_PRISM"
  # The inventory of the lock (inventory.rb), for the archive digest of
  # each loaded gem.
  INVENTORY = "SIGFACTORY_INVENTORY"

  # Notes the def line of each Ruby method that is called. A method that
  # define_method made is noted at its block, and counts for the def
  # around that block.
  class Trace
    SETUP = 1
    OBSERVED = 2

    # True once the conformance marked calls it observes (RunEvidence.observing).
    attr_reader :marked

    # Each line holds the phases it ran in: SETUP, OBSERVED, or both.
    def initialize
      @seen = {}
      @phase = SETUP
      # A Hash calls eql? on a key only when another key has the same hash,
      # and the hash of a String changes from one process to the next. So
      # whether it runs is chance, and a run that met a collision would list
      # methods another run of the same code does not, such as the ones
      # Gem::Specification#eql? calls. A call made through the name eql? is
      # left out with all it calls in its thread, whatever made it: no
      # contract stands on one. The return of eql? is watched only while one
      # runs, so the trace pays for no other return.
      @inside = 0
      @thread = nil
      @leave = TracePoint.new(:return) do |point|
        next unless point.callee_id == :eql? && Thread.current.equal?(@thread)

        @inside -= 1
        @leave.disable if @inside.zero?
      end
      @point = TracePoint.new(:call) do |point|
        if point.callee_id == :eql?
          if @inside.zero?
            @thread = Thread.current
            @leave.enable
          end
          @inside += 1 if Thread.current.equal?(@thread)
          next
        end
        next if @inside.positive? && Thread.current.equal?(@thread)

        lines = @seen[point.path] ||= {}
        lines[point.lineno] = lines.fetch(point.lineno, 0) | @phase
      end
    end

    def start = @point.enable

    def pause = @point.disable

    def stop
      @point.disable
      @leave.disable
      @seen
    end

    # Runs the block with the trace off.
    def aside(&) = @point.disable(&)

    def observing
      @marked = true
      @phase = OBSERVED
      yield
    ensure
      @phase = SETUP
    end
  end

  # Marks the calls a conformance observes, apart from what it does to set
  # them up. For a measurement of a smaller unit than the whole closure: the
  # phase of each method of the closure goes to <conformance>.phases.
  # A conformance without evidence runs the block as it is.
  def self.observing(&)
    @trace ? @trace.observing(&) : yield
  end

  # Runs work of the verifier's own with the trace off: what it runs depends
  # on what an earlier run left, such as an archive install that a kept
  # folder skips, and none of it is what the conformance observes. A
  # conformance without evidence runs the block as it is.
  def self.aside(&)
    @trace ? @trace.aside(&) : yield
  end

  # { "gem path Owner#name@n" => body digest } for the noted lines that are
  # in a def of an installed gem or of the standard library, and how many
  # noted lines are in no def.
  def self.closure(seen, roots)
    methods = {}
    unnamed = 0
    seen.each do |file, lines|
      gem, path = ActiveDefinitions.place(file, roots)
      next unless gem && File.file?(file)
      source = File.read(file)
      lines.each_key do |line|
        method = MethodDigests.around(source, line) or next unnamed += 1
        methods["#{gem} #{path} #{method.key}"] = method.digest
      end
    end
    [methods.sort.to_h, unnamed]
  end

  # What one process saw: the closure, the lines in no def, and a finding
  # for each judged method.
  def self.part(seen, lock: MethodDigests.lock, roots: ActiveDefinitions.roots, reached: nil)
    methods, unnamed = closure(seen, roots)
    { "methods" => methods, "unnamed" => unnamed,
      "findings" => ActiveDefinitions.findings(lock, roots:, reached:).map { [_1.key, _1.state, _1.detail] } }
  end

  # Where a method stands when the parent and its children judged it apart,
  # the strongest first. A process that did not load the owner says nothing
  # (absent), and one that found the method displaced or off the list wins
  # over one that found it active.
  RANK = %w[displaced unlisted inactive active unsettled unreached absent].freeze

  # The parts of one conformance as one: the union of the closures, and per
  # method the strongest finding. A method that ran with two bodies in two
  # processes is named in two_bodies, which stops the run.
  def self.merge(parts)
    methods = {}
    two_bodies = []
    parts.each do |part|
      part.fetch("methods").each do |key, digest|
        two_bodies << key if methods.key?(key) && methods[key] != digest
        methods[key] ||= digest
      end
    end
    findings = parts.flat_map { _1.fetch("findings") }.group_by(&:first).map do |key, list|
      ActiveDefinitions::Finding.new(**%i[key state detail].zip(list.min_by { RANK.index(_1[1]) }).to_h)
    end
    [methods.sort.to_h, parts.sum { _1.fetch("unnamed") }, findings.sort_by(&:key), two_bodies.uniq.sort]
  end

  # reached is the reached methods of this lock by key, each with its body
  # in the archive, or nil to judge every method on the list.
  def self.facts(seen, lock: MethodDigests.lock, roots: ActiveDefinitions.roots, reached: nil, children: [])
    methods, unnamed, findings, two_bodies = merge([part(seen, lock:, roots:, reached:), *children])
    lines = methods.map { |key, digest| "#{key} #{digest}\n" }
    judged = reached || lock
    unlisted = methods.select do |key, digest|
      judged.key?(key) && !(lock.dig(key, "reviewed")&.key?(digest) && (reached.nil? || reached[key] == digest))
    end.keys
    definitions = ActiveDefinitions.summary(findings)
    [{ "ruby" => RUBY_DESCRIPTION,
       "definitions" => { "judged" => reached ? "reached" : "listed" }.merge(definitions),
       "closure" => { "form" => TreeDigest.form_name, "digest" => Digest::SHA256.hexdigest(lines.join), "methods" => methods.size,
                      "listed" => methods.count { lock.key?(_1.first) },
                      "reached" => reached && methods.count { reached.key?(_1.first) },
                      "ran_unlisted" => unlisted, "two_bodies" => two_bodies, "in_no_def" => unnamed } },
     lines]
  end

  # The gems a process loaded: each gem with a file in $LOADED_FEATURES, by
  # its id (name-version, with the platform, as the inventory names it),
  # with the SHA-256 of its archive from the inventory, or nil without one.
  # A loaded gem that inventory does not name, such as a path gem, goes to
  # the second hash, by its root folder with a count of its loaded files: a
  # result that stood on it cannot be kept by what the gems are, so it is
  # never dropped.
  #
  # specs is { root folder => id } of the activated gems, inventory is
  # { id => archive digest } or nil.
  def self.loaded(features, specs, inventory)
    roots = specs.sort_by { -_1.first.size }
    ids = features.filter_map { |file| roots.find { file.start_with?(_1.first) } }.tally
    known, outside = ids.partition { |(_, id), _| inventory.nil? || inventory.key?(id) }
    [known.to_h { |(_, id), _| [id, inventory&.fetch(id)] }.sort.to_h,
     outside.to_h { |(root, _), count| [root, count] }.sort.to_h]
  end

  def self.loaded_here(inventory)
    specs = Gem.loaded_specs.values.to_h { ["#{_1.full_gem_path}/", _1.full_name] }
    loaded($LOADED_FEATURES, specs, inventory)
  end

  # { id => value } of the gems this process can name (loaded_gems.rb): the
  # inventory that SIGFACTORY_INVENTORY names (inventory.rb), the lock the
  # process ran on, and the default gems of this Ruby. nil without an
  # inventory.
  def self.inventory
    file = ENV[INVENTORY].to_s
    return nil if file.empty?
    gems = JSON.parse(File.read(file, encoding: "UTF-8")).fetch("gems").to_h { [_1.fetch("id"), _1.fetch("sha256")] }
    LoadedGems.known(gems, @lockfile)
  end

  # The parent of a conformance joins its children before collecting their
  # parts. Other conformances may still be starting children, so give each
  # parent a sibling directory with no shared temporary ancestor to remove.
  def self.parts_folder(folder, name) = File.join(folder, "#{name}.parts")

  def self.write(folder, name, seen, reached_file = nil, marked = false)
    # A body digest is in a form (tree_digest.rb) that does not move with the
    # Prism version; the child still loads the Prism of the conformance, so a
    # parser with fields the form does not know cannot stand in for it. The
    # parent holds each part to its own form.
    pin = ENV[PRISM].to_s
    gem "prism", "= #{pin}" unless pin.empty? || defined?(Prism)
    require "json"
    require "fileutils"
    require_relative "active_definitions"
    reached = reached_file && ActiveDefinitions.reached(reached_file)
    parts = parts_folder(folder, name)
    if ENV[PART].to_s == name
      # A child of the conformance: its part goes beside the others, by its pid.
      FileUtils.mkdir_p(parts)
      gems, outside = loaded_here(inventory)
      written = part(seen, reached:).merge("form" => TreeDigest.form_name, "prism" => Prism::VERSION, "loaded" => gems, "loaded_outside" => outside,
        "locks" => [LoadedGems.digest(@lockfile)].compact)
      File.write(File.join(parts, "#{Process.pid}.json"), JSON.generate(written.merge("repository" => RepositoryInputs.record)))
      return
    end
    files = Dir.children(parts).grep(/\.json\z/).sort if File.directory?(parts)
    children = Array(files).map { JSON.parse(File.read(File.join(parts, _1))) }
    other = children.map { _1["form"] }.uniq - [TreeDigest.form_name]
    raise "#{name}: a child digested its methods in the form #{other.join(', ')}, not #{TreeDigest.form_name}" unless other.empty?
    facts, lines = facts(seen, reached:, children:)
    gems, outside = loaded_here(inventory)
    locks = [LoadedGems.digest(@lockfile)].compact
    children.each do |child|
      gems = gems.merge(child.fetch("loaded"))
      outside = outside.merge(child.fetch("loaded_outside")) { _2 + _3 }
      locks |= child.fetch("locks")
    end
    facts = facts.merge("loaded" => gems.sort.to_h, "loaded_outside" => outside.sort.to_h, "locks" => locks.sort)
    # Last, so the files this writer read for the facts are in it too.
    # A child that kept no record leaves none for the whole: what it read is not known.
    records = [RepositoryInputs.record, *children.map { _1["repository"] }]
    facts["repository"] = records.all? ? RepositoryInputs.merge(records) : nil
    FileUtils.mkdir_p(folder)
    File.write(File.join(folder, "#{name}.json"), "#{JSON.pretty_generate(facts)}\n")
    File.write(File.join(folder, "#{name}.closure"), lines.join)
    if marked
      names = { Trace::SETUP => "setup", Trace::OBSERVED => "observed", Trace::SETUP | Trace::OBSERVED => "both" }
      phases = {}
      seen.each do |file, lines|
        gem, path = ActiveDefinitions.place(file, ActiveDefinitions.roots)
        next unless gem && File.file?(file)
        source = File.read(file)
        lines.each do |line, phase|
          method = MethodDigests.around(source, line) or next
          key = "#{gem} #{path} #{method.key}"
          phases[key] = phases.fetch(key, 0) | phase
        end
      end
      File.write(File.join(folder, "#{name}.phases"), phases.sort.map { |key, phase| "#{key} #{names.fetch(phase)}\n" }.join)
    end
    if files
      files.each { File.delete(File.join(parts, _1)) }
      Dir.rmdir(parts)
    end
    facts.dig("definitions", "displaced").each do |key, detail|
      warn "premise stopped: #{key} is not the active definition: #{detail}"
    end
    facts.dig("closure", "two_bodies").each { warn "premise stopped: #{_1} ran with two bodies in the processes of #{name}" }
  end

  # The command that starts a child Ruby of the conformance, such as one that
  # runs on gems installed from the archives, so that the methods the child
  # runs count for the conformance. Unchanged when no evidence is kept.
  #
  #   Open3.capture2(*RunEvidence.child(env, RbConfig.ruby, script, ...))
  #
  # The conformance may start the child in an environment that Bundler restored,
  # so the folder and the reached file go to it by their full paths.
  def self.child(env, ruby, *arguments)
    return [env, ruby, *arguments] unless @name
    prism = Gem.loaded_specs["prism"]&.version.to_s
    [env.merge(FOLDER => @folder, REACHED => @reached.to_s, PART => @name, PRISM => prism, INVENTORY => ENV[INVENTORY]), ruby, "-r", File.expand_path(__FILE__), *arguments]
  end

  def self.watch(folder, reached = ENV[REACHED].to_s)
    # Both paths are settled now: the conformance can change the directory
    # before it ends. A missing file is said before the conformance runs,
    # because at its end the conformance's exit status is already chosen.
    folder = File.expand_path(folder)
    reached = reached.empty? ? nil : File.expand_path(reached)
    abort "#{REACHED} names #{reached}, which is not a file" unless reached.nil? || File.file?(reached)
    ENV[INVENTORY] = File.expand_path(ENV[INVENTORY]) unless ENV[INVENTORY].to_s.empty?
    # The lock this process runs on, found now, from the directory it
    # starts in, as Bundler found it.
    require_relative "loaded_gems"
    @lockfile = LoadedGems.lockfile(ENV)
    # A child writes its part under the conformance's name, not its own: it can
    # be the conformance's own file run again, or -e.
    name = ENV[PART].to_s.empty? ? File.basename($PROGRAM_NAME, ".rb") : ENV[PART]
    unless ENV[PART].to_s == name
      @folder, @reached, @name = folder, reached, name
      # Parts that an earlier run of this conformance left do not count.
      Dir[File.join(parts_folder(folder, name), "*.json")].each { File.delete(_1) }
    end
    # What the run stands on in this repository, from now on; what it
    # writes to the evidence folder and the kept results is its output.
    require_relative "repository_inputs"
    RepositoryInputs.watch(File.expand_path("../..", __dir__), skip: [folder, ENV["SIGFACTORY_CONFORMANCE_CACHE"]])
    trace = @trace = Trace.new
    @owner = Process.pid
    @evidence_folder, @evidence_name = folder, name
    # Registered first, so it runs after the conformance's own at_exit blocks,
    # such as a test run. A forked child leaves no evidence of its own, unless
    # it took a conformance's name (adopt).
    at_exit { write(folder, @evidence_name, trace.stop, reached, trace.marked) if Process.pid == @owner }
    trace.start
  end

  # A process that boots what every conformance of a kind boots first, and
  # then forks one child for each (conformance_server.rb), calls server
  # first: it is no conformance and leaves no evidence. It still traces its
  # boot, which each child holds as its own. It calls serve when the boot
  # ends: what it does from there on is not traced, so each child starts
  # from the methods that the boot ran, as a conformance that booted alone.
  def self.server
    @owner = nil
  end

  def self.serve
    @owner = nil
    @trace&.pause
  end

  # The forked child of serve, which runs the conformance name: it leaves
  # the evidence under that name when it ends, as a conformance started
  # alone does, and traces again from here.
  def self.adopt(name)
    @name = @evidence_name = name
    @owner = Process.pid
    # A conformance started alone clears its parts before it watches the
    # files of the repository, so this one does not note the glob either.
    clear = -> { Dir[File.join(parts_folder(@evidence_folder, name), "*.json")].each { File.delete(_1) } }
    defined?(RepositoryInputs) ? RepositoryInputs.quietly(&clear) : clear.call
    @trace&.start
  end
end

RunEvidence.watch(ENV.fetch(RunEvidence::FOLDER)) unless ENV[RunEvidence::FOLDER].to_s.empty?
