# frozen_string_literal: true

# Measure one shop per release in a temporary folder. The only shared
# inputs are a local gem repository and the unchanged reviewed list.
# Run in the verifier bundle. See README.md for the archive layout.
require_relative "rails_evidence"
require_relative "rails_standing"

module RailsReleases
  SHOP = File.expand_path("../../test/fixture/shop", __dir__)

  # File sources can leave the checksum column empty. Keep a checksum
  # already given by the lock so a different archive cannot replace it.
  def self.anchor(lock, cache)
    head, tail = lock.split("\nCHECKSUMS\n", 2)
    raise "Bundle the shop with checksums" unless tail
    body = tail.gsub(/^  (\S+) \((\S+)\)$/) do |line|
      file = File.join(cache, "#{$1}-#{$2}.gem")
      File.file?(file) ? "#{line} sha256=#{Digest::SHA256.file(file).hexdigest}" : line
    end
    "#{head}\nCHECKSUMS\n#{body}"
  end

  def self.prepare(app, repo, version, bundle)
    raise ArgumentError, version unless Gem::Version.correct?(version)
    FileUtils.mkdir_p(app)
    %w[app bin config db vendor Gemfile].each { FileUtils.cp_r(File.join(SHOP, _1), app) }
    gemfile = File.join(app, "Gemfile")
    NeighbourLock.pin(gemfile, "rails", version)
    File.write(gemfile, File.read(gemfile).sub('"https://rubygems.org"', "file://#{repo}".dump))
    Bundler.with_unbundled_env do
      env = { "BUNDLE_GEMFILE" => gemfile, "BUNDLE_FROZEN" => "false" }
      system(env, "bundle", "config", "set", "--local", "path", bundle, chdir: app, exception: true)
      system(env, "bundle", "install", "--quiet", chdir: app, exception: true)
    end
    file = File.join(app, "Gemfile.lock")
    File.write(file, anchor(File.read(file), File.join(repo, "gems")))
  end

  def self.measure(app, cache, output, previous)
    report = RailsReview.compare(app, cache, previous)
    FileUtils.cp([File.join(app, "Gemfile.lock"), File.join(app, "review.diff")], output)
    lock = File.read(File.join(app, "Gemfile.lock"))
    result = Tempfile.create("questions") do |file|
      old = ENV[MethodDigests::OBSERVED]
      begin
        ENV[MethodDigests::OBSERVED] = file.path
        RailsEvidence.new(app, cache, output).run(report.fetch(:changes))
      ensure
        ENV[MethodDigests::OBSERVED] = old
      end
    end
    closures = result.delete(:closures) || {}
    folders = RailsStanding.folders(lock, cache, closures)
    remaining = RailsStanding.remaining(report[:changes], report[:digests], closures)
    report.merge(result).merge(folders:, remaining:, by_text: folders.values.count("text"),
      after_run: result[:boot_error] ? nil : folders.values.count { %w[text observed].include?(_1) },
      covered: report[:changes].size - remaining.values.flat_map(&:keys).uniq.size)
  end

  def self.run(repo, out, versions)
    cache = File.join(repo, "gems")
    previous = nil
    Dir.mktmpdir do |root|
      versions.each do |version|
        raise ArgumentError, version unless Gem::Version.correct?(version)
        output = File.join(out, version)
        Dir.mkdir(output)
        app = File.join(root, version)
        prepare(app, repo, version, File.join(root, "bundle"))
        report = measure(app, cache, output, previous)
        previous = report[:digests]
        File.write(File.join(output, "report.json"), JSON.pretty_generate(report))
        puts JSON.generate(report.slice(:methods, :by_text, :after_run, :covered, :shipped, :new_bodies, :boot_error).merge(version:))
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  repo, out, *versions = ARGV
  abort "usage: rails_releases.rb REPOSITORY NEW_OUTPUT VERSION..." if versions.empty?
  Dir.mkdir(out)
  RailsReleases.run(File.expand_path(repo), File.expand_path(out), versions)
end
