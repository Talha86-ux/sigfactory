# frozen_string_literal: true

# Writes what a replay stood on when the replay ends. Load it before the
# replay, in the bundle the replay runs in:
#
#   SIGFACTORY_RUN_EVIDENCE=<folder> bundle exec ruby -r <this file> <replay> ...
#
# A reviewed method body (method_digests.rb) does not say what ran. The
# same body can act in another way when another definition answers for
# its name, when a method it calls changed, or when Ruby itself did. So a
# run leaves three facts, in <folder>/<replay name>.json:
#
#   ruby         the Ruby that ran
#   definitions  for the methods on the reviewed list, how many are the
#                active definition here, and each one that another
#                definition displaced (active_definitions.rb)
#   closure      the methods of gems and of the standard library that ran:
#                how many, the digest of them all, and each listed method
#                that ran with a body that is not on the list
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

  def self.facts(seen, lock: MethodDigests.lock, roots: ActiveDefinitions.roots)
    methods, unnamed = closure(seen, roots)
    lines = methods.map { |key, digest| "#{key} #{digest}\n" }
    unlisted = methods.select { |key, digest| lock.key?(key) && !lock.dig(key, "reviewed")&.key?(digest) }.keys
    [{ "ruby" => RUBY_DESCRIPTION,
       "definitions" => ActiveDefinitions.summary(ActiveDefinitions.findings(lock, roots:)),
       "closure" => { "digest" => Digest::SHA256.hexdigest(lines.join), "methods" => methods.size,
                      "listed" => methods.count { lock.key?(_1.first) }, "ran_unlisted" => unlisted, "in_no_def" => unnamed } },
     lines]
  end

  def self.write(folder, name, seen)
    require "json"
    require "fileutils"
    require_relative "active_definitions"
    facts, lines = facts(seen)
    FileUtils.mkdir_p(folder)
    File.write(File.join(folder, "#{name}.json"), "#{JSON.pretty_generate(facts)}\n")
    File.write(File.join(folder, "#{name}.closure"), lines.join)
    facts.dig("definitions", "displaced").each do |key, detail|
      warn "premise stopped: #{key} is not the active definition: #{detail}"
    end
  end

  def self.watch(folder)
    trace = Trace.new
    pid = Process.pid
    # Registered first, so it runs after the replay's own at_exit blocks,
    # such as a test run. A forked child leaves no evidence of its own.
    at_exit { write(folder, File.basename($PROGRAM_NAME, ".rb"), trace.stop) if Process.pid == pid }
    trace.start
  end
end

RunEvidence.watch(ENV.fetch(RunEvidence::FOLDER)) unless ENV[RunEvidence::FOLDER].to_s.empty?
