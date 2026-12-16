# frozen_string_literal: true

# Boots the application once for the conformances of one kind, and forks a
# child for each: a conformance that boots the application spent most of
# its own time on that boot. Start it as a conformance is started, in the
# same folder, bundle, and environment, with the run evidence:
#
#   bundle exec ruby -r run_evidence.rb conformance_server.rb FOLDER memory|plain
#
# "memory" is the kind whose conformances say `database: :memory`: the
# boot then reads a database in memory, as Conformance.run sets it before
# it boots. "plain" is the kind that names no database. The server does before the boot what such a conformance does
# before its boot, and nothing else, so each child starts from the state
# and the traced methods of a conformance that booted alone. When the boot
# ends it writes FOLDER/ready, and after that it traces nothing
# (RunEvidence.serve).
#
# A request is a line on the FIFO FOLDER/requests that names a folder.
# That folder holds `request`: the variable SIGFACTORY_OBSERVED of the
# step, the folder and the Gemfile the step runs in, the
# conformance and its arguments, each ended by a NUL. The server forks a
# child that takes the conformance's name for its evidence
# (RunEvidence.adopt), writes to `stdout` and `stderr` in the request's
# folder, after what the boot printed (a conformance that boots alone
# prints that too), and loads the conformance as the program. The exit
# status goes to the FIFO `reply` there, as a line.
#
# Each child is forked from the booted parent, never from another child,
# and the parent runs no conformance: nothing a conformance does reaches
# another. A request from another folder or bundle than the server's is
# refused with status 2, as it would boot another application.
#
# The line `stop` ends the server once each child it forked has ended.

# The server is no conformance, even when its boot fails: it leaves no
# evidence of its own.
RunEvidence.server if defined?(RunEvidence)
kind = ARGV.fetch(1, nil)
raise "usage: conformance_server.rb FOLDER memory|plain" unless ARGV.size == 2 && %w[memory plain].include?(kind)

folder = ARGV.fetch(0)
# What a conformance does before it boots: it loads the form, and sets the
# database in memory when it says so (contracts/conformance.rb).
require_relative "../contracts/conformance"
ENV["DATABASE_URL"] = "sqlite3::memory:" if kind == "memory"
require File.expand_path("config/environment")
RunEvidence.serve if defined?(RunEvidence)

# The children run no fork hook (below), so none of them drops the
# database connections it inherits, as Active Record's hook would: two
# children would share one. A boot that left a connection open is not
# served, and each of its conformances boots alone. ObjectSpace finds the
# pools of every handler on every version of Active Record.
if defined?(ActiveRecord::ConnectionAdapters::ConnectionPool) &&
    ObjectSpace.each_object(ActiveRecord::ConnectionAdapters::ConnectionPool).any?(&:connected?)
  warn "conformance_server: the boot left a database connection open, so its conformances boot alone"
  exit!(1)
end

$stdout.flush
$stderr.flush
boot_out = File.binread(File.join(folder, "boot.out"))
boot_err = File.binread(File.join(folder, "boot.err"))
# What the server itself says from here on is kept apart from the boot's.
$stderr.reopen(File.join(folder, "server.err"), "a")
$stdout.reopen(File::NULL, "w")
here = Dir.pwd
# With no BUNDLE_GEMFILE, Bundler reads the Gemfile of the folder.
bundle = ENV["BUNDLE_GEMFILE"].to_s.empty? ? File.join(here, "Gemfile") : ENV["BUNDLE_GEMFILE"]
requests = File.open(File.join(folder, "requests"), "r+")
File.write(File.join(folder, "ready.part"), "")
File.rename(File.join(folder, "ready.part"), File.join(folder, "ready"))

# Kernel#fork calls Process._fork, and a gem may prepend a hook to it that
# runs in the child: the debug gem reactivates its session there, and
# Active Support runs its after-fork callbacks. A conformance that boots
# alone runs neither, and the evidence would record their methods. So the
# server calls the _fork that Ruby defines, under every prepended one.
raw_fork = Process.method(:_fork)
raw_fork = raw_fork.super_method while raw_fork.owner != Process.singleton_class

waiting = []
while (line = requests.gets)
  line = line.chomp
  break if line == "stop"

  place = line
  observed, cwd, gemfile, conformance, *arguments = File.binread(File.join(place, "request")).split("\0")
  if cwd != here || File.expand_path(gemfile.to_s) != File.expand_path(bundle)
    File.write(File.join(place, "stderr"), "conformance_server: #{conformance} runs in #{cwd} on #{gemfile}, not in #{here} on #{bundle}\n")
    File.write(File.join(place, "reply"), "2\n")
    next
  end
  pid = raw_fork.call
  if pid.zero?
    requests.close
    ENV["SIGFACTORY_OBSERVED"] = observed
    File.binwrite(File.join(place, "stdout"), boot_out)
    File.binwrite(File.join(place, "stderr"), boot_err)
    $stdout.reopen(File.join(place, "stdout"), "a")
    $stderr.reopen(File.join(place, "stderr"), "a")
    RunEvidence.adopt(File.basename(conformance, ".rb")) if defined?(RunEvidence)
    $PROGRAM_NAME = conformance
    ARGV.replace(arguments)
    load conformance
    # As a program ends: at_exit runs, and an exception the conformance
    # raises has already left through the top level, as it would there.
    exit
  end
  waiting << Thread.new(pid, place) do |child, reply|
    _, ended = Process.wait2(child)
    code = ended.exitstatus || (128 + ended.termsig)
    File.write(File.join(reply, "reply"), "#{code}\n")
  end
end
waiting.each(&:join)
exit!(0)
