# frozen_string_literal: true

# Lists the premises each contract under verification/ ties its Lean model
# to, by kind, read from the contract's own source with Prism:
#
# - marker: a stripped line that must be somewhere in a locked file. A path
#   key such as "lib/active_record/transactions.rb", or a constant named
#   *MARKERS or *SOURCES, holds them. An inner array is one marker that one
#   version or another writes.
# - digest: the SHA-256 of a locked file on a reviewed list. Several digests
#   under one key are the versions reviewed for one premise.
# - derived: a premise the contract reads from the locked code itself, named
#   in the contract's DERIVED_PREMISES constant.
#
# A marker can stay while another line of its method changes. So a marker
# that sits in a def is held to that def's body: premises.lock.json lists
# the bodies that were reviewed (dependencies/method_review.rb keeps it),
# and such a marker counts as the kind `method`. What is left as `marker`
# is a line in a class body, or one that no reviewed method holds. It is
# the weakest kind; `--check` fails when its count rises above the ratchet,
# and when more methods of the list have no claim than the ratchet holds.
require "json"
require "prism"

module Premises
  ROOT = File.expand_path("..", __dir__)
  RATCHET = File.join(__dir__, "premises.ratchet.json")
  LOCK = File.join(__dir__, "premises.lock.json")
  PATH_KEY = %r{\A(?:lib|app|exe|ext)/[\w./-]+\.rb\z}
  DIGEST = /\A\h{64}\z/
  HOLDER = /(?:MARKERS|SOURCES)\z/
  LOCAL = /(?:markers|patterns|requirements)\z/

  # computed marks a marker the contract builds with code: its text here is
  # that code, not a line of the library.
  Premise = Struct.new(:file, :line, :kind, :key, :values, :computed, keyword_init: true)

  def self.files(root = ROOT)
    Dir[File.join(root, "**", "*.rb")].sort.reject do |path|
      path.include?("/targets/") || path.end_with?("_test.rb") || path == __FILE__
    end
  end

  def self.list(root = ROOT)
    files(root).flat_map { |path| of(path.delete_prefix("#{root}/"), File.read(path, encoding: "UTF-8")) }
  end

  def self.of(file, source)
    found = []
    seen = {}.compare_by_identity
    visit = lambda do |node, holder|
      case node
      when Prism::ConstantWriteNode
        value = node.value
        value = value.receiver if value.is_a?(Prism::CallNode) && value.name == :freeze
        if node.name == :DERIVED_PREMISES && value.is_a?(Prism::ArrayNode)
          value.elements.each do |element|
            found << Premise.new(file:, line: element.location.start_line, kind: "derived", key: nil, values: [text(element)])
          end
          return
        end
        holder = node.name.to_s.match?(HOLDER)
        if holder && value.is_a?(Prism::ArrayNode)
          lines(value, file, nil, found, seen)
          return
        end
      when Prism::LocalVariableWriteNode
        # A list written inline, as markers = ["def x", ...] before the
        # lines are looked up.
        if node.name.to_s.match?(LOCAL) && node.value.is_a?(Prism::ArrayNode) &&
           node.value.elements.all? { _1.is_a?(Prism::StringNode) || _1.is_a?(Prism::ArrayNode) }
          lines(node.value, file, nil, found, seen)
          return
        end
      when Prism::AssocNode
        key = node.key
        path = key.is_a?(Prism::StringNode) && key.unescaped.match?(PATH_KEY)
        if (path || (holder && key.is_a?(Prism::ConstantReadNode))) && node.value.is_a?(Prism::ArrayNode)
          lines(node.value, file, text(key), found, seen)
          return
        end
      when Prism::StringNode
        if node.unescaped.match?(DIGEST) && !seen[node]
          found << Premise.new(file:, line: node.location.start_line, kind: "digest", key: nil, values: [node.unescaped])
        end
      end
      node.compact_child_nodes.each { visit.(_1, holder) }
    end
    visit.(Prism.parse(source).value, false)
    found
  end

  # The elements of one premise array. Digests under one key are one premise
  # with several reviewed versions; every other element is one marker.
  def self.lines(array, file, key, found, seen)
    array.breadth_first_search { seen[_1] = true if _1.is_a?(Prism::StringNode); false }
    digests, markers = array.elements.partition { _1.is_a?(Prism::StringNode) && _1.unescaped.match?(DIGEST) }
    unless digests.empty?
      found << Premise.new(file:, line: array.location.start_line, kind: "digest", key:, values: digests.map(&:unescaped))
    end
    markers.each do |element|
      parts = element.is_a?(Prism::ArrayNode) ? element.elements : [element]
      computed = true unless parts.all?(Prism::StringNode)
      found << Premise.new(file:, line: element.location.start_line, kind: "marker", key:, values: parts.map { text(_1) }, computed:)
    end
  end

  def self.text(node)
    node.is_a?(Prism::StringNode) ? node.unescaped : node.slice
  end

  def self.locked(path = LOCK) = File.exist?(path) ? JSON.parse(File.read(path)) : {}

  # The marker premises that a method with a reviewed body holds: one of
  # the premise's texts is a marker of such a method, in the premise's file
  # when it names one.
  def self.held(premises, lock)
    paths = {}
    lock.each do |key, entry|
      next if entry.fetch("reviewed").empty?
      entry.fetch("markers").each { (paths[_1] ||= []) << key.split(" ", 3)[1] }
    end
    premises.select do |premise|
      premise.kind == "marker" && premise.values.any? do |text|
        found = paths[text] or next false
        !premise.key&.match?(PATH_KEY) || found.include?(premise.key)
      end
    end
  end

  def self.counts(root = ROOT, lock = locked)
    premises = list(root)
    counts = %w[derived digest marker].to_h { |kind| [kind, premises.count { _1.kind == kind }] }
    held = held(premises, lock).size
    { "derived" => counts["derived"], "digest" => counts["digest"], "method" => held, "marker" => counts["marker"] - held }
  end

  # The methods of the list, and those with no claim yet: a claim says what
  # the contracts take from the method, which a reader of a changed body
  # needs.
  def self.methods(lock = locked)
    { "listed" => lock.size, "unclaimed" => lock.count { |_, entry| !entry["claim"] } }
  end

  # Fails when a count rises above the ratchet, and asks for the ratchet to
  # come down when one falls below it.
  def self.check(root = ROOT, ratchet = RATCHET, lock = locked)
    held = JSON.parse(File.read(ratchet))
    now = { "marker" => counts(root, lock).fetch("marker"), "unclaimed" => methods(lock).fetch("unclaimed") }
    advice = { "marker" => "write the marker as \"Owner#name: line\" and put the method on the list, or derive the premise",
               "unclaimed" => "give each new method a claim with method_review.rb claim" }
    held.each do |name, limit|
      count = now.fetch(name)
      return [false, "#{name} rose from #{limit} to #{count}: #{advice.fetch(name)}"] if count > limit
      return [false, "#{name} fell from #{limit} to #{count}: lower #{File.basename(ratchet)} to #{count}"] if count < limit
    end
    [true, "#{held.map { |name, limit| "#{limit} #{name}" }.join(', ')}, as the ratchet holds"]
  end
end

if $PROGRAM_NAME == __FILE__
  case ARGV.first
  when "--check"
    ok, message = Premises.check
    (ok ? $stdout : $stderr).puts(message)
    exit(ok ? 0 : 1)
  when "--json"
    puts JSON.pretty_generate(Premises.list.map { _1.to_h.compact })
  else
    all = Premises.list
    held = Premises.held(all, Premises.locked).to_h { [_1, true] }.compare_by_identity
    all.group_by(&:file).each do |file, premises|
      counts = premises.map { held[_1] ? "method" : _1.kind }.tally.sort.map { |kind, n| "#{kind} #{n}" }.join(", ")
      puts "#{file}: #{counts}"
    end
    puts "total: #{Premises.counts.map { |kind, n| "#{kind} #{n}" }.join(', ')}"
    puts "methods: #{Premises.methods.map { |name, n| "#{name} #{n}" }.join(', ')}"
  end
end
