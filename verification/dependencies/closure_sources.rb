# frozen_string_literal: true

# Digests the methods of a run's closure (run_evidence.rb) from the sources
# a lock names, with no gem loaded. A closure line says which method of
# which gem ran with which body; here the same method is read from the
# archive of the gem's locked version in the cache (or from the checkout of
# a git gem), and from Ruby's own library for the gem "ruby". So a machine
# that holds only a lock and its archives can say whether the bodies a
# conformance ran elsewhere are the bodies it would run.
#
#   ruby verification/dependencies/closure_sources.rb LOCKFILE CACHE CLOSURE [--git DIR] [--json]
#
# DIR is where Bundler checked out git gems (<bundle path>/bundler/gems).
# Each line of the closure is one of:
#
#   same        the source of the lock holds the method with the closure's body
#   differs     it holds the method with another body
#   unsourced   it does not hold the method, with the reason
#
# The exit status is 0 when every line is the same.
require "bundler"
require "digest"
require "json"
require "rbconfig"
require "rubygems/package"
require "stringio"
require "zlib"
require_relative "method_digests"

module ClosureSources
  Line = Struct.new(:gem, :path, :key, :digest, :state, :reason, keyword_init: true)

  # Where the files of each locked gem are: an archive in the cache or a
  # folder. A gem name the lock does not hold maps to nothing.
  class Sources
    def initialize(lockfile, cache, git: nil)
      text = File.read(lockfile)
      parsed = Bundler::LockfileParser.new(text)
      @checksums = text.scan(/^  (\S+) \((\S+)\) sha256=([0-9a-f]{64})$/).to_h { |n, v, h| ["#{n}-#{v}", h] }
      @specs = parsed.specs.group_by(&:name)
      @bundler = parsed.bundler_version
      @cache = cache
      @git = git
      @files = {}
    end

    # { path => source } of a gem, or a reason it has none.
    def files(name)
      @files[name] ||= name == "ruby" ? ruby_files : gem_files(name)
    end

    private

    def ruby_files = Folder.new(RbConfig::CONFIG.fetch("rubylibdir"))

    def gem_files(name)
      return bundler_files if name == "bundler"
      specs = @specs[name] or return "not in the lock"
      return git_files(specs.first) if specs.first.source.is_a?(Bundler::Source::Git)
      return "a path gem" if specs.first.source.is_a?(Bundler::Source::Path)
      # Bundler installs the variant for this platform; a lock may also
      # name the plain ruby one, so the one with a platform comes first.
      ids = specs.select { Gem::Platform.match_spec?(_1) }.sort_by { _1.platform.to_s == "ruby" ? 1 : 0 }.map(&:full_name)
      id = ids.find { File.file?(File.join(@cache, "#{_1}.gem")) } or return "no archive of #{ids.first || name} in the cache"
      archived(id)
    end

    # Bundler runs as the version the lock was bundled with, which the lock
    # names apart from its gems.
    def bundler_files = @bundler ? archived("bundler-#{@bundler}") : "not in the lock"

    def archived(id)
      file = File.join(@cache, "#{id}.gem")
      return "no archive of #{id} in the cache" unless File.file?(file)
      sum = @checksums[id]
      return "the archive of #{id} does not match the lock" if sum && sum != Digest::SHA256.file(file).hexdigest
      archive(file)
    end

    # A git gem lives in <DIR>/<repo>-<revision 12>/, the gem in it at the
    # folder its gemspec is in.
    def git_files(spec)
      return "a git gem and no --git folder" unless @git
      revision = spec.source.revision[0, 12]
      roots = Dir[File.join(@git, "*-#{revision}")]
      root = roots.find { File.file?(File.join(_1, spec.name, "#{spec.name}.gemspec")) }&.then { File.join(_1, spec.name) } ||
             roots.find { File.file?(File.join(_1, "#{spec.name}.gemspec")) }
      root ? Folder.new(root) : "no checkout of #{spec.name} at #{revision}"
    end

    def archive(file)
      files = {}
      File.open(file, "rb") do |io|
        Gem::Package::TarReader.new(io) do |outer|
          data = outer.find { _1.full_name == "data.tar.gz" } or return "no payload in #{File.basename(file)}"
          Zlib::GzipReader.wrap(StringIO.new(data.read)) do |gz|
            Gem::Package::TarReader.new(gz) { |tar| tar.each { files[_1.full_name] = _1.read if _1.file? && _1.full_name.end_with?(".rb") } }
          end
        end
      end
      files
    end
  end

  # A folder read as { path => source }, a file at a time.
  class Folder
    def initialize(root) = @root = root

    def [](path)
      file = File.join(@root, path)
      File.read(file) if File.file?(file)
    end
  end

  def self.lines(closure) =
    File.readlines(closure, chomp: true).map do
      gem, path, key, digest = _1.split(" ")
      Line.new(gem:, path:, key:, digest:)
    end

  def self.check(lockfile, cache, closure, git: nil)
    sources = Sources.new(lockfile, cache, git:)
    lines(closure).each do |line|
      line.state, line.reason = judge(sources, line)
    end
  end

  # [state, reason] of one closure line.
  def self.judge(sources, line)
    files = sources.files(line.gem)
    return ["unsourced", files] if files.is_a?(String)
    source = files[line.path] or return ["unsourced", "no #{line.path} in #{line.gem}"]
    method = MethodDigests.methods(source).find { _1.key == line.key }
    return ["unsourced", "no def #{line.key} in #{line.path}"] unless method
    [method.digest == line.digest ? "same" : "differs", nil]
  end

  def self.summary(lines)
    {
      "methods" => lines.size,
      "same" => lines.count { _1.state == "same" },
      "differs" => lines.select { _1.state == "differs" }.map { "#{_1.gem} #{_1.path} #{_1.key}" },
      "unsourced" => lines.select { _1.state == "unsourced" }.group_by(&:reason).transform_values(&:size)
    }
  end
end

if $PROGRAM_NAME == __FILE__
  git = ARGV.index("--git")&.then { ARGV.delete_at(_1); ARGV.delete_at(_1) }
  json = ARGV.delete("--json")
  abort "usage: ruby #{$PROGRAM_NAME} LOCKFILE CACHE CLOSURE [--git DIR] [--json]" unless ARGV.size == 3
  lines = ClosureSources.check(*ARGV, git:)
  summary = ClosureSources.summary(lines)
  if json
    puts JSON.pretty_generate(summary)
  else
    lines.reject { _1.state == "same" }.each { puts [_1.state, _1.gem, _1.path, _1.key, _1.reason].compact.join(" ") }
    warn "#{summary['same']} of #{summary['methods']} the same"
  end
  exit(lines.all? { _1.state == "same" } ? 0 : 1)
end
