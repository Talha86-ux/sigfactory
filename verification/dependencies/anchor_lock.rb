# frozen_string_literal: true

# Anchor a lock that has no CHECKSUMS section, such as Campfire's, so the
# inventory can verify its archives. For each gem from RubyGems that this
# platform resolves, it downloads the archive and accepts it only when its
# SHA-256 equals the one RubyGems publishes for that version and platform.
# A gem from git is anchored by the commit the lock names, and its archive
# is built at that commit. It writes a copy of the lock with the checksums
# of both, and leaves the original untouched.
#
# The anchor is weaker than a lock's own checksums: it trusts what RubyGems
# serves today, not what the author resolved. anchors.yml says which anchor
# each package has, one package per line.
require "bundler"
require "digest"
require "fileutils"
require "json"
require "net/http"
require "tempfile"
require "tmpdir"

lock_path, output, cache = ARGV
abort "Usage: anchor_lock.rb LOCK OUTPUT_DIR CACHE" unless lock_path && output && cache
lock = File.read(lock_path)
abort "The lock already has checksums; use it as it is" if lock.include?("\nCHECKSUMS\n")
FileUtils.mkdir_p([output, cache])
parsed = Bundler::LockfileParser.new(lock)

def published(name, version, platform)
  # Without a platform, RubyGems answers any platform of the version.
  uri = URI("https://rubygems.org/api/v2/rubygems/#{name}/versions/#{version}.json?platform=#{platform}")
  response = Net::HTTP.get_response(uri)
  raise "RubyGems has no #{name} #{version} #{platform}: #{response.code}" unless response.is_a?(Net::HTTPSuccess)

  body = JSON.parse(response.body)
  raise "RubyGems answered another platform for #{name}" unless body.fetch("platform") == platform

  body.fetch("sha")
end

def fetch(id, digest, cache)
  target = File.join(cache, "#{id}.gem")
  return if File.exist?(target) && Digest::SHA256.file(target).hexdigest == digest
  raise "Invalid archive #{target}" if File.exist?(target)

  Tempfile.create("download", cache) do |file|
    system("curl", "--fail", "--silent", "--show-error", "--location", "--retry", "2",
           "--proto", "=https", "https://rubygems.org/gems/#{id}.gem", out: file, exception: true)
    raise "#{id} differs from the digest RubyGems publishes" unless Digest::SHA256.file(file.path).hexdigest == digest

    File.rename(file.path, target)
  end
end

# A git package has no published archive. Check out the locked revision and
# build the archive from its gemspec, with a fixed SOURCE_DATE_EPOCH so the
# same revision gives the same bytes. Its digest then names what was built
# from the commit; the commit is the anchor. Building runs the gemspec, as
# `bundle install` does for a git source.
def checkout(remote, revision, cache)
  clones = File.join(cache, "git")
  FileUtils.mkdir_p(clones)
  dir = File.join(clones, "#{File.basename(remote, '.git')}-#{revision}")
  unless File.directory?(dir)
    system("git", "clone", "--quiet", "--no-checkout", "--filter=blob:none", remote, dir, exception: true)
    system("git", "-C", dir, "checkout", "--quiet", "--detach", revision, exception: true)
  end
  head = IO.popen(["git", "-C", dir, "rev-parse", "HEAD"], &:read).strip
  raise "#{dir} is at #{head}, not #{revision}" unless head == revision
  raise "#{dir} has local changes" unless IO.popen(["git", "-C", dir, "status", "--porcelain"], &:read).empty?

  dir
end

def build(name, spec, cache)
  target = File.join(cache, "#{spec.full_name}.gem")
  dir = checkout(spec.source.uri, spec.source.revision, cache)
  # Bundler's default glob for the gemspecs of a git source.
  gemspec = Dir.glob("{,*,*/*}.gemspec", base: dir).find { File.basename(_1, ".gemspec") == name }
  raise "No #{name}.gemspec at #{spec.source.revision}" unless gemspec

  Dir.mktmpdir do |out|
    Dir.chdir(File.join(dir, File.dirname(gemspec))) do
      system({ "SOURCE_DATE_EPOCH" => "315619200" }, "gem", "build", "--silent", File.basename(gemspec),
             "--output", File.join(out, "built.gem"), exception: true)
    end
    built = File.join(out, "built.gem")
    raise "#{target} differs from the archive built at #{spec.source.revision}" if File.exist?(target) && !FileUtils.compare_file(built, target)

    FileUtils.cp(built, target)
  end
  Digest::SHA256.file(target).hexdigest
end

rows = []
checksums = []
parsed.specs.group_by(&:name).sort.each do |name, variants|
  matches = variants.select { Gem::Platform.match_spec?(_1) }
  # The source variant matches every platform; Bundler installs the native one where there is one.
  matches = matches.reject { _1.platform.to_s == "ruby" } if matches.size > 1
  abort "Expected one local variant of #{name}" unless matches.one?

  spec = matches.first
  case spec.source
  when Bundler::Source::Git
    digest = build(name, spec, cache)
    checksums << "  #{name} (#{spec.version}) sha256=#{digest}"
    rows << { "name" => name, "version" => spec.version.to_s, "anchor" => "git",
              "remote" => spec.source.uri, "revision" => spec.source.revision, "sha256" => digest }
  when Bundler::Source::Rubygems
    platform = spec.platform.to_s
    digest = published(name, spec.version.to_s, platform)
    fetch(spec.full_name, digest, cache)
    lock_version = platform == "ruby" ? spec.version.to_s : "#{spec.version}-#{platform}"
    checksums << "  #{name} (#{lock_version}) sha256=#{digest}"
    rows << { "name" => name, "version" => lock_version, "anchor" => "rubygems", "sha256" => digest }
  else
    rows << { "name" => name, "version" => spec.version.to_s, "anchor" => "none", "source" => spec.source.class.name }
  end
end
# The inventory counts the Bundler that BUNDLED WITH names as a toolchain row.
if (bundler = parsed.bundler_version)
  digest = published("bundler", bundler.to_s, "ruby")
  fetch("bundler-#{bundler}", digest, cache)
  checksums << "  bundler (#{bundler}) sha256=#{digest}"
  rows << { "name" => "bundler", "version" => bundler.to_s, "anchor" => "rubygems", "sha256" => digest, "toolchain" => true }
end

anchored = lock.sub(/\nBUNDLED WITH\n/) { "\nCHECKSUMS\n#{checksums.sort.join("\n")}\n\nBUNDLED WITH\n" }
abort "No BUNDLED WITH section" if anchored == lock
File.write(File.join(output, "Gemfile.lock"), anchored)
# One flow mapping per line: a line per package keeps merges of two runs readable.
File.write(File.join(output, "anchors.yml"), rows.map { "- #{JSON.generate(_1)}\n" }.join)
counts = rows.group_by { _1["anchor"] }.transform_values(&:size)
puts "Anchored #{rows.size} packages: #{counts.sort.map { |k, v| "#{v} #{k}" }.join(', ')}."
