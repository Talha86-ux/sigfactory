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

# A gem may prepend a hook to Process._fork, which Kernel#fork runs in
# the child and a process booted alone never runs: the debug gem
# reactivates its session there, and its methods then join the evidence
# of every child. Forking under such hooks with Ruby's own _fork was
# refused: a gem whose hook did not run is left in a state it does not
# expect, and a child of a target that loads the debug gem never ended.
# So the server serves a boot only where each hook is one that has
# nothing to undo in it: Active Support's, whose callbacks are Rails' own
# (Active Record drops its pools, which hold no connection, and the
# evented file checker starts its listener again), and sqlite3's, which
# closes the writable databases the child inherits, of which there are
# none. Otherwise each conformance of the kind boots alone, and the
# server says why on its boot's error output.
RESTORING = %w[
  active_record/connection_adapters/pool_config.rb
  active_support/evented_file_update_checker.rb
].freeze
# The check loads nothing: a constant that autoloads would run its file
# untraced in the parent, and a child would then miss what a process
# booted alone records when it loads the file itself. So a hook is known
# by its name, and a library is asked only when its file was loaded.
loaded = ->(file) { $LOADED_FEATURES.any? { _1.end_with?("/#{file}") } }
hooks = Process.singleton_class.ancestors.take_while { _1 != Process.singleton_class }
  .select { _1.method_defined?(:_fork, false) || _1.private_method_defined?(:_fork, false) }
  .map { Module.instance_method(:name).bind_call(_1) || _1.inspect }
undoing = hooks - %w[ActiveSupport::ForkTracker::CoreExt SQLite3::ForkSafety::CoreExt]
if hooks.include?("ActiveSupport::ForkTracker::CoreExt")
  callbacks = ActiveSupport::ForkTracker.instance_variable_get(:@callbacks) || []
  undoing += callbacks.filter_map do |callback|
    file = callback.source_location&.first.to_s
    "an after-fork callback of #{file}" unless RESTORING.any? { file.end_with?("/#{_1}") }
  end
end
if loaded.("active_record/connection_adapters/abstract/connection_pool.rb") &&
    ObjectSpace.each_object(ActiveRecord::ConnectionAdapters::ConnectionPool).any?(&:connected?)
  undoing << "the drop of a database connection the boot left open"
end
if hooks.include?("SQLite3::ForkSafety::CoreExt")
  open = (SQLite3::ForkSafety.instance_variable_get(:@databases) || []).any? do |database|
    database.weakref_alive? && !database.closed? && !database.readonly?
  rescue WeakRef::RefError
    false
  end
  undoing << "the close of a writable sqlite database the boot left open" if open
end
unless undoing.empty?
  warn "conformance_server: a child would run #{undoing.join(", ")}, which a process booted alone does not, so the conformances boot alone"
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
  pid = fork
  if pid.nil?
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
    # Without a reader the open of a FIFO for writing waits, and a step
    # that passed its bound has closed its end: so the open does not wait,
    # and a reply nobody reads is dropped, as the step already failed.
    begin
      File.open(File.join(reply, "reply"), File::WRONLY | File::NONBLOCK) { _1.write("#{code}\n") }
    rescue Errno::ENXIO, Errno::ENOENT
      nil
    end
  end
end
waiting.each(&:join)
exit!(0)
