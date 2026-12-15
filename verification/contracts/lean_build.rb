# frozen_string_literal: true

# Builds the Lean models that the certificate of a contract imports, and
# keeps what it built for the rest of the run. check.sh, the tests of a
# contract, and certify.rb (for portable_check.sh) all ask here, so a
# model is built once a run however many of them read it.
#
#   ruby lean_build.rb --cases MODEL
#     prints what `lean --run MODEL` prints, with the shared files the
#     model imports built and on LEAN_PATH.
#   ruby lean_build.rb --all
#     builds the models of every contract that has one, several at a time,
#     prints the path from verification/ of each Lean file it built (the
#     models and the shared files they import), and names each model that
#     does not build.
#
# The kept folder is SIGFACTORY_LEAN_BUILD, or a temporary one that goes
# when the process ends. Each model is kept under a key of the Lean
# version, its own name and text, and the key of each model built before
# it, so a changed model, or a changed model before it, is built again and
# never served from an older build. The path a contract gets names only
# the models of its list: an import that the contract does not declare
# with `certifies_with` fails, as in a run of one contract alone.
#
# It knows the list of models of a contract (Contracts.models) and Lean's
# command line, and nothing of what a certificate says.

require "digest"
require "etc"
require "fileutils"
require "open3"
require "tmpdir"
require_relative "contracts"

module Contracts
  module LeanBuild
    KEPT = "SIGFACTORY_LEAN_BUILD"
    CHECKOUT = File.expand_path("../..", __dir__)

    # A model that Lean does not build, with what Lean printed.
    class Failed < StandardError; end

    @lock = Mutex.new

    # The LEAN_PATH for the certificate of the contract.
    def self.of(contract, contracts = Contracts.all) = models(Contracts.models(contract, contracts))

    # The LEAN_PATH that holds these models built, in this order: each one
    # is built with the ones before it on LEAN_PATH. Each model is kept in
    # a folder of its own, keyed by its text and the keys of the ones
    # before it, so a model that several contracts certify with is built
    # once, and the path holds only the models of this list.
    def self.models(paths)
      folders = []
      paths.reduce(Digest::SHA256.hexdigest(version)) do |before, path|
        key = Digest::SHA256.hexdigest([before, File.basename(path), File.binread(path)].join("\0"))
        folders << built(path, File.join(root, key), folders)
        key
      end
      folders.join(File::PATH_SEPARATOR)
    end

    # What `lean --run` prints for a model that prints its cases, with the
    # shared files it imports on LEAN_PATH.
    def self.cases(model)
      path = File.expand_path(model)
      imported = models(Contracts.shared(path))
      printed, errors, status = Open3.capture3({ "LEAN_PATH" => imported }, "lean", "--run", File.basename(path), chdir: File.dirname(path))
      raise Failed, "#{model} does not run:\n#{errors}" unless status.success?
      printed
    end

    def self.built(path, folder, imported)
      return folder if File.directory?(folder)
      making = Dir.mktmpdir("making-", root)
      begin
        olean = File.join(making, "#{File.basename(path, '.lean')}.olean")
        # Lean names the module by the file's path from where it runs, and
        # an import names a bare file: so it runs in the model's folder.
        printed, status = Open3.capture2e({ "LEAN_PATH" => [*imported, making].join(File::PATH_SEPARATOR) },
          "lean", "-o", olean, File.basename(path), chdir: File.dirname(File.expand_path(path)))
        raise Failed, "#{path} does not build:\n#{printed}" unless status.success?
        # Another process may have built the same key meanwhile: its build
        # is the same, so the first to land stays.
        begin
          File.rename(making, folder)
        rescue Errno::EEXIST, Errno::ENOTEMPTY
          FileUtils.remove_entry(making)
        end
      rescue StandardError
        FileUtils.remove_entry(making) if File.exist?(making)
        raise
      end
      folder
    end

    # The version line of the lean on the PATH: two versions do not read
    # each other's builds.
    def self.version
      @lock.synchronize do
        @version ||= begin
          printed, status = Open3.capture2e("lean", "--version")
          raise Failed, "lean --version failed:\n#{printed}" unless status.success?
          printed
        end
      end
    end

    def self.root
      @lock.synchronize do
        @root ||= if (named = ENV.fetch(KEPT, "")) != ""
          kept = File.expand_path(named)
          if kept == CHECKOUT || kept.start_with?("#{CHECKOUT}/")
            raise ArgumentError, "#{KEPT} names #{kept}, inside the checkout; name a folder outside it"
          end
          FileUtils.mkdir_p(kept)
          kept
        else
          made = Dir.mktmpdir("sigfactory-lean-")
          at_exit { FileUtils.remove_entry(made) if File.exist?(made) }
          made
        end
      end
    end

    # Forgets the kept folder, for a test that names another one.
    def self.reset! = @lock.synchronize { @root = nil }
  end
end

if $PROGRAM_NAME == __FILE__
  args = ARGV
  case args
  in ["--all"]
    contracts = Contracts.all
    queue = Queue.new
    contracts.select(&:model).each { queue << _1 }
    queue.close
    failures = Queue.new
    built = Queue.new
    jobs = Integer(ENV.fetch("SIGFACTORY_CHECK_JOBS", Etc.nprocessors.to_s))
    Array.new(jobs) do
      Thread.new do
        while (contract = queue.pop)
          begin
            paths = Contracts.models(contract, contracts)
            Contracts::LeanBuild.models(paths)
            built << paths
          rescue Contracts::LeanBuild::Failed, Contracts::Refused => e
            failures << "#{contract.folder}: #{e.message}"
          end
        end
      end
    end.each(&:join)
    failures.close
    failed = []
    while (failure = failures.pop)
      failed << failure
    end
    failed.sort.each { warn _1 }
    root = File.expand_path("..", __dir__)
    built.close
    files = []
    while (paths = built.pop)
      files.concat(paths)
    end
    files.uniq.sort.each { puts File.expand_path(_1).delete_prefix("#{root}/") }
    exit(failed.empty? ? 0 : 1)
  in ["--cases", model]
    begin
      print Contracts::LeanBuild.cases(model)
    rescue Contracts::LeanBuild::Failed => e
      abort e.message
    end
  else
    abort "usage: lean_build.rb --all | --cases MODEL"
  end
end
