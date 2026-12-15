# frozen_string_literal: true

# Calls the method of each candidate on the gems of the bundle it runs in,
# and prints what it saw (candidates.rb holds the candidate to it).
# A receiver is one this conformance makes: a new instance of the owner, or of a
# new class that includes the owner when the owner is a module. It never
# loads the app, it has no database, and it works in a new empty folder, so
# it has nothing of the app to read or write. It does call the method: a
# file of candidates should name methods that read.
#
# With a lock as the second argument it loads the frameworks of that lock
# first, as the surface conformance does. Without one it reads the constants the
# process already has, which is how the test uses it. The frameworks load
# a class when its name is first used, so the third argument, what the
# surface conformance printed, names the library classes a signature can
# declare: the conformance loads each one before it looks for the classes that
# answer a candidate.
#
#   bundle exec ruby verification/signatures/candidate_conformance.rb candidate_plan.json [Gemfile.lock [library_surface_observations.json]]
require "json"
require "tmpdir"
require_relative "../pipeline/class_surface"

module CandidateConformance
  # Receivers made for one candidate, and calls on each. The second call on
  # a receiver sees what the first one kept.
  RECEIVERS = 2
  CALLS = 2
  NAME = Module.instance_method(:name)

  def self.constant(name)
    value = Object.const_get(name)
    value if value.is_a?(Module) && NAME.bind_call(value) == name
  rescue NameError, LoadError
    nil
  end

  # A relative name through the namespaces it was written in, innermost
  # first, as RBS looks it up.
  def self.resolve(nesting, name)
    return constant(name.delete_prefix("::")) if name.start_with?("::")
    (nesting.map { "#{_1}::#{name}" } + [name]).each { |full| found = constant(full) and return found }
    nil
  end

  def self.definition(klass, name)
    klass.instance_method(name).owner
  rescue NameError
    nil
  end

  def self.named_classes
    ObjectSpace.each_object(Class).reject(&:singleton_class?).select { NAME.bind_call(_1) }
  end

  # The classes a signature can put the candidate on: the owner when it is
  # a class, else each named class that includes the module with no named
  # class above it that does. Only one that answers with this definition.
  def self.hosts(owner, name, definition, classes)
    found = owner.is_a?(Class) ? [owner] : classes.select do |klass|
      klass < owner && klass.ancestors.grep(Class).drop(1).none? { NAME.bind_call(_1) && _1 < owner }
    end
    found.select { definition(_1, name) == definition }
  end

  def self.observe(candidate, classes = named_classes)
    owner = constant(candidate.fetch("owner")) or return { unreached: "the owner is not loaded" }
    name = candidate.fetch("name").to_sym
    return { unreached: "the owner does not answer the method" } unless owner.method_defined?(name) || owner.private_method_defined?(name)
    method = owner.instance_method(name)
    visibility = %w[public protected private].find { owner.public_send("#{_1}_method_defined?", name) }
    facts = { defined_in: NAME.bind_call(method.owner), parameters: method.parameters.map { |row| row.map(&:to_s) }, visibility: visibility }
    returns = resolve(candidate.fetch("nesting"), candidate.fetch("returns")) or return facts.merge(unreached: "the return class is not loaded")
    facts[:returns] = NAME.bind_call(returns)
    # A method with another shape is dropped unseen, so it is not called.
    return facts unless visibility == "public" && method.parameters.empty?
    results = []
    begin
      RECEIVERS.times do
        receiver = owner.is_a?(Class) ? owner.new : Class.new { include owner }.new
        CALLS.times { results << receiver.public_send(name) }
      end
    rescue StandardError, ScriptError => error
      return facts.merge(unreached: "#{results.empty? ? "the conformance could not call it" : "a later call raised"}: #{error.class}")
    end
    hosts = hosts(owner, name, method.owner, classes)
    below = classes.select { |klass| hosts.any? { klass < _1 } && definition(klass, name) != method.owner }
    outer = facts[:returns].split("::").then { |parts| (1...parts.size).map { parts.first(_1).join("::") } }
    facts.merge(
      receiver: owner.is_a?(Class) ? "a new instance" : "a new instance of a new class that includes the module",
      calls: results.size, classes: results.map { NAME.bind_call(_1.class).to_s }.tally.sort.to_h,
      misfits: results.reject { _1.is_a?(returns) }.map { NAME.bind_call(_1.class).to_s }.uniq.sort,
      hosts: hosts.map { NAME.bind_call(_1) }.sort, overriders: below.map { NAME.bind_call(_1) }.sort,
      surfaces: ([facts[:returns]] + outer).to_h { [_1, Pipeline::ClassSurface.of(constant(_1))] }
    )
  end

  def self.run(plan)
    classes = named_classes
    plan.fetch("candidates").reject { _1["unsupported"] }.map { { id: _1.fetch("id") }.merge(observe(_1, classes)) }
  end
end

if $PROGRAM_NAME == __FILE__
  plan = JSON.parse(File.read(ARGV.fetch(0)))
  versions = nil
  if ARGV[1]
    lock = File.read(ARGV[1])
    frameworks = %w[activesupport activemodel activerecord actionpack actionview activejob actionmailer railties actioncable actionmailbox]
    locked = frameworks.to_h { [_1, lock[/^    #{_1} \(([^)]+)\)/, 1]] }
    require "rails"
    require "active_record"
    require "action_controller"
    require "action_mailer"
    require "active_job"
    require "action_cable" if locked["actioncable"]
    if locked["actionmailbox"]
      require "action_mailbox"
      require "action_mailbox/base"
    end
    versions = frameworks.to_h { [_1, Gem.loaded_specs[_1]&.version&.to_s] }
    unless versions == locked
      puts JSON.pretty_generate(unresolved: "candidate conformance version mismatch", locked: locked, loaded: versions)
      exit
    end
  end
  if ARGV[2]
    surface = JSON.parse(File.read(ARGV[2]))
    (surface.fetch("classes", {}).keys + surface.fetch("referenced", {}).keys).each { CandidateConformance.constant(_1) }
  end
  observed = Dir.mktmpdir { |dir| Dir.chdir(dir) { CandidateConformance.run(plan) } }
  puts JSON.pretty_generate(versions: versions, candidates: observed)
end
