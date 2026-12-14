# frozen_string_literal: true

# How often a library method body stays the same from one Rails release to
# the next. The methods are the public ones, in the Rails gems CodeTriage
# locks, whose names the application's own files call, the way the daily
# metrics count a call: a Prism call node, by name. A body is the Prism
# tree of the def, without comments or the source's whitespace. Archives
# are accepted only when their SHA-256 is the one RubyGems publishes.
# The 8.2 alpha is the git commit the contracts already pin, checked out
# and confirmed at that revision.
require "digest"
require "fileutils"
require "json"
require "net/http"
require "prism"
require "tempfile"
require_relative "inventory"
require_relative "../metrics/premises"

module BodyVersions
  RAILS = %w[activesupport activemodel activerecord activejob actionview actionpack
             actionmailer actioncable activestorage actionmailbox actiontext railties].freeze
  EIGHT_ZERO = %w[8.0.0 8.0.0.1 8.0.1 8.0.2 8.0.2.1 8.0.3 8.0.4 8.0.4.1 8.0.5 8.0.5.1 8.0.5.2].freeze
  EIGHT_ONE = %w[8.1.0 8.1.1 8.1.2 8.1.2.1 8.1.3 8.1.3.1 8.1.4 8.1.4.1].freeze
  # The 8.2.0.alpha the contracts pin. Full commit, so a prefix cannot move.
  ALPHA = "439aad5ac9b0af1c24ef0aa0ff05b0d07c9da9a7"
  VERSIONS = (EIGHT_ZERO + EIGHT_ONE + [ALPHA]).freeze

  def self.calls(root)
    names = {}
    Dir[File.join(root, "{app,lib,test,config}", "**", "*.rb")].each do |path|
      result = Prism.parse_file(path)
      next unless result.success?

      walk(result.value) { |node| names[node.name.to_s] = true if node.is_a?(Prism::CallNode) }
    end
    names
  end

  def self.walk(node, &block)
    return unless node.is_a?(Prism::Node)

    yield node
    node.compact_child_nodes.each { walk(_1, &block) }
  end

  # The tree, not the source: comments and whitespace never enter it.
  def self.dump(node)
    case node
    when Array then node.map { dump(_1) }
    when Prism::Node then [node.type, *node.compact_child_nodes.map { dump(_1) }]
    else node
    end
  end

  def self.digest_of(node)
    Digest::SHA256.hexdigest(JSON.generate(dump(node)))
  end

  def self.published(name, version)
    uri = URI("https://rubygems.org/api/v2/rubygems/#{name}/versions/#{version}.json?platform=ruby")
    response = Net::HTTP.get_response(uri)
    raise "RubyGems has no #{name} #{version}: #{response.code}" unless response.is_a?(Net::HTTPSuccess)

    body = JSON.parse(response.body)
    raise "RubyGems answered #{body["platform"]} for #{name}" unless body.fetch("platform") == "ruby"

    body.fetch("sha")
  end

  def self.fetch(name, version, cache)
    id = "#{name}-#{version}"
    digest = published(name, version)
    target = File.join(cache, "#{id}.gem")
    if File.exist?(target)
      actual = Digest::SHA256.file(target).hexdigest
      raise "Invalid archive #{target}" unless actual == digest

      return target
    end
    Tempfile.create("download", cache) do |file|
      system("curl", "--fail", "--silent", "--show-error", "--location", "--retry", "2",
             "--proto", "=https", "https://rubygems.org/gems/#{id}.gem", out: file, exception: true)
      actual = Digest::SHA256.file(file.path).hexdigest
      raise "#{id} differs from the digest RubyGems publishes" unless actual == digest

      File.rename(file.path, target)
    end
    target
  end

  def self.alpha(cache)
    dir = File.join(cache, "rails-#{ALPHA}")
    unless File.directory?(dir)
      system("git", "clone", "--quiet", "--filter=blob:none", "https://github.com/rails/rails.git", dir, exception: true)
      system("git", "-C", dir, "checkout", "--quiet", "--detach", ALPHA, exception: true)
    end
    head = IO.popen(["git", "-C", dir, "rev-parse", "HEAD"], &:read).strip
    raise "#{dir} is at #{head}" unless head == ALPHA

    dir
  end

  def self.each_source(gem_name, version, cache)
    if version == ALPHA
      root = File.join(alpha(cache), gem_name, "lib")
      Dir[File.join(root, "**", "*.rb")].each do |path|
        yield path.delete_prefix("#{root}/"), File.read(path)
      end
    else
      Inventory.sources(fetch(gem_name, version, cache)) do |path, entry|
        next unless path.start_with?("lib/") && path.end_with?(".rb")

        yield path.delete_prefix("lib/"), entry.read
      end
    end
  end

  def self.methods_in(source, names)
    found = []
    result = Prism.parse(source)
    return found unless result.success?

    collect = lambda do |node, owner|
      case node
      when Prism::ClassNode, Prism::ModuleNode
        const = node.constant_path
        name = const.respond_to?(:full_name) ? const.full_name : const&.slice
        child = [owner, name].compact.join("::")
        collect.call(node.body, child) if node.body
      when Prism::DefNode
        found << [owner, !node.receiver.nil?, node.name.to_s, node] if names[node.name.to_s]
      else
        node.compact_child_nodes.each { collect.call(_1, owner) } if node.respond_to?(:compact_child_nodes)
      end
    end
    collect.call(result.value, nil)
    found
  end

  def self.measure(app, cache)
    names = calls(app)
    rows = {}
    VERSIONS.each do |version|
      RAILS.each do |gem_name|
        each_source(gem_name, version, cache) do |path, source|
          methods_in(source, names).each do |owner, singleton, name, node|
            key = [gem_name, path, owner, singleton, name]
            rows[key] ||= { "gem" => gem_name, "path" => path, "owner" => owner, "singleton" => singleton, "name" => name, "digests" => {} }
            rows[key]["digests"][version] = digest_of(node)
          end
        end
      end
    end
    rows.values.sort_by { [_1["gem"], _1["path"], _1["owner"].to_s, _1["singleton"] ? 1 : 0, _1["name"]] }
  end

  def self.neighbors
    pairs = EIGHT_ZERO.each_cons(2).map { |a, b| [a, b, "patch"] }
    pairs += EIGHT_ONE.each_cons(2).map { |a, b| [a, b, "patch"] }
    pairs << [EIGHT_ZERO.last, EIGHT_ONE.first, "minor"]
    pairs << [EIGHT_ONE.last, ALPHA, "minor"]
    pairs
  end

  def self.shares(rows)
    neighbors.map do |left, right, kind|
      both = rows.select { _1["digests"].key?(left) && _1["digests"].key?(right) }
      same = both.count { _1["digests"][left] == _1["digests"][right] }
      { "from" => left, "to" => right, "kind" => kind, "both" => both.size, "same" => same,
        "share" => both.empty? ? nil : (same.to_f / both.size).round(4) }
    end
  end

  # A marker matches the way the contracts look: the text is in a line that
  # is not a comment. An array of lines is the text one version or another
  # writes, so any one of them is enough. A digest matches when the file's
  # bytes are one of the reviewed ones.
  def self.holds?(premise, text)
    return false unless text

    case premise.kind
    when "marker"
      lines = text.lines
      premise.values.any? { |marker| lines.any? { |line| line.include?(marker) } }
    when "digest"
      premise.values.include?(Digest::SHA256.hexdigest(text))
    else
      true
    end
  end

  def self.premises(cache)
    current = EIGHT_ONE.last
    rails = Premises.list.select { |premise| premise.key&.start_with?("lib/") && gem_of(premise.key) && %w[marker digest].include?(premise.kind) }
    # Only premises the locked release actually satisfies. A string that is
    # not in that release is not a premise of these contracts.
    live = rails.select do |premise|
      holds?(premise, read_file(gem_of(premise.key), current, cache, premise.key.delete_prefix("lib/")))
    end
    grouped = live.group_by(&:file)
    neighbors.map do |left, right, kind|
      kept = []
      stopped = []
      grouped.each do |contract, premises|
        held = premises.select do |premise|
          holds?(premise, read_file(gem_of(premise.key), left, cache, premise.key.delete_prefix("lib/")))
        end
        next if held.empty?

        failed = held.filter_map do |premise|
          text = read_file(gem_of(premise.key), right, cache, premise.key.delete_prefix("lib/"))
          "#{premise.kind} #{premise.key}" unless holds?(premise, text)
        end
        (failed.empty? ? kept : stopped) << { "contract" => contract, "failed" => failed }
      end
      { "from" => left, "to" => right, "kind" => kind, "kept" => kept.size, "stopped" => stopped.size,
        "stopped_contracts" => stopped }
    end
  end

  GEMS = {
    "lib/active_record/" => "activerecord", "lib/active_support/" => "activesupport",
    "lib/active_job/" => "activejob", "lib/active_model/" => "activemodel",
    "lib/active_storage/" => "activestorage", "lib/action_view/" => "actionview",
    "lib/action_mailer/" => "actionmailer", "lib/action_cable/" => "actioncable",
    "lib/action_mailbox/" => "actionmailbox", "lib/action_text/" => "actiontext",
    "lib/action_controller/" => "actionpack", "lib/action_dispatch/" => "actionpack",
    "lib/action_pack/" => "actionpack", "lib/abstract_controller/" => "actionpack",
    "lib/rails/" => "railties", "lib/rails.rb" => "railties"
  }.freeze

  def self.gem_of(path)
    return nil if path.start_with?("lib/rails/dom/")

    GEMS.sort_by { |prefix, _| -prefix.size }.each do |prefix, gem_name|
      return gem_name if path.start_with?(prefix)
    end
    nil
  end

  def self.read_file(gem_name, version, cache, relative)
    @files ||= {}
    @files[[gem_name, version, relative]] ||= begin
      if version == ALPHA
        path = File.join(alpha(cache), gem_name, "lib", relative)
        File.file?(path) ? File.read(path) : nil
      else
        found = nil
        Inventory.sources(fetch(gem_name, version, cache)) do |path, entry|
          found = entry.read if path == "lib/#{relative}"
        end
        found
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__ && ARGV.first != "--check"
  app, cache, out = ARGV
  abort "Usage: body_versions.rb APP CACHE OUT" unless app && cache && out
  FileUtils.mkdir_p(cache)
  rows = BodyVersions.measure(app, cache)
  File.write(out, rows.map { JSON.generate(_1) }.join("\n") + "\n")
  summary = { "versions" => BodyVersions::VERSIONS, "methods" => rows.size,
              "shares" => BodyVersions.shares(rows), "premises" => BodyVersions.premises(cache) }
  File.write(out.sub(/\.jsonl\z/, "_summary.json"), JSON.pretty_generate(summary) + "\n")
  puts JSON.generate(summary["shares"])
end
