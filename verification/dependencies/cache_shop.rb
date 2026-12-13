# frozen_string_literal: true

# Fetch the fixture archives without installing gems or running extension builds.
require "bundler"
require "digest"
require "fileutils"
require "tempfile"

cache = ARGV.fetch(0)
FileUtils.mkdir_p(cache)
# A second argument names another lock with checksums, such as a target's.
lock = File.read(ARGV[1] || File.expand_path("../../test/fixture/shop/Gemfile.lock", __dir__))
parsed = Bundler::LockfileParser.new(lock)
ids = parsed.specs.group_by(&:name).map do |name, variants|
  matches = variants.select { Gem::Platform.match_spec?(_1) }
  # A lock for many platforms lists the generic gem beside the native one;
  # Bundler installs the native one where it matches.
  native = matches.reject { _1.platform.to_s == "ruby" }
  matches = native if native.any?
  abort "Expected one local variant of #{name}" unless matches.one?

  [name, matches.first.full_name]
end
# The inventory counts the Bundler that BUNDLED WITH names when the lock
# holds its checksum, so a fresh cache must hold that archive too.
bundler = parsed.bundler_version
ids << ["bundler", "bundler-#{bundler}"] if bundler && ids.none? { _1.first == "bundler" }
ids.each do |name, id|
  version = id.delete_prefix("#{name}-")
  digest = lock[/^  #{Regexp.escape(name)} \(#{Regexp.escape(version)}\) sha256=([a-f0-9]{64})$/, 1]
  next if name == "bundler" && !digest
  abort "No checksum for #{id}" unless digest
  target = File.join(cache, "#{id}.gem")
  if File.exist?(target)
    abort "Invalid archive #{target}" unless Digest::SHA256.file(target).hexdigest == digest
    next
  end

  Tempfile.create("download", cache) do |file|
    system("curl", "--fail", "--silent", "--show-error", "--location", "--retry", "2",
           "--proto", "=https", "https://rubygems.org/gems/#{id}.gem", out: file, exception: true)
    abort "Invalid checksum for #{id}" unless Digest::SHA256.file(file.path).hexdigest == digest
    File.rename(file.path, target)
  end
end
