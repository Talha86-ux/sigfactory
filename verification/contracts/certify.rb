# frozen_string_literal: true

# Writes the certificate of one contract for one run: the Lean file that
# the contract's `certify` gives from the contract's folder of that run.
#
#   ruby certify.rb CONTRACT FOLDER
#     writes FOLDER/Checks.lean, or nothing when the contract has no `certify`,
#     and prints the LEAN_PATH for the file: the folders of the models it
#     imports, built once a run under SIGFACTORY_LEAN_BUILD (lean_build.rb).
#     The build is made here, in the process that already loaded the
#     contracts, so a run starts no second Ruby for each certificate.
#   ruby certify.rb --each FOLDERS TIMES CONTRACT...
#     does the same for each contract, with FOLDERS/CONTRACT as its folder
#     and the LEAN_PATH in FOLDERS/CONTRACT/lean_path, and writes a line to
#     TIMES for each contract: its name and the milliseconds it took. It
#     loads the contracts once and forks a process for each certificate,
#     as many at a time as SIGFACTORY_JOBS says (the processors by
#     default): loading them took most of each certificate's time. It
#     prints the stderr of each certificate in the order of the contracts,
#     and fails after them all when one failed.
#
# Boundary: it knows a contract's `certificate` and lean_build.rb, and
# nothing of what a certificate says.

require "etc"
require "fileutils"
require "tmpdir"
require_relative "contracts"
require_relative "lean_build"

abort "#{Contracts::LeanBuild::KEPT} names no folder: the build would go when this process ends" if ENV.fetch(Contracts::LeanBuild::KEPT, "") == ""
contracts = Contracts.all

# The certificate of one contract, with the LEAN_PATH written to `out`.
certify = lambda do |name, folder, out|
  contract = contracts.find { _1.name == name } or abort "no contract is named #{name}"
  text = contract.implementation.certificate(folder)
  next unless text
  File.write(File.join(folder, "Checks.lean"), text)
  begin
    out.puts Contracts::LeanBuild.of(contract, contracts)
  rescue Contracts::LeanBuild::Failed => e
    abort e.message
  end
end

if ARGV.first == "--each"
  _, root, times, *names = ARGV
  abort "usage: certify.rb --each FOLDERS TIMES CONTRACT..." unless root && times
  limit = Integer(ENV.fetch("SIGFACTORY_JOBS", "").then { _1.empty? ? Etc.nprocessors.to_s : _1 })
  held = Dir.mktmpdir("certify-")
  errors = names.each_with_index.to_h { |name, index| [name, File.join(held, "#{index}.err")] }
  started = {}
  finished = {}
  running = {}
  pending = names.dup
  until pending.empty? && running.empty?
    while running.size < limit && (name = pending.shift)
      started[name] = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      folder = File.join(root, name)
      running[fork do
        $stderr.reopen(errors.fetch(name), "w")
        File.open(File.join(folder, "lean_path"), "w") { certify.(name, folder, _1) }
        exit!(0)
      rescue SystemExit => e
        $stderr.flush
        exit!(e.status)
      rescue Exception => e # rubocop:disable Lint/RescueException
        warn e.full_message(highlight: false)
        $stderr.flush
        exit!(1)
      end] = name
    end
    pid, status = Process.wait2
    name = running.delete(pid)
    finished[name] = [status.success?, Process.clock_gettime(Process::CLOCK_MONOTONIC) - started.fetch(name)]
  end
  File.write(times, names.map { "#{_1}\t#{(finished.fetch(_1).last * 1000).round}\n" }.join)
  names.each { $stderr.write(File.read(errors.fetch(_1))) }
  FileUtils.remove_entry(held)
  failed = names.find { !finished.fetch(_1).first }
  abort "the certificate of #{failed} failed" if failed
else
  name, folder = ARGV
  abort "usage: certify.rb CONTRACT FOLDER" unless name && folder && ARGV.size == 2
  certify.(name, folder, $stdout)
end
