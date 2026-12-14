# frozen_string_literal: true

# Says where the signatures of a folder declare each method a call gap
# names: in RBS's own core or standard library, in the RBS collection, in a
# signature a gem ships, or in the folder's own `sig/`. A gap between two
# sets of signatures mixes those: only some of what one side knows comes
# from the collection, and the rest stays when the collection goes.
# Run it in the folder, in the folder's bundle, so RBS finds the same gems
# the checker read there:
#
#   bundle exec ruby <checkout>/verification/metrics/declared_in.rb GAP.json SIDE [--top 20]
#
# GAP.json is what `call_gap.rb --json` printed, and SIDE the name of the
# side whose folder this is. It reads signatures only and runs no checker.
require "json"
require "yaml"
require "pathname"
require "rbs"

module DeclaredIn
  LISTS = { "by_origin" => "calls only this side checks, by where the other lost the type",
            "results_by_declaration" => "calls whose result only this side knows" }.freeze

  # The environment of the folder as its Steepfile names it: the collection
  # when the folder has one, each `library`, and each `signature` folder.
  def self.environment(root)
    loader = RBS::EnvironmentLoader.new
    steepfile = File.read(File.join(root, "Steepfile"))
    collection = Pathname(root) / "rbs_collection.yaml"
    if collection.file? && !steepfile.match?(/^\s*disable_collection\b/)
      lock = RBS::Collection::Config.to_lockfile_path(collection)
      loader.add_collection(RBS::Collection::Config::Lockfile.from_lockfile(lockfile_path: lock, data: YAML.load_file(lock.to_s)))
    end
    steepfile.scan(/^\s*library\s+(.+)$/).flat_map { _1.first.scan(/"([^"]+)"/) }.flatten.each { loader.add(library: _1, version: nil) }
    steepfile.scan(/^\s*signature\s+(.+)$/).flat_map { _1.first.scan(/"([^"]+)"/) }.flatten.each { loader.add(path: Pathname(root) / _1) }
    RBS::Environment.from_loader(loader).resolve_type_names
  end

  def self.kind(path, root)
    file = path.to_s
    rbs = Gem.loaded_specs.fetch("rbs").full_gem_path
    if file.include?("/.gem_rbs_collection/") then "collection"
    elsif file.start_with?(File.join(rbs, "core")) then "core"
    elsif file.start_with?(File.join(rbs, "stdlib")) then "standard library"
    elsif file.start_with?(File.join(File.realpath(root), "")) || !file.start_with?("/") then "own"
    else "gem"
    end
  end

  # The library a signature file belongs to, for the kinds that have one:
  # a folder of the collection, a library of RBS's standard library, a gem.
  def self.library(path, root)
    file = path.to_s
    case kind(path, root)
    when "collection" then file[%r{/\.gem_rbs_collection/([^/]+)/}, 1]
    when "standard library" then file[%r{/stdlib/([^/]+)/}, 1]
    when "gem" then file[%r{/gems/([^/]+)/}, 1]&.sub(/-\d[^-]*\z/, "")
    end
  end

  # The files that declare what a gap's name stands for: a method by the
  # members that define it, a constant by its declarations.
  def self.files(name, env, builder)
    text = name.sub(/ \(block parameter\)\z/, "")
    if (constant = text[/\A\(constant (.+)\)\z/, 1])
      type_name = RBS::TypeName.parse(constant.start_with?("::") ? constant : "::#{constant}")
      entry = env.class_decls[type_name] || env.constant_decls[type_name]
      return [] unless entry

      declarations = entry.respond_to?(:each_decl) ? entry.each_decl.to_a : [entry.decl]
      declarations.filter_map { _1.location&.buffer&.name }
    elsif (match = text.match(/\A(::[\w:]+)([#.])(.+)\z/))
      type_name = RBS::TypeName.parse(match[1])
      definition = if type_name.interface? then builder.build_interface(type_name)
                   elsif match[2] == "#" then builder.build_instance(type_name)
                   else builder.build_singleton(type_name)
                   end
      method = definition.methods[match[3].to_sym] or return []
      method.defs.filter_map { _1.member.location&.buffer&.name }
    else
      []
    end
  rescue RBS::BaseError, RuntimeError
    []
  end

  def self.read(gap, side, root, top: 20)
    env = environment(root)
    builder = RBS::DefinitionBuilder.new(env: env)
    places = Hash.new do |known, name|
      found = files(name, env, builder)
      known[name] = { kind: found.map { kind(_1, root) }.uniq.sort.join(" + ").then { _1.empty? ? "not a declaration" : _1 },
                      libraries: found.filter_map { library(_1, root) }.uniq.sort }
    end
    LISTS.keys.to_h do |list|
      rows = gap.fetch("only").fetch(side).fetch(list).map { { name: _1.fetch("name"), calls: _1.fetch("calls"), **places[_1.fetch("name")] } }
      by_kind = rows.group_by { _1[:kind] }.to_h do |kind, found|
        libraries = found.each_with_object(Hash.new(0)) { |row, calls| row[:libraries].each { calls[_1] += row[:calls] } }
        [kind, { calls: found.sum { _1[:calls] }, libraries: libraries.sort_by { |name, calls| [-calls, name] }.to_h,
                 top: found.first(top).map { _1.slice(:name, :calls) } }]
      end
      [list, by_kind.sort_by { |_, found| -found[:calls] }.to_h]
    end
  end

  def self.report(result)
    result.flat_map do |list, by_kind|
      ["#{LISTS.fetch(list)}:"] + by_kind.flat_map do |kind, found|
        libraries = found[:libraries].map { |name, calls| "#{name} #{calls}" }.join(", ")
        [format("  %5d  declared in: %s", found[:calls], kind), *("         of: #{libraries}" unless libraries.empty?)] +
          found[:top].map { format("         %5d  %s", _1[:calls], _1[:name]) }
      end
    end.join("\n")
  end
end

if $PROGRAM_NAME == __FILE__
  top = (at = ARGV.index("--top")) ? Integer(ARGV.delete_at(at + 1).tap { ARGV.delete_at(at) }) : 20
  json = ARGV.delete("--json")
  gap, side = ARGV
  abort "usage: declared_in.rb GAP.json SIDE [--top N] [--json]" unless side
  result = DeclaredIn.read(JSON.parse(File.read(gap)), side, Dir.pwd, top: top)
  puts json ? JSON.pretty_generate(result) : DeclaredIn.report(result)
end
