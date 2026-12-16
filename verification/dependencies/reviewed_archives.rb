# frozen_string_literal: true

# Fetches the archives of the versions that the reviewed list names for the
# generators the shipped contracts stand on, into the cache that
# contracts/shipped.rb reads. A generator, such as Devise's
# `define_helpers`, can belong to a gem the shop's lock does not hold, so
# cache_shop.rb does not fetch it. Each archive must have the SHA-256 that
# RubyGems gives for that version; the builder then reads the body from it
# and keeps it only where its digest is the reviewed one.
#
#   ruby verification/dependencies/reviewed_archives.rb DIR
#
# Boundary: this file writes archives into DIR and nothing else. It does
# not install a gem and does not change the reviewed list.

require "digest"
require "fileutils"
require "json"
require "open3"
require "tempfile"
require_relative "../contracts/contracts"
require_relative "../contracts/shipped"
require_relative "method_digests"

module ReviewedArchives
  CURL = %w[curl --fail --silent --show-error --location --retry 2 --proto =https].freeze

  # The archive ids ("devise-5.0.4") of each reviewed body of each
  # generator a `gives` or a `guards` names, of each version of the file
  # that holds a value a guard stands on, and of each def in the files of
  # a contract that gives a type and whose gem the shop's lock lacks: its
  # member is read from those archives (Contracts::Shipped.archived_files).
  def self.ids(reviewed, root = Contracts::ROOT, lock: File.read(Contracts::Shipped::LOCK))
    locked = lock.scan(/^    ([^\s(]+) \(/).flatten.uniq
    Contracts.all(root).flat_map do |folder|
      rows = folder.implementation.gives + folder.implementation.guards
      made = rows.filter_map { _1[:generator] }.flat_map do |generator|
        found = reviewed.select { |key, _| key.end_with?(" #{generator}@0") && key.start_with?("#{folder.gem} ") }
        raise "#{folder.name}: the reviewed list holds no body of #{generator}" if found.empty?

        found.values.flat_map { (_1["reviewed"] || {}).values }
      end
      values = folder.implementation.guards.flat_map { _1[:values] }.flat_map do |name|
        held = Contracts::Shipped::VALUES.fetch(name)
        reviewed.select { |key, _| key.start_with?("#{held[:gem]} #{held[:path]} ") }.values.flat_map { (_1["reviewed"] || {}).values }
      end
      unlocked = folder.implementation.gives.empty? || locked.include?(folder.gem) ? [] : Contracts::Shipped.stood(folder).flat_map do |gem, path, _|
        reviewed.select { |key, _| key.start_with?("#{gem} #{path} ") }.values.flat_map { (_1["reviewed"] || {}).values }
      end
      made + values + unlocked
    end.uniq.sort
  end

  def self.fetch(cache, id)
    name, version = id.match(/\A(.+)-([^-]+)\z/)&.captures
    raise "#{id} is no gem archive name" unless name

    body, status = Open3.capture2(*CURL, "https://rubygems.org/api/v2/rubygems/#{name}/versions/#{version}.json?platform=ruby")
    raise "RubyGems gives no checksum for #{id}" unless status.success?

    checksum = JSON.parse(body).fetch("sha")
    target = File.join(cache, "#{id}.gem")
    if File.exist?(target)
      raise "#{target} does not have the checksum RubyGems gives" unless Digest::SHA256.file(target).hexdigest == checksum

      return
    end
    Tempfile.create("download", cache) do |file|
      system(*CURL, "https://rubygems.org/gems/#{id}.gem", out: file, exception: true)
      raise "#{id} does not have the checksum RubyGems gives" unless Digest::SHA256.file(file.path).hexdigest == checksum

      File.rename(file.path, target)
    end
  end

  def self.main(argv)
    abort "usage: ruby verification/dependencies/reviewed_archives.rb DIR" unless argv.size == 1

    cache = argv.first
    FileUtils.mkdir_p(cache)
    ids(JSON.parse(File.read(MethodDigests::LOCK))).each { fetch(cache, _1) }
  end
end

ReviewedArchives.main(ARGV.dup) if $PROGRAM_NAME == __FILE__
