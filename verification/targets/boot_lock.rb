# frozen_string_literal: true

# Complete the boot copy only. The inventory checks the archives for this
# machine, but a frozen install needs checksums for every locked platform.
require "bundler"
require_relative "../dependencies/published"

module BootLock
  def self.complete(lock)
    before, section = lock.split("\nCHECKSUMS\n", 2)
    rows, after = section.split("\n\n", 2)
    entries = rows.lines(chomp: true)
    Bundler::LockfileParser.new(lock).specs.each do |spec|
      next unless spec.source.is_a?(Bundler::Source::Rubygems)

      platform = spec.platform.to_s
      version = spec.version.to_s
      label = platform == "ruby" ? version : "#{version}-#{platform}"
      key = "  #{spec.name} (#{label})"
      next if entries.any? { _1.start_with?("#{key} sha256=") }

      digest = yield(spec.name, version, platform)
      raise "Invalid digest for #{key}" unless /\A[0-9a-f]{64}\z/.match?(digest)

      entries << "#{key} sha256=#{digest}"
    end
    "#{before}\nCHECKSUMS\n#{entries.sort.join("\n")}\n\n#{after}"
  end
end

if $PROGRAM_NAME == __FILE__
  path = ARGV.fetch(0)
  File.write(path, BootLock.complete(File.read(path), &Published.method(:digest)))
end
