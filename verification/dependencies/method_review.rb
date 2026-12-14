# frozen_string_literal: true

# Keeps metrics/premises.lock.json, the reviewed bodies of the library
# methods that marker premises sit in (see method_digests.rb).
#
#   absorb RECORD...                  add what runs with SIGFACTORY_METHOD_RECORD
#                                     reached; only for locks whose replays pass
#   diff LOCKFILE CACHE [CACHE...]    each locked method whose body is not on the
#                                     list, with its diff from a reviewed body found
#                                     in any of the caches
#   accept LOCKFILE CACHE KEY...      add the locked body of each named method,
#                                     after its diff was read against the model
#
# The list grows with changed bodies, not with releases: a release that
# leaves a method alone adds nothing.
require "json"
require "open3"
require "tmpdir"
require_relative "inventory"
require_relative "method_digests"

module MethodReview
  def self.read = File.exist?(MethodDigests::LOCK) ? JSON.parse(File.read(MethodDigests::LOCK)) : {}

  # One method a line, sorted, so two agents adding methods touch two lines.
  def self.write(lock)
    lines = lock.sort.map { |key, entry| "  #{JSON.generate(key)}: #{JSON.generate(entry)}" }
    File.write(MethodDigests::LOCK, "{\n#{lines.join(",\n")}\n}\n")
  end

  def self.absorb(files)
    lock = read
    files.each do |file|
      File.foreach(file) do |line|
        row = JSON.parse(line)
        entry = lock[row.fetch("key")] ||= { "markers" => [], "reviewed" => {} }
        entry["markers"] = (entry["markers"] | row.fetch("markers")).sort
        entry["reviewed"][row.fetch("digest")] ||= row.fetch("gem")
      end
    end
    write(lock)
    lock.size
  end

  # The source of each locked file that a lock entry names, by gem name.
  def self.sources(lockfile, caches, wanted)
    packages = Inventory.packages(File.read(lockfile), caches.first)
    found = {}
    wanted.group_by(&:first).each do |name, pairs|
      gem = packages.find { _1[:name] == name } or next
      paths = pairs.map(&:last)
      Inventory.sources(File.join(caches.first, "#{gem.fetch(:id)}.gem")) do |path, entry|
        found[[name, path]] = [gem.fetch(:id), entry.read] if paths.include?(path)
      end
    end
    found
  end

  def self.body(caches, gem, path, key)
    cache = caches.find { File.exist?(File.join(_1, "#{gem}.gem")) } or return
    Inventory.sources(File.join(cache, "#{gem}.gem")) do |name, entry|
      next unless name == path
      source = entry.read
      method = MethodDigests.methods(source).find { _1.key == key } or return
      return source.byteslice(method.range)
    end
    nil
  end

  # Each locked method whose body is not on the list: [key, gem, digest, body].
  def self.unreviewed(lockfile, caches)
    lock = read
    parsed = lock.keys.map { _1.split(" ", 3) }
    sources = sources(lockfile, caches, parsed.map { [_1, _2] }.uniq)
    parsed.filter_map do |name, path, method_key|
      gem, source = sources[[name, path]]
      next unless source
      method = MethodDigests.methods(source).find { _1.key == method_key }
      key = "#{name} #{path} #{method_key}"
      next if method && lock.dig(key, "reviewed").key?(method.digest)
      [key, gem, method&.digest, method && source.byteslice(method.range)]
    end
  end

  def self.diff(lockfile, caches)
    rows = unreviewed(lockfile, caches)
    lock = read
    rows.each do |key, gem, digest, locked|
      _, path, method_key = key.split(" ", 3)
      puts "== #{key}: #{digest ? "body #{digest[0, 12]} in #{gem} is not reviewed" : "gone from #{gem}"}"
      reviewed_gem = lock.dig(key, "reviewed").values.last
      before = body(caches, reviewed_gem, path, method_key)
      unless before
        puts "   (put #{reviewed_gem}.gem in one of the caches to see the diff)"
        next
      end
      Dir.mktmpdir do |dir|
        File.write(a = File.join(dir, reviewed_gem), "#{before}\n")
        File.write(b = File.join(dir, gem), "#{locked}\n")
        out, = Open3.capture2("diff", "-u", "--label", "#{reviewed_gem} #{path}", "--label", "#{gem} #{path}", a, b)
        puts out
      end
    end
    puts "#{rows.size} methods to review"
    rows.size
  end

  def self.accept(lockfile, caches, keys)
    rows = unreviewed(lockfile, caches).to_h { [_1.first, _1] }
    lock = read
    keys.each do |key|
      _, gem, digest, = rows.fetch(key) { abort "not an unreviewed method of #{lockfile}: #{key}" }
      abort "#{key} is gone from #{gem}: move its markers instead" unless digest
      lock.fetch(key)["reviewed"][digest] = gem
    end
    write(lock)
  end
end

if $PROGRAM_NAME == __FILE__
  command, *args = ARGV
  case command
  when "absorb" then puts "#{MethodReview.absorb(args)} methods in #{MethodDigests::LOCK}"
  when "diff" then exit(MethodReview.diff(args.first, args.drop(1)).zero? ? 0 : 1)
  when "accept"
    lockfile, cache, *keys = ARGV.drop(1)
    MethodReview.accept(lockfile, [cache], keys)
  else
    abort "usage: method_review.rb absorb RECORD... | diff LOCKFILE CACHE... | accept LOCKFILE CACHE KEY..."
  end
end
