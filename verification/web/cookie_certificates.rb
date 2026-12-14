# frozen_string_literal: true

# Writes the certificate of the cookie contract for one run: a Lean file that
# hands the checker of `Cookie.lean` the runtime observations from the
# conformance and the return types decoded from the written RBS. Lean decides
# whether the written RBS matches the observations; this file only decodes the
# two sides and compares nothing itself.
#
# The two sides come from two places on purpose. The observations come from
# running the locked gems in `cookie_conformance.rb`, and the return types come
# from `cookies.rbs` written by `portable_cookies.rb`.

require "json"
require "rbs"

module CookieCertificates
  def self.owner(declarations, path)
    name, *rest = path
    definitions = declarations.select do |node|
      node.respond_to?(:members) && node.name.to_s.delete_prefix("::") == name
    end
    members = definitions.flat_map(&:members)
    rest.empty? ? members : owner(members, rest)
  end

  def self.read_type(members, name)
    methods = members.grep(RBS::AST::Members::MethodDefinition).select { _1.name == name }
    return nil unless methods.one? && methods.first.overloads.one?
    methods.first.overloads.first.method_type.type.return_type.to_s
  end

  def self.kind(value)
    case value
    when NilClass then "Value.missing"
    when String then "Value.text"
    when Integer then "Value.number"
    when TrueClass, FalseClass then "Value.boolean"
    else "Value.object"
    end
  end

  # A Lean Option String literal: the names are Ruby class names and RBS types,
  # and one that would need an escape is not one this file can hand over as it is.
  def self.lean_option(value)
    return "none" if value.nil?
    raise "Not a plain name: #{value.inspect}" unless value.is_a?(String) && value.match?(/\A[ -~]*\z/) && !value.match?(/["\\]/)
    "(some \"#{value}\")"
  end

  def self.render(report, signature)
    declarations = RBS::Parser.parse_signature(signature).last
    request = owner(declarations, ["ActionDispatch", "Request"])
    jars = owner(declarations, ["ActionDispatch", "Cookies"])
    controller = owner(declarations, ["ActionController::Base"])
    chain = owner(jars, ["ChainedCookieJars"])

    observed = report.fetch("observation")
    wire, flag = observed.fetch("initial")
    raw, round_trip, signed, encrypted = observed.values_at("in_memory", "after_wire", "signed_false", "encrypted")
    invalid = observed.fetch("invalid").first
    jar_class, permanent_class, signed_class, encrypted_class, permanent_signed_class = Array(observed["jars"])

    [
      "theorem emitted_cookie_contract :",
      "    accepts",
      "      { wire := #{kind(wire)}, absent := #{kind(flag)}, raw := #{kind(raw)}, roundTrip := #{kind(round_trip)},",
      "        signed := #{kind(signed)}, encrypted := #{kind(encrypted)}, invalid := #{kind(invalid)},",
      "        jarClass := #{lean_option(jar_class)}, permanentClass := #{lean_option(permanent_class)},",
      "        signedClass := #{lean_option(signed_class)}, encryptedClass := #{lean_option(encrypted_class)},",
      "        permanentSignedClass := #{lean_option(permanent_signed_class)} }",
      "      { requestCookies := #{lean_option(read_type(request, :cookies))},",
      "        requestCookieJar := #{lean_option(read_type(request, :cookie_jar))},",
      "        controllerCookies := #{lean_option(read_type(controller, :cookies))},",
      "        cookieJarRead := #{lean_option(read_type(owner(jars, ["CookieJar"]), :[]))},",
      "        abstractJarRead := #{lean_option(read_type(owner(jars, ["AbstractCookieJar"]), :[]))},",
      "        permanent := #{lean_option(read_type(chain, :permanent))},",
      "        signed := #{lean_option(read_type(chain, :signed))},",
      "        encrypted := #{lean_option(read_type(chain, :encrypted))} } = true := by decide"
    ]
  end
end

if $PROGRAM_NAME == __FILE__
  output = ARGV.fetch(0)
  report = JSON.parse(File.read(File.join(output, "portable.json"))).fetch("cookies")
  lines = ["import Cookie", "open Sigfactory.Cookie"]
  lines.concat(CookieCertificates.render(report, File.read(File.join(output, "cookies.rbs")))) if report["observation"]
  File.write(File.join(output, "CookieChecks.lean"), lines.join("\n") + "\n")
end
