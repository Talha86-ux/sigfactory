# frozen_string_literal: true

# Makes a second lock of a target with one gem family moved to another
# version, its archive cache, and a bundled copy that runs on it. It is the
# first step of the yardstick: how many types stay after a library release,
# with no change to sigfactory and no reading.
#
#   ruby verification/metrics/neighbour_lock.rb TARGET FAMILY VERSION OUT
#
# TARGET is the pinned checkout of the app (left untouched). OUT must not
# exist; it gets app/ (the copy, bundled), cache/ (the archives of the new
# lock, each checked against the lock's checksum), and moved.json (each gem
# whose version moved). BUNDLE_PATH, when set, is where the gems go.
#
# Only the family's gems are updated, conservatively, so another gem moves
# only when Bundler must move it. The copy runs on the Ruby that runs this
# script, as the conformances do, so .ruby-version is set to it.
require "bundler"
require "fileutils"
require "json"
require "open3"

module NeighbourLock
  # The gems one release of a family moves together. A name list, not a
  # version list: the version comes from the command line.
  FAMILIES = {
    "rails" => %w[rails actioncable actionmailbox actionmailer actionpack actiontext actionview activejob activemodel
                  activerecord activestorage activesupport railties]
  }.freeze
  LEFT_OUT = %w[.git tmp log node_modules .bundle].freeze

  def self.run(target, family, version, out)
    gems = FAMILIES.fetch(family) { abort "unknown family #{family}; known: #{FAMILIES.keys.join(', ')}" }
    abort "#{out} exists" if File.exist?(out)
    app = File.join(out, "app")
    FileUtils.mkdir_p(app)
    Dir.children(target).reject { LEFT_OUT.include?(_1) }.each { FileUtils.cp_r(File.join(target, _1), app) }
    before = specs(File.read(File.join(app, "Gemfile.lock")))

    File.write(File.join(app, ".ruby-version"), "#{RUBY_VERSION}\n") if File.exist?(File.join(app, ".ruby-version"))
    pin(File.join(app, "Gemfile"), gems.first, version)
    ci = File.join(app, "config", "database.ci.yml")
    database = File.join(app, "config", "database.yml")
    FileUtils.cp(ci, database) if File.exist?(ci) && !File.exist?(database)

    bundle(app, "lock", "--update", *gems, "--conservative")
    after = specs(File.read(File.join(app, "Gemfile.lock")))
    moved = (before.keys | after.keys).sort.filter_map do |name|
      [name, before[name], after[name]] unless before[name] == after[name]
    end
    outside = moved.reject { gems.include?(_1.first) }
    File.write(File.join(out, "moved.json"), "#{JSON.pretty_generate(moved.map { |name, from, to| { name:, from:, to: } })}\n")

    cache = File.join(out, "cache")
    script = File.expand_path("../dependencies/cache_shop.rb", __dir__)
    system(RbConfig.ruby, script, cache, File.join(app, "Gemfile.lock"), exception: true)
    bundle(app, "config", "set", "--local", "path", ENV["BUNDLE_PATH"]) if ENV["BUNDLE_PATH"]
    bundle(app, "install", "--quiet")
    [moved, outside]
  end

  # Each locked gem's version, with the platform where it is not ruby.
  def self.specs(lock)
    Bundler::LockfileParser.new(lock).specs.group_by(&:name).transform_values { |list| list.map(&:full_name).sort.join(" ") }
  end

  # How a gem outside the family changed. Bundler drops the generic ruby
  # variant of a gem with native builds when it locks again, and with it a
  # gem only that variant needed (nokogiri and mini_portile2): no code the
  # app loads on this platform changes then.
  def self.kind(from, to)
    return "added" unless from
    return "removed" unless to

    versions = ->(list) { list.split.map { _1.sub(/-(?:x86_64|aarch64|arm64?|universal|java|x64|mingw|mswin)[-\w]*\z/, "") }.uniq }
    versions.(from) == versions.(to) ? "platforms only" : "version moved"
  end

  def self.pin(gemfile, name, version)
    text = File.read(gemfile)
    pattern = /^gem ["']#{Regexp.escape(name)}["'], ["'][^"']+["']/
    abort "#{gemfile} must pin #{name} with one exact version line" unless text.scan(pattern).one?
    File.write(gemfile, text.sub(pattern, %(gem "#{name}", "#{version}")))
  end

  def self.bundle(app, *args)
    Bundler.with_unbundled_env do
      _, err, status = Open3.capture3({ "BUNDLE_GEMFILE" => File.join(app, "Gemfile") }, "bundle", *args, chdir: app)
      abort "bundle #{args.first} failed in #{app}:\n#{err}" unless status.success?
    end
  end
end

if $PROGRAM_NAME == __FILE__
  target, family, version, out = ARGV
  abort "usage: neighbour_lock.rb TARGET FAMILY VERSION OUT" unless out
  moved, outside = NeighbourLock.run(File.expand_path(target), family, version, File.expand_path(out))
  moved.each { |name, from, to| puts "#{name}: #{from || '-'} -> #{to || '-'}" }
  outside.each { |name, from, to| warn "outside the family (#{NeighbourLock.kind(from, to)}): #{name}" }
end
