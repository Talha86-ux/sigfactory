# frozen_string_literal: true

# Names what a loaded gem is, so that a result that stood on it can be
# judged again later: for each gem id (name-version, with the platform),
# one value that changes when the gem's code can change.
#
#   the SHA-256 of its archive, from the inventory of the target's lock
#   (inventory.rb) or from the CHECKSUMS of the lock the process ran on
#   "git:<revision>" for a gem of a GIT section of that lock
#   "default:<RUBY_DESCRIPTION>" for a default gem of the Ruby that ran
#
# A gem that none of these name, such as a path gem, has no value, and a
# result that stood on it is never kept. When the inventory and the lock
# both name an id with other digests, the id has no value either: one of
# them is not the archive that was installed.
#
# It reads text only and requires nothing when it loads, so run_evidence.rb
# can load it before the conformance starts without choosing a gem version.

module LoadedGems
  # The lock that BUNDLE_LOCKFILE names, else the lock of the Gemfile that
  # BUNDLE_GEMFILE names, or of the Gemfile in dir when it is not set, as
  # Bundler finds it. nil when there is none.
  def self.lockfile(env, dir = Dir.pwd)
    named = env["BUNDLE_LOCKFILE"].to_s
    return File.file?(named = File.expand_path(named, dir)) ? named : nil unless named.empty?
    gemfile = env["BUNDLE_GEMFILE"].to_s
    gemfile = File.join(dir, "Gemfile") if gemfile.empty?
    gemfile = File.expand_path(gemfile, dir)
    lock = gemfile.end_with?("gems.rb") ? gemfile.sub(/gems\.rb\z/, "gems.locked") : "#{gemfile}.lock"
    File.file?(lock) ? lock : nil
  end

  # { id => value } from the text of a lock: each CHECKSUMS line with a
  # digest, and each spec of a GIT section with its revision.
  def self.lock(text)
    gems = text.scan(/^  (\S+) \((\S+)\) sha256=([0-9a-f]{64})$/).to_h { |name, version, sha| ["#{name}-#{version}", sha] }
    text.split(/\n(?=\S)/).each do |section|
      next unless section.start_with?("GIT\n")
      revision = section[/^  revision: ([0-9a-f]+)$/, 1] or next
      section.scan(/^    (\S+) \(([^)\s]+)\)$/) { |name, version| gems["#{name}-#{version}"] = "git:#{revision}" }
    end
    gems
  end

  # The ids of the default gems of this Ruby.
  def self.defaults = Gem::Specification.default_stubs.map(&:full_name)

  # { id => value } for a process: inventory is { id => archive digest } or
  # nil, lockfile the lock it ran on or nil. nil without an inventory, as a
  # run with no inventory judges no gem.
  def self.known(inventory, lockfile, ruby: RUBY_DESCRIPTION, defaults: self.defaults)
    return nil if inventory.nil?
    locked = lockfile ? lock(File.read(lockfile, encoding: "UTF-8")) : {}
    gems = defaults.to_h { [_1, "default:#{ruby}"] }.merge(locked)
    # A git revision in the lock and an archive digest in the inventory
    # name the same gem in two ways; only two digests can disagree.
    clash = inventory.select { |id, sha| locked[id]&.match?(/\A\h{64}\z/) && locked[id] != sha }.keys
    gems.merge(inventory).except(*clash)
  end

  def self.digest(lockfile)
    require "digest"
    lockfile && Digest::SHA256.file(lockfile).hexdigest
  end
end
