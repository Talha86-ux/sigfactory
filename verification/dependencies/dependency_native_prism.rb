# frozen_string_literal: true

require "digest"
require "json"
require_relative "dependency_prism_nodes"

# Check the locked parser's C entry points and the Ruby methods on its result.
module DependencyNativePrism
  SOURCES = {
    "ext/prism/extension.c" => "af733e9b7d389c84faaf8759ef29a3ca7b599bc3f6b271a6f04455c094e6dc2f",
    "lib/prism/parse_result.rb" => "6666f8fcded1f80ff7d1d37985c019f01fe6fde6da5f1cbd1b7be5d2d59500ad"
  }.freeze
  ENTRY_POINTS = %i[parse parse_success? parse_failure?].freeze
  FLAGS = %w[valid_tree recovered_tree success_and_failure options invalid_input missing_input].freeze

  def self.scan(archive)
    sources = {}
    binaries = {}
    node_sources = {}
    Inventory.sources(archive) do |path, entry|
      if SOURCES.key?(path)
        sources[path] = Digest::SHA256.hexdigest(entry.read)
      elsif DependencyPrismNodes::SOURCES.key?(path)
        node_sources[path] = entry.read
      elsif path.match?(%r{\Alib/prism/\d+\.\d+/prism\.(?:so|bundle)\z})
        binaries[path] = Digest::SHA256.hexdigest(entry.read)
      end
    end
    { sources:, binaries:, nodes: DependencyPrismNodes.scan(node_sources) } if sources == SOURCES && binaries.any?
  end

  def self.observe(plan)
    root = Gem.loaded_specs.fetch("prism").full_gem_path + "/"
    binaries = plan.fetch("binaries")
    loaded = $LOADED_FEATURES.select { _1.start_with?(root) && binaries.key?(_1.delete_prefix(root)) }
    return { unresolved: "no unique archived Prism binary loaded" } unless loaded.one?
    path = loaded.first.delete_prefix(root)
    digest = Digest::SHA256.file(loaded.first).hexdigest
    return { unresolved: "loaded Prism binary differs from archive" } unless digest == binaries.fetch(path)
    ruby_path = root + "lib/prism/parse_result.rb"
    ruby_shape = [[Prism::Result, :success?, 976], [Prism::Result, :failure?, 984], [Prism::ParseResult, :value, 1030]].all? do |owner, name, line|
      method = owner.public_instance_method(name)
      method.owner == owner && method.parameters.empty? && method.source_location == [ruby_path, line]
    end
    entry_shape = ENTRY_POINTS.all? do |name|
      method = Prism.public_method(name)
      method.owner == Prism.singleton_class && method.source_location.nil? && method.arity == -1
    end
    unless ruby_shape && entry_shape && Prism::ParseResult.superclass == Prism::Result &&
        Digest::SHA256.file(ruby_path).hexdigest == SOURCES.fetch("lib/prism/parse_result.rb")
      return { unresolved: "Prism parser dispatch differs from archive" }
    end
    result = { binary: path, sha256: digest, flags: conformance }
    result[:nodes] = DependencyPrismNodes.observe(root, plan.fetch("nodes")) if plan["nodes"]
    result
  end

  def self.conformance
    source = "amount = 1"
    invalid = "def"
    result = Prism.parse(source, filepath: "sample.rb", line: 7)
    recovered = Prism.parse(invalid)
    evidence = {
      valid_tree: result.instance_of?(Prism::ParseResult) && result.value.instance_of?(Prism::ProgramNode),
      recovered_tree: recovered.instance_of?(Prism::ParseResult) && recovered.value.instance_of?(Prism::ProgramNode),
      success_and_failure: [result.success?, result.failure?, recovered.success?, recovered.failure?,
        Prism.parse_success?(source), Prism.parse_failure?(source), Prism.parse_success?(invalid), Prism.parse_failure?(invalid)] ==
        [true, false, false, true, true, false, false, true],
      options: result.value.location.start_line == 7 && Prism.parse_success?(source, filepath: "sample.rb", line: 7) &&
        Prism.parse_failure?(invalid, filepath: "sample.rb", line: 7),
      invalid_input: rejects?(TypeError) { Prism.parse(42) },
      missing_input: rejects?(ArgumentError) { Prism.parse }
    }
    raise "Unexpected Prism parser results" unless evidence.values.all?
    evidence
  end

  def self.rejects?(error)
    yield
    false
  rescue error
    true
  end

  def self.render(selected, boot)
    observed = boot["native_prism"]
    return "" unless observed && !observed["unresolved"]
    prism = selected.fetch("gems").find { _1.fetch("name") == "prism" }.fetch("native_prism")
    unless prism.fetch("sources") == SOURCES && prism.fetch("binaries").fetch(observed.fetch("binary")) == observed.fetch("sha256") &&
        observed.fetch("flags") == FLAGS.to_h { [_1, true] }
      raise "Changed native Prism evidence"
    end
    args = "(::String, ?filepath: ::String?, ?line: ::Integer?)"
    <<~RBS
      module ::Prism
        def self.parse: #{args} -> ::Prism::ParseResult
        def self.parse_success?: #{args} -> bool
        def self.parse_failure?: #{args} -> bool
      end
      class ::Prism::Result
        def success?: () -> bool
        def failure?: () -> bool
      end
      class ::Prism::ParseResult < ::Prism::Result
        def value: () -> ::Prism::ProgramNode
      end
      class ::Prism::ProgramNode
      end
    RBS
  end

  def self.read(directory, selected, boot)
    expected = render(selected, boot)
    path = File.join(directory, "sig/native_prism.rbs")
    text = File.file?(path) ? File.binread(path) : ""
    raise "Changed native Prism signatures" unless text == expected
    text
  end
end

if $PROGRAM_NAME == __FILE__
  output = ARGV.fetch(0)
  selected = JSON.parse(File.binread(File.join(output, "source.json")))
  boot = JSON.parse(File.binread(File.join(output, "runtime.json")))
  File.write(File.join(output, "sig/native_prism.rbs"), DependencyNativePrism.render(selected, boot))
  nodes, = DependencyPrismNodes.render(output, selected, boot)
  File.write(File.join(output, "sig/prism_nodes.rbs"), nodes)
end
