# frozen_string_literal: true

# Cache Rails archives for the release comparison. A checkout of main
# supplies its own gemspecs. Published versions must match RubyGems.
require "digest"
require "fileutils"
require "json"
require "open3"
require "rubygems/package"
require "zlib"
require_relative "neighbour_lock"

module RailsArchives
  FAMILY = NeighbourLock::FAMILIES.fetch("rails")

  def self.fetch(cache, name, version)
    raise ArgumentError, version unless Gem::Version.correct?(version)
    id = "#{name}-#{version}"
    file = File.join(cache, "#{id}.gem")
    url = "https://rubygems.org"
    curl = %w[curl -fsSL --retry 3 --proto =https]
    body, status = Open3.capture2(*curl, "#{url}/api/v2/rubygems/#{name}/versions/#{version}.json")
    raise "No checksum for #{id}" unless status.success?
    checksum = JSON.parse(body).fetch("sha")
    system(*curl, "#{url}/gems/#{id}.gem", "-o", file, exception: true) unless File.exist?(file)
    raise "Wrong checksum for #{id}" unless Digest::SHA256.file(file).hexdigest == checksum
  end

  # A file source lets Bundler solve the same shop against local builds
  # of main and released gems. The input is a trusted archive cache.
  def self.index(repo)
    quick = File.join(repo, "quick", "Marshal.4.8")
    FileUtils.mkdir_p(quick)
    versions = Dir[File.join(repo, "gems", "*.gem")].sort.map do |path|
      spec = Gem::Package.new(path).spec
      file = File.join(quick, "#{spec.full_name}.gemspec.rz")
      File.binwrite(file, Zlib.deflate(Marshal.dump(spec)))
      [spec.name, spec.version, spec.platform.to_s]
    end
    preview, stable = versions.partition { |_, version, _| version.prerelease? }
    { "specs" => stable, "prerelease_specs" => preview }.each do |name, rows|
      Zlib::GzipWriter.open(File.join(repo, "#{name}.4.8.gz")) { _1.write(Marshal.dump(rows)) }
    end
  end

  def self.prepare(cache, release)
    unless File.directory?(release)
      FAMILY.each { |name| fetch(cache, name, release) }
      return release
    end

    version = File.read(File.join(release, "RAILS_VERSION")).strip
    FAMILY.each do |name|
      folder = name == "rails" ? release : File.join(release, name)
      file = File.join(cache, "#{name}-#{version}.gem")
      system("gem", "build", "#{name}.gemspec", "--output", file, chdir: folder, exception: true)
    end
    version
  end
end

if $PROGRAM_NAME == __FILE__
  repo, *releases = ARGV
  abort "usage: rails_archives.rb REPO VERSION_OR_CHECKOUT..." if releases.empty?
  cache = File.expand_path("gems", repo)
  FileUtils.mkdir_p(cache)
  releases.each do |release|
    if release.match?(/\A[\w.-]+=[\w.-]+\z/)
      RailsArchives.fetch(cache, *release.split("="))
    else
      puts RailsArchives.prepare(cache, release)
    end
  end
  RailsArchives.index(repo)
end
