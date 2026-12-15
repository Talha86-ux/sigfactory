# frozen_string_literal: true

# Compare the reviewed Rails methods with a release without loading it.
# A missing marker can hide a changed def from method_review diff, so
# also look up every reviewed key directly in the locked sources.
require_relative "rails_archives"
require_relative "../dependencies/method_review"
require_relative "../contracts/contracts"

module RailsReview
  def self.entries
    MethodReview.read.select { |key, _| RailsArchives::FAMILY.include?(key.split.first) }
  end

  def self.bodies(lock, cache, keys)
    wanted = keys.group_by { _1.split(" ", 3)[0, 2] }
    found = {}
    Inventory.packages(lock, cache).each do |gem|
      next unless RailsArchives::FAMILY.include?(gem[:name])
      id = gem.fetch(:id)
      Inventory.sources(File.join(cache, "#{id}.gem")) do |path, entry|
        next unless wanted.key?([gem[:name], path])
        text = entry.read
        MethodDigests.methods(text).each do |method|
          key = MethodDigests.key(id, path, method)
          next unless keys.include?(key)
          found[key] = [method.digest, text.byteslice(method.range)]
        end
      end
    end
    found
  end

  def self.classify(list, found)
    list.to_h do |key, entry|
      state = if !found.key?(key)
                "missing"
              elsif entry.fetch("reviewed").key?(found[key].first)
                "listed"
              else
                "changed"
              end
      [key, state]
    end
  end

  # Only the source premises are visible here. A prepend or a missing
  # owner in a running app can still withhold a shipped type.
  def self.shipped(contracts, found)
    contracts.flat_map do |contract|
      next [] unless contract.fetch("premises").all? do |p|
        key = p.values_at("gem", "path", "key").join(" ")
        found.key?(key) && p.fetch("bodies").include?(found[key].first)
      end
      contract.fetch("typed").map { |t| "#{t.fetch('owner')}##{t.fetch('name')}" }
    end.uniq.sort
  end

  def self.lines(before, after)
    Dir.mktmpdir do |dir|
      a, b = %w[a b].map { File.join(dir, _1) }
      File.write(a, before)
      File.write(b, after)
      diff, status = Open3.capture2("diff", "-U0", a, b)
      raise "diff failed" unless [0, 1].include?(status.exitstatus)
      diff.lines.drop(2).count { _1.start_with?("+", "-") }
    end
  end

  # Attribute a change even when the new body has lost its marker.
  def self.owners(list, rows)
    by_path = MethodReview.premises_by_path
    list.to_h do |key, entry|
      path = key.split(" ", 3)[1]
      files = by_path.fetch(path, []).filter_map do |premise, _|
        premise.file if premise.values.intersect?(entry.fetch("markers"))
      end
      files.concat(rows[key].contracts.map { _1.split(":").first }) if rows[key]
      [key, files.uniq.sort]
    end
  end

  def self.compare(folder, cache, previous)
    file = File.join(folder, "Gemfile.lock")
    lock = File.read(file)
    list = entries
    found = bodies(lock, cache, list.keys)
    states = classify(list, found)
    diff = File.join(folder, "review.diff")
    script = File.expand_path("../dependencies/method_review.rb", __dir__)
    system(RbConfig.ruby, script, "diff", file, cache, out: diff)
    raise "method review failed" unless [0, 1].include?($?.exitstatus) && File.readlines(diff).last.to_s.match?(/^\d+ methods to review/)
    rows, = MethodReview.reached(file, cache)
    owners = owners(list, rows)
    changes = states.filter_map do |key, state|
      next unless state == "changed"
      _, path, method = key.split(" ", 3)
      before = list[key].fetch("reviewed").values.filter_map { MethodReview.body([cache], _1, path, method) }.first
      [key, { lines: before && lines(before, found[key].last), files: owners[key] }]
    end.to_h
    digests = found.transform_values(&:first)
    contracts = JSON.parse(File.read(File.expand_path("../../lib/sigfactory/contracts.json", __dir__))).fetch("contracts")
    { methods: states.values.tally, digests:, changes:, shipped: shipped(contracts, found),
      new_bodies: previous && digests.count { |k, v| previous[k] != v } }
  end
end
