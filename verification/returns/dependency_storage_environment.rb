# frozen_string_literal: true

require "json"
require "rbs"
require_relative "dependency_storage"

module DependencyStorageEnvironment
  def self.read(directory, boot, signature)
    expected, report = assemble(boot, signature)
    stored = File.binread(File.join(directory, "sig/dependency_storage.rbs"))
    evidence = File.binread(File.join(directory, "sig/dependency_storage.json"))
    unless expected == stored && JSON.parse(JSON.generate(report)) == JSON.parse(evidence)
      raise "Dependency constructor signatures do not match their conformance"
    end
    [stored, report, evidence]
  end

  def self.assemble(boot, signature)
    seen = RBS::Environment.from_loader(RBS::EnvironmentLoader.new).class_decls.keys.map(&:to_s)
    seen.concat(RBS::Parser.parse_signature(signature).last.map { _1.name.to_s })
    owners = boot.fetch("owners")
    namespaces = []
    verified = []
    rejected = []
    boot.fetch("stored").each do |row|
      name = row.fetch("owner")
      path = name.split("::")
      lexical = path.each_index.map { path.take(_1 + 1).join("::") }
      reason = row["rejection"]
      reason ||= "existing declaration for #{name}" if seen.include?("::#{name}")
      reason ||= "nonpublic owner or namespace" unless lexical.all? { owners.dig(_1, "public") }
      reason ||= "nonmodule namespace" unless lexical[0...-1].all? { owners.dig(_1, "kind") == "module" }
      if reason
        rejected << row.merge("rejection" => reason)
        next
      end
      lexical[0...-1].each do |owner|
        full = "::#{owner}"
        next if seen.include?(full)
        namespaces << "module #{full}\nend"
        seen << full
      end
      verified << row
      seen << "::#{name}"
    end
    declarations = verified.map do |row|
      row["readers"] ? DependencyStorage.multi_signature(row) : Constructors.signature(row.transform_keys(&:to_sym))
    end
    text = (namespaces + declarations).join("\n")
    RBS::Parser.parse_signature(text)
    [text, { verified:, rejected: }]
  end
end

if $PROGRAM_NAME == __FILE__
  input, output = ARGV
  boot = JSON.parse(File.read(input))
  signature = File.read(File.join(output, "readers.rbs"))
  environment = JSON.parse(File.read(File.join(output, "evidence.json")))
  raise "Different runtime snapshot" unless environment.fetch("runtime_sha256") == Digest::SHA256.file(input).hexdigest
  raise "Different reader signatures" unless environment.fetch("rbs_sha256") == Digest::SHA256.hexdigest(signature)

  text, report = DependencyStorageEnvironment.assemble(boot, signature)
  File.write(File.join(output, "dependency_storage.rbs"), text)
  File.write(File.join(output, "dependency_storage.json"), JSON.pretty_generate(report))
  puts "#{report.fetch(:verified).size} dependency constructors emitted and #{report.fetch(:rejected).size} unresolved"
end
