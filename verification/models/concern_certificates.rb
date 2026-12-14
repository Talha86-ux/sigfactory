# frozen_string_literal: true

# Reparse shared reader types independently of the RBS generator. The
# adapter maps observed Ruby types to a small, documented result domain.
require "json"
require "rbs"
require "digest"

module ConcernCertificates
  TAGS = { "nil" => 0, "::Integer" => 1, "::Customer::Id[::Integer]" => 2, "::String" => 3 }.freeze

  def self.tags(type)
    case type
    when RBS::Types::Optional then [0, *tags(type.type)]
    when RBS::Types::Union then type.types.flat_map { tags(_1) }
    else [TAGS.fetch(type.to_s)]
    end
  end

  def self.host_tag(attr)
    case attr.fetch("type")
    when "ActiveRecord::ConnectionAdapters::SQLite3Adapter::SQLite3Integer" then 1
    when "TypedId::Type"
      raise unless attr.fetch("key") == "Customer::Id"
      2
    when "ActiveRecord::Type::Text", "ActiveRecord::Enum::EnumType" then 3
    else raise "Unsupported host attribute"
    end
  end

  def self.verify_translation(declarations, trace)
    observed = trace.fetch("model_name_translation")
    unless observed == { "fallback" => "String", "translated" => "Array", "interpolated" => "String" }
      raise "Unexpected model name translation evidence"
    end
    expected = {
      "::Labelled::_Class" => { label_prefix: "top" },
      "::Labelled::_Name" => { human: "top" },
      "::Labelled::ClassMethods" => { label_prefix: "top" },
      "::Labelled" => { label: "::String" }
    }
    expected.each do |owner, methods|
      members = declarations.find { _1.name.to_s == owner }.members
      methods.each do |method, type|
        candidates = members.grep(RBS::AST::Members::MethodDefinition).select { _1.name == method }
        actual = candidates.flat_map { _1.overloads.map { |overload| overload.method_type.to_s } }
        raise "Changed localized result contract" unless actual == ["() -> #{type}"]
      end
    end
  end

  def self.render(text, trace)
    decls = RBS::Parser.parse_signature(text).last
    proofs = ["import Concerns", "open Sigfactory.Concerns"]
    rows = trace.fetch("concerns")
    expected = { "Labelled" => %w[id], "Order::Printable" => %w[note status] }
    raise unless rows.map { _1["name"] }.sort == expected.keys.sort
    verify_translation(decls, trace)
    # Tag 3 denotes a String and tag 4 denotes the observed Array.
    proofs << "theorem translation_invalidates_string_only : ¬ safe [some [3, 4]] [3] := by"
    proofs << "  intro covered"
    proofs << "  exact (by decide : check [some [3, 4]] [3] ≠ true) ((correct _ _).mpr covered)"
    rows.each do |row|
      name = row.fetch("name")
      hosts = row.fetch("hosts")
      raise if hosts.empty?
      decl = decls.find { _1.name.to_s == "::#{name}::_Record" }
      members = decl.members.reject { _1.name == :class }
      raise unless members.map { _1.name.to_s }.sort == expected.fetch(name)
      members.each do |member|
        key = member.name.to_s
        raise unless member.overloads.one?
        method = member.overloads.first.method_type
        raise unless method.to_s.start_with?("() -> ")
        allowed = tags(method.type.return_type).sort
        actual = hosts.map { [0, host_tag(_1.fetch("attributes").fetch(key))] }
        raise "Extra return type" unless allowed == actual.flatten.uniq.sort
        list = actual.map { "some #{_1.inspect}" }.join(", ")
        proofs << "theorem shared_#{key} : safe [#{list}] #{allowed.inspect} := (correct _ _).mp (by decide)"
      end
      next unless name == "Labelled"
      absent = hosts.reject { _1.fetch("attributes").key?("email") }
      raise unless absent.map { _1.fetch("name") }.sort == trace.fetch("rejected_email").sort
      # For this presence-only test even an unconstrained return set
      # cannot compensate for a missing method on another host.
      flags = hosts.map { _1.fetch("attributes").key?("email") ? "some []" : "none" }
      proofs << "theorem email_missing : ∀ allowed, ¬ safe [#{flags.join(', ')}] allowed := missing _ (by decide)"
    end
    proofs.join("\n") + "\n"
  end
end

if $PROGRAM_NAME == __FILE__
  root = ARGV.fetch(0)
  text = File.read("#{root}/concerns.rbs")
  raise unless Digest::SHA256.hexdigest(text) == JSON.parse(File.read("#{root}/concerns.json")).fetch("rbs_digest")
  trace = JSON.parse(File.read("#{root}/concern_trace.json"))
  File.write("#{root}/ShopConcern.lean", ConcernCertificates.render(text, trace))
end
