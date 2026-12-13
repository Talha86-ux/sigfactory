# frozen_string_literal: true

require "json"
require "rbs"

module CookieCertificates
  JARS = {
    "CookieJar" => "ActionDispatch::Cookies::CookieJar", "PermanentCookieJar" => "ActionDispatch::Cookies::PermanentCookieJar",
    "SignedKeyRotatingCookieJar" => "ActionDispatch::Cookies::SignedKeyRotatingCookieJar",
    "EncryptedKeyRotatingCookieJar" => "ActionDispatch::Cookies::EncryptedKeyRotatingCookieJar"
  }.freeze

  def self.owner(declarations, path)
    name, *rest = path
    definitions = declarations.select do |node|
      node.respond_to?(:members) && node.name.to_s.delete_prefix("::") == name
    end
    raise "Missing cookie declaration #{name}" if definitions.empty?
    members = definitions.flat_map(&:members)
    rest.empty? ? members : owner(members, rest)
  end

  def self.read_type(owner, name)
    methods = owner.grep(RBS::AST::Members::MethodDefinition).select { _1.name == name }
    raise "Missing or ambiguous #{name}" unless methods.one? && methods.first.overloads.one?
    methods.first.overloads.first.method_type.type.return_type.to_s
  end

  def self.kind(value)
    case value
    when NilClass then ".missing"
    when String then ".text"
    when Integer then ".number"
    when TrueClass, FalseClass then ".boolean"
    else ".object"
    end
  end

  def self.render(report, signature)
    declarations = RBS::Parser.parse_signature(signature).last
    request = owner(declarations, ["ActionDispatch", "Request"])
    jars = owner(declarations, ["ActionDispatch", "Cookies"])
    controller = owner(declarations, ["ActionController::Base"])
    unless read_type(request, :cookies) == "::Hash[::String, ::String?]" &&
        read_type(request, :cookie_jar) == "::#{JARS.fetch('CookieJar')}" &&
        read_type(controller, :cookies) == "::#{JARS.fetch('CookieJar')}"
      raise "Changed request cookie contract"
    end
    %w[CookieJar AbstractCookieJar].each do |name|
      raise "Changed mutable cookie contract" unless read_type(owner(jars, [name]), :[]) == "top"
    end
    chain = owner(jars, ["ChainedCookieJars"])
    { permanent: "PermanentCookieJar", signed: "SignedKeyRotatingCookieJar", encrypted: "EncryptedKeyRotatingCookieJar" }.each do |method, name|
      raise "Changed cookie chain contract" unless read_type(chain, method) == "::#{JARS.fetch(name)}"
    end

    observed = report.fetch("observation")
    expected_classes = %w[CookieJar PermanentCookieJar SignedKeyRotatingCookieJar EncryptedKeyRotatingCookieJar SignedKeyRotatingCookieJar].map { JARS.fetch(_1) }
    raise "Changed runtime jar classes" unless observed.fetch("jars") == expected_classes
    wire, flag = observed.fetch("initial")
    raw, round_trip, signed, encrypted = observed.values_at("in_memory", "after_wire", "signed_false", "encrypted")
    invalid = observed.fetch("invalid").first
    kinds = [wire, flag, raw, round_trip, signed, encrypted, invalid].map { "Value#{kind(_1)}" }
    ["theorem observed_cookie_kinds : (#{kinds.join(', ')}) =",
      "    (Value.text, Value.missing, Value.number, Value.text, Value.boolean, Value.object, Value.missing) := rfl",
      "theorem observed_cookie_contracts :",
      "    headerContract #{kinds[0]} && headerContract #{kinds[1]} && headerContract #{kinds[3]} &&",
      "      !headerContract #{kinds[2]} && jarContract #{kinds[4]} && jarContract #{kinds[5]} && jarContract #{kinds[6]} :=",
      "  replayed_values _ _ _ _ _ _ _ observed_cookie_kinds"]
  end
end

if $PROGRAM_NAME == __FILE__
  output = ARGV.fetch(0)
  report = JSON.parse(File.read(File.join(output, "portable.json"))).fetch("cookies")
  lines = ["import Cookie", "open Sigfactory.Cookie"]
  lines.concat(CookieCertificates.render(report, File.read(File.join(output, "cookies.rbs")))) if report["observation"]
  File.write(File.join(output, "CookieChecks.lean"), lines.join("\n") + "\n")
end
