# frozen_string_literal: true

# Cache Rails archives for the release comparison. A checkout of main
# supplies its own gemspecs. Published versions must match RubyGems.
require "digest"
require "fileutils"
require "json"
require "open3"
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
  cache, *releases = ARGV
  abort "usage: rails_archives.rb CACHE VERSION_OR_CHECKOUT..." if releases.empty?
  cache = File.expand_path(cache)
  FileUtils.mkdir_p(cache)
  releases.each { |release| puts RailsArchives.prepare(cache, release) }
end
