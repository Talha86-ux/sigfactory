# frozen_string_literal: true

# Keeps what a conformance printed and the evidence it left, and gives them back
# while nothing the conformance stood on has changed, so a pipeline does not run
# the same conformance again. A wrong hit would hide a real change, so any doubt
# means run: a conformance this file cannot key is run every time.
#
#   ruby conformance_cache.rb fetch CACHE KEY_FILE CONFORMANCE [ARGUMENT...]
#   ruby conformance_cache.rb store CACHE KEY_FILE STDOUT_FILE STDERR_FILE
#   ruby conformance_cache.rb prune CACHE DAYS
#
# Both read SIGFACTORY_RUN_EVIDENCE (the evidence folder of this run) and
# SIGFACTORY_INVENTORY (inventory.rb of this run's lock), as the conformance does.
#
# fetch exits 0 after it printed the kept output and copied the kept
# evidence, with "reused_from" added. It exits MISS after it wrote the key
# to KEY_FILE, and NOT_KEPT, with the reason on stderr, for a conformance that
# is run every time. store keeps a run that exited 0 under the key that
# fetch wrote before the run, so a file that changed while the conformance ran
# does not name what it ran on. prune removes the entries no fetch gave
# back in the last DAYS days, so a folder kept from run to run does not grow
# without end.
#
# The key has three parts. The fixed part: the SHA-256 of the conformance,
# of conformance_server.rb, and of this file's own code (KEY_CODE); of every file of an application whose
# config/environment.rb the conformance requires through require_relative,
# found by a walk of its require_relative tree with Prism; RUBY_DESCRIPTION; the Lean
# toolchain this repository names, since a conformance takes the cases a Lean
# model prints (those are an argument file, so in the key by their content
# too); each
# argument, a file by its content and anything else as text; and the
# environment the conformance reads. The gems: an entry holds the gems the
# conformance loaded (run_evidence.rb, "loaded"), and it is a hit only while
# each is the same now (loaded_gems.rb): the same archive digest in this
# run's inventory or in the lock the conformance runs on, the same git
# revision, or a default gem of the same Ruby. A gem the conformance did not
# load can change and still give a hit.
# The repository: an entry holds the files of this repository the
# conformance loaded, read, or listed (run_evidence.rb, "repository", from
# repository_inputs.rb), and it is a hit only while each is the same now.
# A file the walk finds but the run never loaded can change and still give
# a hit; the walk still decides what is never kept (a computed require, a
# load, a variable read with a computed name) and which variables are in
# the key.
require "digest"
require "fileutils"
require "json"
require "prism"
require "time"
require "tmpdir"
require_relative "loaded_gems"
require_relative "repository_inputs"
require_relative "tree_digest"

module ConformanceCache
  VARIABLE = "SIGFACTORY_CONFORMANCE_CACHE"
  MISS = 3
  NOT_KEPT = 4
  ROOT = File.expand_path("../..", __dir__)
  HARNESS = File.expand_path("run_evidence.rb", __dir__)
  # A conformance may run in a child of this server, which does its part of
  # the conformance's start (pipeline/run.sh). The server is the program
  # of its process, which $LOADED_FEATURES does not hold, so it is in the
  # fixed part, as the conformance is.
  SERVER = File.expand_path("conformance_server.rb", __dir__)
  EVIDENCE = "SIGFACTORY_RUN_EVIDENCE"
  TOOLCHAIN = File.join(ROOT, "verification", "lean", "lean-toolchain")
  LEAN = File.file?(TOOLCHAIN) ? File.read(TOOLCHAIN).strip : nil
  INVENTORY = "SIGFACTORY_INVENTORY"
  # The code that decides a hit, which a kept result stands on as much as
  # on what it ran.
  KEY_CODE = %w[conformance_cache.rb repository_inputs.rb loaded_gems.rb tree_digest.rb].map { File.expand_path(_1, __dir__) }.freeze

  # Conformances run every time in this version, with the reason.
  UNKEPT = {
    "writer_conformance" => "it reads the app's own code from a booted copy of the target",
    "postgres_timestamps_conformance" => "it reads a database server",
    "library_surface_conformance" => "it reads the app folder it takes"
  }.freeze
  # Conformances run every time while a variable is set, with the reason.
  UNKEPT_WITH = {}.freeze

  # Variables the conformance reads that are not in the key: each is checked
  # another way.
  UNKEYED = {
    EVIDENCE => "the folder the evidence goes to",
    INVENTORY => "each loaded gem is checked against it",
    # Each folder in it is named after the archives it installs and the
    # Ruby (installed_archives.rb), which the loaded gems and the Ruby of the
    # key already name.
    "SIGFACTORY_INSTALL_CACHE" => "the root of the folders installed from archives",
    VARIABLE => "the folder kept results go to"
  }.freeze
  # Variables Ruby, Bundler or Rails read in the conformance's process, which no
  # walk of this repository finds.
  PROCESS = %w[BUNDLE_GEMFILE BUNDLE_LOCKFILE BUNDLE_PATH GEM_HOME GEM_PATH RUBYOPT RUBYLIB RAILS_ENV DATABASE_URL].freeze
  # Parts of an application's folder that Ruby does not read when it boots.
  APP_SKIPPED = %w[tmp log .gem_rbs_collection node_modules].freeze

  class Unkept < StandardError; end

  module_function

  def digest(file) = Digest::SHA256.file(file).hexdigest

  # The files of the conformance and of the harness, the applications they boot,
  # and the names of the environment variables they read.
  def walk(files, root: ROOT)
    seen = {}
    apps = {}
    names = {}
    pending = files.map { File.expand_path(_1) }
    until pending.empty?
      file = pending.shift
      next if seen.key?(file)
      seen[file] = true
      constants = {}
      reads = []
      nodes = [Prism.parse_file(file).value]
      until nodes.empty?
        node = nodes.pop
        nodes.concat(node.compact_child_nodes)
        case node
        when Prism::ConstantWriteNode
          constants[node.name] = node.value.unescaped if node.value.is_a?(Prism::StringNode)
        when Prism::CallNode
          place = "#{file}:#{node.location.start_line}"
          argument = node.arguments&.arguments&.first
          if node.receiver.nil? && node.name == :require_relative
            raise Unkept, "#{place} requires a computed path" unless argument.is_a?(Prism::StringNode)
            target = File.expand_path(argument.unescaped, File.dirname(file))
            target += ".rb" unless target.end_with?(".rb")
            raise Unkept, "#{place} requires #{target}, outside #{root}" unless target.start_with?("#{root}/")
            app = File.dirname(target, 2)
            if target.end_with?("/config/environment.rb") && File.file?(File.join(app, "Gemfile"))
              apps[app] = true
            else
              pending << target
            end
          elsif node.receiver.nil? && node.name == :load
            raise Unkept, "#{place} loads a file"
          elsif node.receiver.is_a?(Prism::ConstantReadNode) && node.receiver.name == :ENV
            case node.name
            when :[], :fetch, :key?, :include?, :has_key?
              reads << [argument, place]
            when :[]=, :store, :delete
              nil
            else
              raise Unkept, "#{place} reads the environment with ENV.#{node.name}"
            end
          end
        end
      end
      # A constant names a variable in the file that defines it.
      reads.each do |argument, place|
        name = case argument
               when Prism::StringNode then argument.unescaped
               when Prism::ConstantReadNode, Prism::ConstantPathNode then constants[argument.slice.split("::").last.to_sym]
               end
        raise Unkept, "#{place} reads a variable with a computed name" unless name
        names[name] = true
      end
    end
    [seen.keys.sort, apps.keys.sort, names.keys.sort]
  end

  def app_files(app)
    Dir.glob("**/*", File::FNM_DOTMATCH, base: app).reject do |path|
      path.split("/").any? { APP_SKIPPED.include?(_1) } || !File.file?(File.join(app, path))
    end.sort
  end

  # The value of a variable in the key: a file by its content, so that two
  # runs that write to other folders can agree, a path in a folder with
  # nothing there as absent (the questions file is made only when a lookup
  # asks), and anything else as text.
  def value(name, env)
    text = env[name]
    return nil if text.nil?
    return { "file" => digest(text) } if File.file?(text)
    raise Unkept, "#{name} names the folder #{text}" if File.directory?(text)
    return { "absent" => true } if text.include?("/") && !File.exist?(text) && File.directory?(File.dirname(text))
    text
  end

  # The fixed part of the key, or Unkept with the reason.
  def key(conformance, arguments, env: ENV, root: ROOT, harness: HARNESS, server: SERVER, ruby: RUBY_DESCRIPTION, lean: LEAN)
    name = File.basename(conformance, ".rb")
    raise Unkept, "#{name}: #{UNKEPT.fetch(name)}" if UNKEPT.key?(name)
    if (variable, reason = UNKEPT_WITH[name]) && !env[variable].to_s.empty?
      raise Unkept, "#{name} with #{variable} set: #{reason}"
    end
    # The harness and what it loads are in the record of the run: a -r file
    # is in $LOADED_FEATURES. The conformance file is the one Ruby runs as
    # the program, which $LOADED_FEATURES does not hold.
    _, apps, names = walk([conformance, harness], root:)
    files = [File.expand_path(conformance), server].compact
    # With no BUNDLE_GEMFILE, Bundler takes the Gemfile of the directory.
    gemfile = env["BUNDLE_GEMFILE"].to_s.empty? ? File.expand_path("Gemfile") : env["BUNDLE_GEMFILE"]
    bundle = [gemfile, "#{gemfile}.lock", gemfile.sub(/Gemfile\z/, "Gemfile.lock")].uniq.select { File.file?(_1) }
    parts = {
      "conformance" => name,
      "ruby" => ruby,
      "lean" => lean,
      # The digests of the stored evidence are in this form.
      "digest_form" => TreeDigest.form_name,
      "files" => files.to_h { [relative(_1, root), digest(_1)] },
      "key_code" => KEY_CODE.to_h { [File.basename(_1), digest(_1)] },
      "apps" => apps.to_h { |app| [relative(app, root), app_files(app).to_h { [_1, digest(File.join(app, _1))] }] },
      "arguments" => arguments.map { File.file?(_1) ? { "file" => digest(_1) } : _1 },
      "bundle" => bundle.to_h { [File.basename(_1), digest(_1)] },
      "environment" => (names - UNKEYED.keys | PROCESS).sort.to_h { [_1, value(_1, env)] }
    }
    [name, Digest::SHA256.hexdigest(JSON.generate(parts)), parts]
  end

  def relative(path, root) = path.delete_prefix("#{root}/")

  # What each gem is now, as run_evidence.rb names the gems a conformance loaded
  # (loaded_gems.rb): the inventory, the lock the conformance will run on, and
  # the default gems of this Ruby.
  def inventory(env, ruby: RUBY_DESCRIPTION)
    file = env[INVENTORY].to_s
    return {} if file.empty?
    gems = JSON.parse(File.read(file, encoding: "UTF-8")).fetch("gems").to_h { [_1.fetch("id"), _1.fetch("sha256")] }
    LoadedGems.known(gems, LoadedGems.lockfile(env), ruby:)
  end

  def entries(cache, name, fixed)
    Dir[File.join(cache, name, fixed, "*", "entry.json")].sort.reverse.map { File.dirname(_1) }
  end

  # The newest kept entry whose loaded gems this inventory holds with the
  # same archive digests and whose files of the repository are the same
  # now, or nil. An entry with no record of the repository is never given
  # back.
  def find(cache, name, fixed, gems, root)
    entries(cache, name, fixed).find do |entry|
      kept = JSON.parse(File.read(File.join(entry, "entry.json")))
      kept.fetch("loaded").all? { |id, sha| !sha.nil? && gems[id] == sha } &&
        kept["repository"] && RepositoryInputs.differences(kept["repository"], root).empty?
    end
  end

  def fetch(cache, key_file, conformance, arguments, env: ENV, out: $stdout, root: ROOT, harness: HARNESS, server: SERVER, ruby: RUBY_DESCRIPTION, lean: LEAN)
    name, fixed, parts = key(conformance, arguments, env:, root:, harness:, server:, ruby:, lean:)
    gems = inventory(env, ruby:)
    entry = find(cache, name, fixed, gems, root)
    unless entry
      File.write(key_file, JSON.generate("name" => name, "fixed" => fixed, "parts" => parts))
      reason = missed(cache, name, fixed, parts, gems, root)
      warn "conformance cache: ran: #{name}: #{reason}" if reason
      return MISS
    end
    kept = JSON.parse(File.read(File.join(entry, "entry.json")))
    # The time of the last use, which prune reads.
    FileUtils.touch(File.join(entry, "entry.json"))
    folder = env.fetch(EVIDENCE)
    FileUtils.mkdir_p(folder)
    facts = JSON.parse(File.read(File.join(entry, "evidence.json")))
    facts["reused_from"] = kept.slice("time", "commit")
    File.write(File.join(folder, "#{name}.json"), "#{JSON.pretty_generate(facts)}\n")
    FileUtils.cp(File.join(entry, "evidence.closure"), File.join(folder, "#{name}.closure"))
    out.write(File.binread(File.join(entry, "stdout")))
    0
  end

  # Why the newest kept entry of the conformance was not given back: the
  # parts of its key that differ, or the loaded gems that are not the same
  # now; nil when nothing of the conformance is kept. A run that keeps
  # running a conformance says so, and the log names the input to look at.
  def missed(cache, name, fixed, parts, gems, root)
    newest = Dir[File.join(cache, name, "*", "*", "entry.json")].max_by { File.mtime(_1) }
    return nil unless newest

    entry = File.dirname(newest)
    if File.basename(File.dirname(entry)) == fixed
      kept = JSON.parse(File.read(newest))
      changed = kept.fetch("loaded").reject { |id, sha| !sha.nil? && gems[id] == sha }.keys
      return "the loaded gems differ: #{changed.first(5).join(', ')}" unless changed.empty?
      return "the entry holds no record of the repository" unless kept["repository"]

      files = RepositoryInputs.differences(kept["repository"], root)
      return "the files of the repository it stood on differ: #{files.first(5).join(', ')}#{files.size > 5 ? " and #{files.size - 5} more" : ''}"
    end
    kept = JSON.parse(File.read(File.join(entry, "key.json")))
    differences = (parts.keys | kept.keys).flat_map do |part|
      now, before = parts[part], kept[part]
      next [] if now == before
      next [part] unless now.is_a?(Hash) && before.is_a?(Hash)

      (now.keys | before.keys).reject { now[_1] == before[_1] }.map { "#{part} #{_1}" }
    end
    "the key differs in #{differences.first(5).join(', ')}#{differences.size > 5 ? " and #{differences.size - 5} more" : ''}"
  end

  # Keeps a run that exited 0, unless it cannot be judged by its gems.
  # Returns nil when kept, or why not.
  def store(cache, key_file, stdout_file, stderr_file, env: ENV, root: ROOT)
    key = JSON.parse(File.read(key_file))
    name = key.fetch("name")
    if File.read(stderr_file, encoding: "BINARY").include?("premise stopped")
      return "#{name} printed a premise stop and exited 0; that is a finding to read before any reuse"
    end
    folder = env.fetch(EVIDENCE)
    evidence = File.join(folder, "#{name}.json")
    closure = File.join(folder, "#{name}.closure")
    return "#{name} left no evidence" unless File.file?(evidence) && File.file?(closure)
    facts = JSON.parse(File.read(evidence))
    return "#{name} was reused, not run" if facts.key?("reused_from")
    loaded = facts.fetch("loaded", nil)
    return "#{name} has no loaded gems in its evidence" unless loaded.is_a?(Hash)
    return "#{name} loaded gems with no archive digest: #{loaded.select { _2.nil? }.keys.join(', ')}" if loaded.value?(nil)
    outside = facts.fetch("loaded_outside")
    return "#{name} loaded gems the lock does not hold: #{outside.keys.join(', ')}" unless outside.empty?
    repository = facts["repository"]
    return "#{name} has no record of the files of the repository it stood on" unless repository.is_a?(Hash)
    place = File.join(cache, name, key.fetch("fixed"))
    FileUtils.mkdir_p(place)
    staging = Dir.mktmpdir(".keeping-", place)
    FileUtils.cp(stdout_file, File.join(staging, "stdout"))
    FileUtils.cp(evidence, File.join(staging, "evidence.json"))
    FileUtils.cp(closure, File.join(staging, "evidence.closure"))
    File.write(File.join(staging, "key.json"), JSON.pretty_generate(key.fetch("parts")))
    time = Time.now.utc
    File.write(File.join(staging, "entry.json"),
      JSON.pretty_generate("time" => time.iso8601, "commit" => commit(root), "loaded" => loaded, "repository" => repository))
    File.rename(staging, File.join(place, "#{time.strftime('%Y%m%dT%H%M%S%6N')}-#{Process.pid}"))
    nil
  end

  # Removes each entry whose last use, or its keeping when none followed,
  # is before the time, and the folders that hold no entry after it.
  # Returns how many entries went.
  def prune(cache, before:)
    gone = Dir[File.join(cache, "*", "*", "*", "entry.json")].count do |file|
      next false unless File.mtime(file) < before

      FileUtils.rm_r(File.dirname(file))
      true
    end
    Dir[File.join(cache, "*", "*")].each { Dir.rmdir(_1) if Dir.empty?(_1) }
    Dir[File.join(cache, "*")].each { Dir.rmdir(_1) if File.directory?(_1) && Dir.empty?(_1) }
    gone
  end

  def commit(root)
    head = IO.popen(["git", "-C", root, "rev-parse", "HEAD"], err: File::NULL, &:read).strip
    head.empty? ? nil : head
  end
end

if $PROGRAM_NAME == __FILE__
  command, cache, key_file, *rest = ARGV
  case command
  when "fetch"
    begin
      exit ConformanceCache.fetch(cache, key_file, rest.fetch(0), rest.drop(1))
    rescue ConformanceCache::Unkept => e
      warn "conformance cache: not kept: #{e.message}"
      exit ConformanceCache::NOT_KEPT
    end
  when "store"
    reason = ConformanceCache.store(cache, key_file, *rest.first(2))
    warn "conformance cache: not kept: #{reason}" if reason
  when "prune"
    days = Integer(key_file)
    gone = ConformanceCache.prune(cache, before: Time.now - (days * 86_400))
    puts "conformance cache: removed #{gone} entries no run used in #{days} days"
  else
    abort "usage: conformance_cache.rb fetch CACHE KEY_FILE CONFORMANCE [ARGUMENT...] | store CACHE KEY_FILE STDOUT_FILE STDERR_FILE | prune CACHE DAYS"
  end
end
