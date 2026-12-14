# frozen_string_literal: true

# Writes what a replay stood on when the replay ends. Load it before the
# replay, in the bundle the replay runs in:
#
#   SIGFACTORY_RUN_EVIDENCE=<folder> SIGFACTORY_REACHED=<file> \
#     bundle exec ruby -r <this file> <replay> ...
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
# run leaves three facts, in <folder>/<replay name>.json:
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
#
# and the closure itself in <folder>/<replay name>.closure, one method a
# line with its body digest, sorted, so two runs compare with diff. A
# closure that is the same on two locks says that the replay ran the same
# Ruby code on both.
#
# The closure holds what ran, not what could run: a callee that only other
# arguments reach is not in it.
#
# This file requires nothing until the replay ends, so it does not choose a
# version of a gem before the replay does.
module RunEvidence
  FOLDER = "SIGFACTORY_RUN_EVIDENCE"
  REACHED = "SIGFACTORY_REACHED"

  # Notes the def line of each Ruby method that is called. A method that
  # define_method made is noted at its block, and counts for the def
  # around that block.
  class Trace
    def initialize
      @seen = {}
      @point = TracePoint.new(:call) { (@seen[_1.path] ||= {})[_1.lineno] = true }
    end

    def start = @point.enable

    def stop
      @point.disable
      @seen
    end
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

  # reached is the reached methods of this lock by key, each with its body
  # in the archive, or nil to judge every method on the list.
  def self.facts(seen, lock: MethodDigests.lock, roots: ActiveDefinitions.roots, reached: nil)
    methods, unnamed = closure(seen, roots)
    lines = methods.map { |key, digest| "#{key} #{digest}\n" }
    judged = reached || lock
    unlisted = methods.select do |key, digest|
      judged.key?(key) && !(lock.dig(key, "reviewed")&.key?(digest) && (reached.nil? || reached[key] == digest))
    end.keys
    definitions = ActiveDefinitions.summary(ActiveDefinitions.findings(lock, roots:, reached:))
    [{ "ruby" => RUBY_DESCRIPTION,
       "definitions" => { "judged" => reached ? "reached" : "listed" }.merge(definitions),
       "closure" => { "digest" => Digest::SHA256.hexdigest(lines.join), "methods" => methods.size,
                      "listed" => methods.count { lock.key?(_1.first) },
                      "reached" => reached && methods.count { reached.key?(_1.first) },
                      "ran_unlisted" => unlisted, "in_no_def" => unnamed } },
     lines]
  end

  def self.write(folder, name, seen, reached_file = nil)
    require "json"
    require "fileutils"
    require_relative "active_definitions"
    facts, lines = facts(seen, reached: reached_file && ActiveDefinitions.reached(reached_file))
    FileUtils.mkdir_p(folder)
    File.write(File.join(folder, "#{name}.json"), "#{JSON.pretty_generate(facts)}\n")
    File.write(File.join(folder, "#{name}.closure"), lines.join)
    facts.dig("definitions", "displaced").each do |key, detail|
      warn "premise stopped: #{key} is not the active definition: #{detail}"
    end
  end

  def self.watch(folder, reached = ENV[REACHED].to_s)
    # Both paths are settled now: the replay can change the directory
    # before it ends. A missing file is said before the replay runs,
    # because at its end the replay's exit status is already chosen.
    folder = File.expand_path(folder)
    reached = reached.empty? ? nil : File.expand_path(reached)
    abort "#{REACHED} names #{reached}, which is not a file" unless reached.nil? || File.file?(reached)
    trace = Trace.new
    pid = Process.pid
    # Registered first, so it runs after the replay's own at_exit blocks,
    # such as a test run. A forked child leaves no evidence of its own.
    at_exit { write(folder, File.basename($PROGRAM_NAME, ".rb"), trace.stop, reached) if Process.pid == pid }
    trace.start
  end
end

RunEvidence.watch(ENV.fetch(RunEvidence::FOLDER)) unless ENV[RunEvidence::FOLDER].to_s.empty?
