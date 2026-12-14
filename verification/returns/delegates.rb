# frozen_string_literal: true

# Authenticate traced locations against the locked sources. The wrapper
# and its effective target belong to one receiver in this boot only.
require_relative "../dependencies/inventory"
require "json"

module Delegates
  FORWARD = [%w[rest *], %w[keyrest **], %w[block &]].freeze

  def self.shape(params)
    kinds = params.map(&:first)
    return unless (kinds - %w[req opt rest block]).empty?
    return unless kinds.empty? || valid?(kinds)

    leading = kinds.take_while { _1 == "req" }.size
    [leading, kinds.count("opt"), kinds.include?("rest"), kinds.count("req") - leading]
  end

  def self.valid?(kinds)
    (kinds.join(" ") + " ").match?(/\A(?:req )*(?:opt )*(?:rest )?(?:req )*(?:block )?\z/)
  end

  def self.analyze(row)
    return { reason: "overridden" } if row["override"]
    return { reason: "missing" } unless row["target"]
    wrapper = row.fetch("wrapper").fetch("parameters")
    shape = shape(row.fetch("target").fetch("parameters"))
    return { reason: "keywords or unsupported parameters" } unless shape

    if wrapper != FORWARD
      return { reason: "wrapper changed" } unless wrapper == [%w[req arg]] && shape == [1, 0, false, 0]
      return { shape:, first_rejected: nil }
    end
    leading, opt, rest, trailing = shape
    first = if leading + trailing > 0
              0
            elsif !rest
              opt + 1
            end
    { shape:, first_rejected: first }
  end

  def self.verify(sites, gems, cache)
    sites.uniq.group_by { _1.fetch("gem") }.each do |name, group|
      gem = gems.find { _1.fetch("name") == name }
      file = File.join(cache, "#{gem.fetch('id')}.gem")
      raise "Changed archive" unless Digest::SHA256.file(file).hexdigest == gem.fetch("sha256")
      paths = group.group_by { _1.fetch("path") }
      Inventory.sources(file) do |path, entry|
        locations = paths.delete(path) or next
        source = entry.read
        digest = Digest::SHA256.hexdigest(source)
        locations.each do |location|
          raise "Changed #{path}" unless digest == location.fetch("sha256")
          raise "Invalid line" unless (1..source.lines.size).cover?(location.fetch("line"))
        end
      end
      raise "Missing files" unless paths.empty?
    end
  end

  def self.run(root, cache)
    trace = JSON.parse(File.read("#{root}/dynamic_trace.json"))
    raise unless Digest::SHA256.file("#{root}/runtime.json").hexdigest == trace.fetch("runtime_sha256")
    inventory = JSON.parse(File.read("#{root}/source.json"))
    rows = trace.fetch("rows")
    raise unless rows.map { _1.fetch("key") }.uniq.size == rows.size
    sites = rows.flat_map do |row|
      list = %w[wrapper target override].filter_map { row[_1] }.map { _1.fetch("site") }
      list << row.fetch("macro") if row["kind"] == "callback"
      list
    end
    verify(sites, inventory.fetch("gems"), cache)
    delegates, callbacks = rows.partition { _1.fetch("kind") == "delegate" }
    results = delegates.map { |row| { key: row.fetch("key"), via: row.fetch("via"), **analyze(row) } }
    conformances = trace.fetch("conformances")
    raise unless conformances.size == 9 && conformances.uniq.size == 9
    conformances.each do |conformance|
      result = results.find { _1[:via] == conformance["via"] && _1[:key].last == conformance["name"] }
      raise unless result.fetch(:first_rejected) == (conformance["name"] == "reorder" ? nil : conformance.fetch("count"))
    end
    summary = { pending: trace.fetch("pending"), delegates: results.size, callbacks: callbacks.size,
                aliases: callbacks.count { _1.fetch("aliased") }, shapes: results.count { _1[:shape] },
                rejected: results.count { _1[:first_rejected] }, gaps: results.filter_map { _1[:reason] }.tally,
                other_origins: trace.fetch("pending") - rows.size }
    warn summary.inspect
    File.write("#{root}/delegates.json", JSON.generate({ summary:, results: }))
  end
end

Delegates.run(*ARGV) if $PROGRAM_NAME == __FILE__
