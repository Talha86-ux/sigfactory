# frozen_string_literal: true

require "digest"
require "json"
require "rubygems/package"
require "rubygems/installer"

# Prepare an exact dependency closure from the verified archive inventory.
# Only the designated run directory receives new gem installations.
module ArchiveDependency
  def self.verified_archive(row, cache)
    id = row.fetch("id")
    raise "Invalid archive identity" unless id.match?(/\A[a-zA-Z0-9_.-]+\z/)
    expected = row.fetch("sha256")
    file = File.join(cache, "#{id}.gem")
    raise "Changed archive #{id}" unless Digest::SHA256.file(file).hexdigest == expected

    spec = Gem::Package.new(file).spec
    raise "Unexpected archive metadata #{id}" unless spec.full_name == id && spec.name == row.fetch("name")
    [spec, file]
  end

  def self.closure(names, rows, cache)
    staged = {}
    pending = {}
    visit = lambda do |name|
      return staged.fetch(name) if staged.key?(name)
      raise "Cyclic runtime dependencies at #{name}" if pending[name]
      pending[name] = true
      package = verified_archive(rows.fetch(name), cache)
      spec, = package
      spec.runtime_dependencies.each do |dependency|
        target, = visit.call(dependency.name)
        unless dependency.requirement.satisfied_by?(target.version)
          raise "Locked #{target.full_name} does not satisfy #{dependency}"
        end
      end
      pending.delete(name)
      staged[name] = package
    end
    names.each { visit.call(_1) }
    staged
  end

  # Install the locked closure of names into root from the verified archives,
  # skipping each one already installed at the same version and platform.
  # A replay that activates a library with `gem` then finds the locked one,
  # also when the lock takes it from git and no installed copy has that version.
  def self.install_closure(lock, cache, names, root)
    require_relative "inventory"
    rows = JSON.parse(JSON.generate(Inventory.packages(lock, cache))).to_h { [_1.fetch("name"), _1] }
    installed = Gem::Specification.to_a.map(&:full_name)
    # The replays print their result as JSON on standard output, so the
    # installer's progress lines go to standard error.
    Gem::DefaultUserInteraction.use_ui(Gem::StreamUI.new($stdin, $stderr, $stderr, false)) do
      closure(names, rows, cache).each_value do |spec, file|
        next if installed.include?(spec.full_name)

        Gem::Installer.at(file, install_dir: root, ignore_dependencies: true, document: [], wrappers: false).install
      end
    end
  end

  def self.prepare(input, cache, directory, names)
    inventory = JSON.parse(File.read(input))
    rows = inventory.fetch("gems").to_h { [_1.fetch("name"), _1] }
    installed = Gem::Specification.to_a.group_by(&:name)
    closure = closure(names, rows, cache)
    home = File.join(directory, "gems")
    choices = closure.map do |name, (spec, file)|
      preexisting = installed.fetch(name, []).any? { _1.full_name == spec.full_name && Gem::Platform.match_spec?(_1) }
      raise "Incompatible platform #{spec.full_name}" unless preexisting || Gem::Platform.match_spec?(spec)
      [name, spec.full_name, preexisting ? "installed" : "archive", rows.fetch(name).fetch("sha256"), file]
    end
    pins = choices.map do |name, id, mode, digest, file|
      if mode == "archive"
        Gem::Installer.at(file, install_dir: home, ignore_dependencies: true, document: [], wrappers: false).install
      end
      [name, id, mode, digest]
    end
    tools = %w[prism rbs].filter_map do |name|
      version = inventory.fetch(name)
      # Use the locked implementation when the dependency graph needs
      # the same library. The installed RBS spec still enforces its
      # own Prism requirement during activation.
      next if closure.key?(name)
      match = installed.fetch(name, []).find { _1.version.to_s == version && Gem::Platform.match_spec?(_1) }
      raise "Missing replay tool #{name} #{version}" unless match
      [name, match.full_name, "verifier", "-"]
    end
    File.write(File.join(directory, "activation.tsv"), (pins + tools).map { _1.join("\t") }.join("\n") + "\n")
  end
end

if $PROGRAM_NAME == __FILE__
  input, cache, directory, target, *entries = ARGV
  names = target == "--plan" ? JSON.parse(File.read(entries.fetch(0))).keys : [target]
  ArchiveDependency.prepare(input, cache, directory, names)
end
