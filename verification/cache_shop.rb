# frozen_string_literal: true

# Fetch the fixture archives without installing gems or running extension builds.
require "bundler"
require "digest"
require "fileutils"
require "tempfile"

cache = ARGV.fetch(0)
FileUtils.mkdir_p(cache)
lock = File.read(File.expand_path("../test/fixture/shop/Gemfile.lock", __dir__))
specs = Bundler::LockfileParser.new(lock).specs
specs.group_by(&:name).each do |name, variants|
  matches = variants.select { Gem::Platform.match_spec?(_1) }
  abort "Expected one local variant of #{name}" unless matches.one?

  spec = matches.first
  id = spec.full_name
  version = id.delete_prefix("#{name}-")
  digest = lock[/^  #{Regexp.escape(name)} \(#{Regexp.escape(version)}\) sha256=([a-f0-9]{64})$/, 1]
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
