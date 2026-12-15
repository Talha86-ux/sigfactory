# frozen_string_literal: true

# Measure source declarations without loading gem code or reading bundled signatures.
require "bundler"
require_relative "../returns/readers"
require_relative "../returns/guarded"
require_relative "../returns/dependency_storage"
require_relative "dependency_native_sqlite"
require_relative "dependency_native_prism"
require "digest"
require "rubygems/package"
require "stringio"
require "zlib"
require_relative "../../lib/sigfactory/outline"

module Inventory
  def self.packages(lock, cache)
    parsed = Bundler::LockfileParser.new(lock)
    hashes = lock.scan(/^  (\S+) \((\S+)\) sha256=([0-9a-f]{64})$/).to_h { |n, v, h| ["#{n}-#{v}", h] }
    locked_specs = parsed.specs.to_h { [_1.full_name, _1] }
    packages = parsed.specs.group_by(&:name).transform_values { _1.map(&:full_name).sort }
    bundler_id = "bundler-#{parsed.bundler_version}" if parsed.bundler_version
    toolchain = bundler_id && hashes.key?(bundler_id) && !packages.key?("bundler")
    packages["bundler"] = [bundler_id] if toolchain
    packages.sort.map do |name, variants|
      candidates = variants.select { File.file?(File.join(cache, "#{_1}.gem")) }
      row = { name:, direct: parsed.dependencies.key?(name), variants: }
      row[:toolchain] = true if toolchain && name == "bundler"
      next row.merge(error: "no cached variant") if candidates.empty?
      if candidates.size > 1
        compatible = candidates.select { locked_specs.key?(_1) && Gem::Platform.match_spec?(locked_specs.fetch(_1)) }
        next row.merge(error: "select one cached variant") unless compatible.one?
        candidates = compatible
        row[:variant_selection] = "unique host-compatible cached variant"
      end

      id = candidates.first
      file = File.join(cache, "#{id}.gem")
      digest = archive_digest(file)
      next row.merge(error: "missing or mismatched checksum") unless hashes[id] == digest

      row.merge(id:, sha256: digest)
    end
  end

  # The SHA-256 of an archive, kept for the life of the process. Each
  # contract of a chain asks for the packages of the whole lock, so the
  # chain hashed every archive more than a hundred times.
  def self.archive_digest(file)
    (@archive_digests ||= {})[archive_key(file)] ||= Digest::SHA256.file(file).hexdigest
  end

  # The text of each Ruby file of an archive, in the archive's order, kept
  # for the life of the process. The contracts of a chain read the same few
  # archives again and again, and each read unpacked the whole archive.
  def self.ruby_texts(file)
    (@ruby_texts ||= {})[archive_key(file)] ||= begin
      texts = {}
      sources(file) { |path, entry| texts[path] = entry.read.freeze if path.end_with?(".rb") }
      texts.freeze
    end
  end

  # What the kept values of an archive are keyed by: the file's identity,
  # size, and change times, so an archive written again is read again.
  def self.archive_key(file)
    stat = File.stat(file)
    [File.expand_path(file), stat.dev, stat.ino, stat.size, stat.mtime.to_r, stat.ctime.to_r]
  end

  def self.sources(file)
    File.open(file, "rb") do |io|
      Gem::Package::TarReader.new(io) do |archive|
        data = archive.find { _1.full_name == "data.tar.gz" } or raise "Missing payload in #{file}"
        Zlib::GzipReader.wrap(StringIO.new(data.read)) do |gz|
          Gem::Package::TarReader.new(gz) do |tar|
            tar.each do |entry|
              next unless entry.file?
              yield entry.full_name, entry
            end
          end
        end
      end
    end
  end

  def self.scan(row, cache)
    return row if row[:error]

    methods = []
    guarded = []
    stored = []
    namespaces = Hash.new(0)
    native = []
    errors = []
    templates = []
    files = 0
    archive = File.join(cache, "#{row.fetch(:id)}.gem")
    sources(archive) do |path, entry|
      native << path if path.end_with?(".so", ".bundle", ".c", ".cpp")
      next unless path.start_with?("lib/") && path.end_with?(".rb")

      files += 1
      source = entry.read
      result = Prism.parse(source)
      unless result.success?
        # A generator copies its templates into an app and runs ERB on them
        # first; Ruby never loads them from the gem. One that is not Ruby
        # until ERB runs (jbuilder's controller templates) is kept apart
        # from a real parse failure.
        (path.match?(%r{\Alib/generators/(?:.*/)?templates/}) ? templates : errors) << path
        next
      end
      guarded.concat(Guarded.find(result.value, path, source))
      candidates, definitions = DependencyStorage.find(result.value, path, source)
      stored.concat(candidates)
      definitions.each { |name, count| namespaces[name] += count }
      readers = Readers.find(result.value)
      digest = Digest::SHA256.hexdigest(source) unless readers.empty?
      Sigfactory::Outline.of(source).each do |owner|
        owner.defined_methods.each do |method|
          next unless method.visibility == "public"

          candidate = { path:, owner: owner.name, kind: owner.kind, **method.to_json_value }
          evidence = readers[[owner.name, method.singleton, method.name]]
          if evidence && candidate[:parameters] == Readers.parameters(evidence)
            candidate[:evidence] = evidence.merge(source_sha256: digest)
          end
          methods << candidate.compact
        end
      end
    end
    native_sqlite = DependencyNativeSQLite.scan(archive) if row.fetch(:name) == "sqlite3"
    row = row.merge(native_sqlite:) if native_sqlite
    native_prism = DependencyNativePrism.scan(archive) if row.fetch(:name) == "prism"
    row = row.merge(native_prism:) if native_prism
    guarded.each do |candidate|
      next unless candidate[:evidence]
      expected = Readers.parameters(candidate[:evidence])
      if candidate[:parameters] == expected
        candidate[:rbs] = Readers.signature(candidate)
        RBS::Parser.parse_signature(candidate[:rbs])
      else
        candidate.delete(:evidence)
      end
    end
    row = row.merge(generator_templates: templates.sort) unless templates.empty?
    row.merge(files:, guarded:, stored:, namespaces:, native: native.sort, parse_errors: errors.sort,
              methods: methods.sort_by { |m| [m[:path], m[:owner], m[:singleton].to_s, m[:name]] })
  end

  def self.report(lock, cache)
    gems = packages(lock, cache).map { scan(_1, cache) }
    namespace_counts = Hash.new(0)
    gems.each { |gem| gem.fetch(:namespaces, {}).each { |owner, count| namespace_counts[owner] += count } }
    gems.each do |gem|
      gem.delete(:namespaces)
      gem.fetch(:stored, []).each do |item|
        item[:rejection] = "multiple lexical definitions" unless namespace_counts[item[:owner]] == 1
      end
    end
    methods = gems.flat_map { _1.fetch(:methods, []) }
    groups = methods.group_by { |m| [m[:owner], m[:singleton], m[:name]] }
    groups.each_value { |group| group.each { _1.delete(:evidence) } if group.size > 1 }
    inferred = methods.select { _1[:evidence] }
    inferred.each do |method|
      method[:rbs] = Readers.signature(method)
      RBS::Parser.parse_signature(method[:rbs])
    end
    summary = {
      conditional_returns: inferred.size, unresolved_returns: methods.size - inferred.size,
      inferred_parameter_slots: inferred.sum { _1[:parameters].size },
      constructor_reader_candidates: gems.sum { |g| g.fetch(:stored, []).count { !_1[:rejection] } },
      indexed_tuple_returns: inferred.count { _1[:evidence].dig(:indexed, :indices) },
      indexed_returns: inferred.count { _1[:evidence][:indexed] },
      local_binding_returns: inferred.count { _1[:evidence][:flow] },
      record_returns: inferred.count { _1[:evidence][:record] },
      tuple_returns: inferred.count { _1[:evidence][:tuple] },
      literal_branch_returns: inferred.count { _1[:evidence][:branches] },
      keyword_literal_returns: inferred.count { _1[:evidence][:keywords] },
      optional_literal_returns: inferred.count { _1[:evidence][:optional_defaults] },
      empty_body_returns: inferred.count { _1[:evidence][:empty_body] },
      receiver_returns: inferred.count { _1[:evidence][:receiver] },
      projected_returns: inferred.count { _1[:evidence].key?(:projection) },
      gems: gems.size, direct: gems.count { _1[:direct] }, toolchain: gems.count { _1[:toolchain] }, unavailable: gems.count { _1[:error] },
      without_candidates: gems.count { _1[:methods] == [] },
      native_candidates: gems.count { _1[:native]&.any? },
      parse_errors: gems.sum { _1.fetch(:parse_errors, []).size },
      generator_templates: gems.sum { _1.fetch(:generator_templates, []).size },
      public_candidates: methods.size, parameter_slots: methods.sum { _1[:parameters].size }
    }
    { ruby: RUBY_VERSION, prism: Prism::VERSION, rbs: RBS::VERSION, lock: Digest::SHA256.hexdigest(lock), summary:, gems: }
  end
end

if $PROGRAM_NAME == __FILE__
  lock, cache = ARGV
  abort "Usage: ruby inventory.rb Gemfile.lock cache" unless lock && cache
  report = Inventory.report(File.read(lock), cache)
  warn report[:summary].inspect
  puts JSON.generate(report)
  exit 1 if report[:summary][:unavailable].positive? || report[:summary][:parse_errors].positive?
end
