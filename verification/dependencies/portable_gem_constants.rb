# frozen_string_literal: true

# The constants an application names that belong to its locked gems, not to
# the application and not to Ruby. Each is declared with the methods the
# loaded gem answers, untyped: the shape is the gem's, and the values are
# not claimed. Modules a test includes, such as Devise's helpers, are
# declared here and not mixed into the test class, so that contract stays
# with the helper types.
require_relative "../contracts/contract"
require "digest"
require_relative "../../lib/sigfactory/outline"
require_relative "../web/portable_application"
require_relative "../pipeline/library_surface"

module PortableGemConstants
  # Gems whose require starts a server, or the whole framework surface,
  # stay out. Arel is loaded with Active Record because it is not a gem.
  REQUIRES = {
    "i18n" => "i18n", "ostruct" => "ostruct", "vcr" => "vcr", "git_hub_bub" => "git_hub_bub",
    "warden" => "warden", "devise" => "devise", "omniauth" => "omniauth", "yard" => "yard",
    "sentry-ruby" => "sentry-ruby", "prawn" => "prawn", "scout_apm" => "scout_apm",
    "wicked" => "wicked", "capybara" => "capybara", "rack-mini-profiler" => "rack-mini-profiler",
    "activerecord" => "active_record", "parslet" => "parslet", "svg-graph" => "SVG/Graph/TimeSeries"
  }.freeze
  FRAMEWORK = /\A(?:Rails|Active(?:Record|Model|Support|Job)|Action(?:Controller|Dispatch|Mailer|View|Cable)|Nokogiri)(?:::|\z)/
  MOCHA_REQUIRE = 'require "mocha/minitest"'
  MOCK_REQUIRE = 'require "minitest/mock"'

  def self.plan(root, lock)
    files = Dir.glob("{app,lib,test,config}/**/*.rb", base: root).sort
    defined = []
    names = []
    mocha = false
    minitest_mock = false
    files.each do |name|
      source = File.binread(File.join(root, name))
      mocha ||= source.include?(MOCHA_REQUIRE)
      minitest_mock ||= source.include?(MOCK_REQUIRE)
      outlined = Sigfactory::Outline.of(source)
      defined.concat(outlined.map { _1.name })
      # A superclass the app does not define, such as a gem's parser base,
      # is a constant the app names too.
      outlined.filter_map { _1.superclass&.path&.delete_prefix("::") }.each { names << _1 if _1.match?(/\A[A-Z]/) }
      Sigfactory::Outline.references(source).each do |ref|
        path = ref.path.delete_prefix("::")
        next unless path.match?(/\A[A-Z]/)
        names << path
      end
    end
    names = names.uniq.sort.reject { |name| defined.include?(name) || name.match?(FRAMEWORK) }
    versions = REQUIRES.keys.filter_map do |gem|
      version = lock[/^    #{Regexp.escape(gem)} \(([^)]+)\)/, 1]
      [gem, version] if version
    end.to_h
    versions["mocha"] = lock[/^    mocha \(([^)]+)\)/, 1] if mocha && lock.match?(/^    mocha \(/)
    versions["minitest-mock"] = lock[/^    minitest-mock \(([^)]+)\)/, 1] if minitest_mock && lock.match?(/^    minitest-mock \(/)
    { lock: Digest::SHA256.hexdigest(lock), names:, versions:, mocha:, minitest_mock: }
  end

  def self.render(signature, conformance_path, root, lock)
    return [signature, { unresolved: "no gem constant conformance" }] unless File.file?(conformance_path)
    conformance = JSON.parse(File.binread(conformance_path))
    return [signature, conformance.transform_keys(&:to_sym)] if conformance["unresolved"]
    expected = JSON.parse(JSON.generate(plan(root, lock)))
    raise "Different gem constant plan" unless conformance.slice("lock", "names", "versions", "mocha", "minitest_mock") == expected
    constants = conformance.fetch("constants")
    versions = conformance.fetch("loaded")
    raise "Loaded gem version differs from the lock" unless versions.all? { |gem, version| expected.fetch("versions")[gem] == version }
    extension = signature + declare(signature, constants) + patches(conformance.fetch("patches"))
    [extension, { constants: constants.keys.sort, patches: conformance.fetch("patches"),
      probes: probe(extension, constants, conformance.fetch("patches")), certificate: certificate(constants) }]
  end

  def self.declare(signature, constants)
    declared = signature.scan(/^(?:module|class) (::[\w:]+)/).flatten
    kinds = signature.scan(/^(module|class) (::[\w:]+)/).to_h { [_2, _1] }
    decls = nil
    text = +""
    constants.sort_by { |name, _| [name.count(":"), name] }.each do |name, row|
      full = "::#{name}"
      # A constant another contract declares, such as Arel for Active
      # Record's order, takes the methods that contract leaves out.
      if declared.include?(full)
        decls ||= RBS::Parser.parse_signature(signature).last
        have = Pipeline::LibrarySurface.answered(decls, full)
        body = PortableApplication.untyped(row.fetch("instance"), have.fetch(:instance, [])) +
          Pipeline::LibrarySurface.private_untyped(row.fetch("private_instance", []), have.fetch(:instance, []) + row.fetch("instance")) +
          PortableApplication.untyped(row.fetch("singleton"), have.fetch(:singleton, []), "self.")
        text << "#{kinds.fetch(full, 'module')} #{full}\n#{body}end\n" unless body.empty?
        next
      end
      name.split("::")[0..-2].each_index do |index|
        outer_name = name.split("::")[0..index].join("::")
        outer = "::#{outer_name}"
        next if declared.include?(outer) || constants.key?(outer_name)
        text << "module #{outer}\nend\n"
        declared << outer
      end
      kind = row.fetch("kind") == "class" ? "class" : "module"
      body = PortableApplication.untyped(row.fetch("instance"), []) +
        Pipeline::LibrarySurface.private_untyped(row.fetch("private_instance", []), row.fetch("instance")) +
        PortableApplication.untyped(row.fetch("singleton"), [], "self.")
      text << "#{kind} #{full}\n#{body}end\n"
      declared << full
    end
    text
  end

  def self.patches(patches)
    text = +""
    patches.each do |name, row|
      body = PortableApplication.untyped(row.fetch("instance"), [])
      text << "class ::#{name}\n#{body}end\n" unless body.empty?
    end
    text
  end

  def self.probe(signature, constants, patches)
    ruby = ["class GemConstantProbe"]
    rbs = ["class ::GemConstantProbe"]
    expected = []
    sample = constants.find { |_, row| row.fetch("singleton").include?("use_cassette") } ||
      constants.find { |_, row| row.fetch("singleton").any? }
    if sample
      name, row = sample
      method = row.fetch("singleton").include?("use_cassette") ? "use_cassette" : row.fetch("singleton").min
      ruby << "  def known = #{name}.#{method}" << "  def unknown = #{name}.not_a_gem_method"
      rbs << "  def known: () -> untyped" << "  def unknown: () -> untyped"
      expected << [ruby.size, "Ruby::NoMethod"]
    end
    if patches.dig("Object", "instance")&.include?("stubs")
      ruby << "  def stubbed = Time.stubs" << "  def misspelled = Time.stbu"
      rbs << "  def stubbed: () -> untyped" << "  def misspelled: () -> untyped"
      expected << [ruby.size, "Ruby::NoMethod"]
    end
    return { accepted: 0, rejected: 0 } if expected.empty?
    diagnostics = Pipeline::Chain.measure({ "app/gem_constant_probe.rb" => (ruby << "end").join("\n") },
      signature + (rbs << "end\n").join("\n")).fetch(:diagnostics)
    raise "Unexpected gem constant diagnostics #{diagnostics}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: expected.size, rejected: expected.size }
  end

  def self.certificate(constants)
    rows = constants.sort.map do |name, row|
      "(\"#{name}\", #{row.fetch("instance").size}, #{row.fetch("singleton").size})"
    end
    <<~LEAN
      import GemConstant
      open Sigfactory.GemConstant
      example : checkCounts [#{rows.join(", ")}] = true := #{Contracts::Lean::DECIDED}
      example : refuses "use_cassete" ["use_cassette"] = true := by decide
    LEAN
  end
end

if $PROGRAM_NAME == __FILE__
  root = File.realpath(ARGV.fetch(0))
  puts JSON.pretty_generate(PortableGemConstants.plan(root, File.binread(File.join(root, "Gemfile.lock"))))
end
