# frozen_string_literal: true

# Turn the observation of Rack::Utils.status_code into a signature, and that
# signature back into a Lean certificate. `write` reads the observation alone;
# `certify` parses the written RBS again, so the certificate holds what the
# file says, not what `write` meant to say. Only strings and integers enter
# the Lean source.
require_relative "../contracts/contract"
require "digest"
require "json"
require "rbs"

module StatusCodeContract
  LOCK = File.expand_path("../../test/fixture/shop/Gemfile.lock", __dir__)
  # The names the observation must show to raise: the counterexample.
  WITNESSES = %w[nope not_a_status].freeze

  def self.locked_checksum(gem)
    name, version = gem.match(/\A(.+)-([^-]+)\z/).captures
    line = File.readlines(LOCK).find { _1.strip.start_with?("#{name} (#{version}) sha256=") }
    raise "No checksum for #{gem} in #{LOCK}" unless line

    line.strip.split("sha256=").last
  end

  def self.check_observation(observation)
    raise "Archive differs from the lock" unless observation.fetch("archive_sha256") == locked_checksum(observation.fetch("gem"))
    raise "Unexpected parameters" unless observation.fetch("parameters") == [%w[req status]]
    raise "Not a singleton method" unless observation.fetch("singleton")

    table = observation.fetch("table")
    raise "Duplicate status names" unless table.map(&:first).uniq.size == table.size
    raise "Codes are not Integers" unless (table + observation.fetch("obsolete")).all? { _1.last.is_a?(Integer) }
    WITNESSES.each do |name|
      seen = observation.fetch("symbols").find { _1.fetch("symbol") == name }
      raise "No counterexample #{name}" unless seen && seen.fetch("outcome") == "argument_error"
    end
    raise "An object without to_i was accepted" unless observation.fetch("without_to_i") == "no_method_error"
  end

  def self.rbs(observation)
    literals = observation.fetch("table").map { ":#{_1.first}" }
    <<~RBS
      module Rack
        module Utils
          def self.status_code: (::_ToI | #{literals.join(' | ')}) -> ::Integer
        end
      end
    RBS
  end

  # The argument union, read back from the RBS text: _ToI and Symbol literals only.
  def self.literals(text)
    decl = RBS::Parser.parse_signature(text).last.then { _1.one? ? _1.first : raise("Expected one declaration") }
    utils = decl.members.then { _1.one? ? _1.first : raise("Expected Rack::Utils") }
    raise "Expected Rack::Utils" unless "#{decl.name}::#{utils.name}" == "::Rack::Utils" || "#{decl.name}::#{utils.name}" == "Rack::Utils"

    method = utils.members.then { _1.one? ? _1.first : raise("Expected one method") }
    raise "Expected self.status_code" unless method.kind == :singleton && method.name == :status_code && method.overloads.one?

    type = method.overloads.first.method_type
    raise "Unexpected shape #{type}" unless type.type_params.empty? && type.block.nil? &&
                                            type.type.required_positionals.one? && type.type.optional_positionals.empty? &&
                                            type.type.rest_positionals.nil? && type.type.required_keywords.empty? &&
                                            type.type.optional_keywords.empty? && type.type.rest_keywords.nil? &&
                                            type.type.trailing_positionals.empty?
    raise "Return is not ::Integer" unless type.type.return_type.to_s == "::Integer"

    members = type.type.required_positionals.first.type
    raise "Argument is not a union" unless members.is_a?(RBS::Types::Union)

    interfaces, symbols = members.types.partition { _1.is_a?(RBS::Types::Interface) }
    raise "Expected ::_ToI once" unless interfaces.map(&:to_s) == ["::_ToI"]
    raise "Expected Symbol literals" unless symbols.all? { _1.is_a?(RBS::Types::Literal) && _1.literal.is_a?(Symbol) }

    symbols.map { _1.literal.to_s }
  end

  def self.lean_string(text)
    raise "Unexpected name #{text.inspect}" unless text.match?(/\A[a-z_]+\z/)

    "\"#{text}\""
  end

  def self.lean_int(value)
    raise "Expected an Integer" unless value.is_a?(Integer)

    value.negative? ? "(#{value})" : value.to_s
  end

  def self.table(rows) = "[#{rows.map { |name, code| "(#{lean_string(name)}, #{lean_int(code)})" }.join(', ')}]"

  def self.outcome(row)
    case row.fetch("outcome")
    when "value" then ".value #{lean_int(row.fetch('code'))}"
    when "deprecated" then ".deprecated #{lean_int(row.fetch('code'))}"
    when "argument_error" then ".argumentError"
    else raise "Unknown outcome"
    end
  end

  def self.certificate(observation, literals)
    observed = observation.fetch("symbols").map { "(.sym #{lean_string(_1.fetch('symbol'))}, #{outcome(_1)})" } +
               observation.fetch("convertible").map { "(.toI #{lean_int(_1.fetch('to_i'))}, #{outcome(_1)})" }
    <<~LEAN
      -- #{observation.fetch('gem')} #{observation.fetch('file')}:#{observation.fetch('line')}
      -- method sha256 #{observation.fetch('method_sha256')}
      import StatusCode
      open Sigfactory.StatusCode

      def table : Table := #{table(observation.fetch('table'))}
      def obsolete : Table := #{table(observation.fetch('obsolete'))}
      def literals : List String := [#{literals.map { lean_string(_1) }.join(', ')}]
      def observed : List (Arg × Outcome) := [#{observed.join(', ')}]

      theorem literals_are_keys : literals = table.map Prod.fst := #{Contracts::Lean::DECIDED}
      theorem typed : ∀ arg, Declared literals arg → ∃ n, run table obsolete arg = .value n :=
        sound (fun _ h => literals_are_keys ▸ h)
      theorem every_name : ∀ name ∈ table.map Prod.fst, Declared literals (.sym name) :=
        complete literals_are_keys
      theorem checked : observed.all (fun (arg, outcome) => run table obsolete arg == outcome) = true := #{Contracts::Lean::DECIDED}
      #{WITNESSES.map { "theorem raises_#{_1} : run table obsolete (.sym #{lean_string(_1)}) = .argumentError := #{Contracts::Lean::DECIDED}" }.join("\n")}
    LEAN
  end
end

if $PROGRAM_NAME == __FILE__
  command, dir = ARGV
  abort "Usage: status_code_contract.rb write|certify DIR" unless %w[write certify].include?(command) && dir

  observation_text = File.binread(File.join(dir, "observation.json"))
  observation = JSON.parse(observation_text)
  StatusCodeContract.check_observation(observation)
  rbs_path = File.join(dir, "status_code.rbs")
  evidence_path = File.join(dir, "evidence.json")
  case command
  when "write"
    text = StatusCodeContract.rbs(observation)
    File.write(rbs_path, text)
    File.write(evidence_path, JSON.pretty_generate(
      "observation_sha256" => Digest::SHA256.hexdigest(observation_text),
      "rbs_sha256" => Digest::SHA256.hexdigest(text),
      "method_sha256" => observation.fetch("method_sha256"),
      "literals" => observation.fetch("table").size,
      "left_out" => observation.fetch("obsolete").map(&:first),
    ) + "\n")
    puts "Wrote the signature of Rack::Utils.status_code with #{observation.fetch('table').size} Symbol literals."
  when "certify"
    evidence = JSON.parse(File.read(evidence_path))
    text = File.binread(rbs_path)
    abort "Stale observation" unless Digest::SHA256.hexdigest(observation_text) == evidence.fetch("observation_sha256")
    abort "Stale RBS" unless Digest::SHA256.hexdigest(text) == evidence.fetch("rbs_sha256")
    literals = StatusCodeContract.literals(text)
    File.write(File.join(dir, "StatusCodeCertificate.lean"), StatusCodeContract.certificate(observation, literals))
    puts "Prepared the status_code certificate: #{literals.size} literals, #{observation.fetch('symbols').size + observation.fetch('convertible').size} observed calls."
  end
end
