# frozen_string_literal: true

# Turn the observation of Rails' status lookup into signatures for
# ActionDispatch::Response.rack_status_code and ActionController::Head#head,
# and those signatures back into a Lean certificate. `certify` parses the
# written RBS again, as status_code_contract.rb does for Rack.
require_relative "../contracts/contract"
require "digest"
require "json"
require "rbs"
require_relative "status_code_contract"

module RailsStatusContract
  WITNESSES = %w[nope not_a_status].freeze
  # The one name Rails renames before Rack sees it, for rack 3.1 and later.
  ALIAS = "unprocessable_entity"
  TARGET = "unprocessable_content"

  def self.check_observation(observation)
    raise "Expected Rails to rename #{ALIAS}" unless observation.fetch("unprocessable_content") == TARGET
    raise "Expected rack 3.1 or later" unless Gem::Version.new(observation.fetch("rack").delete_prefix("rack-")) >= Gem::Version.new("3.1")

    names = observation.fetch("table").map(&:first)
    raise "Duplicate status names" unless names.uniq.size == names.size
    raise "#{TARGET} is not in the table" unless names.include?(TARGET)
    raise "#{ALIAS} is in the table" if names.include?(ALIAS)

    WITNESSES.each do |name|
      seen = observation.fetch("symbols").find { _1.fetch("symbol") == name }
      raise "No counterexample #{name}" unless seen && %w[rack_status_code head].all? { seen.fetch(_1).fetch("outcome") == "argument_error" }
    end
  end

  def self.union(observation) = "::_ToI | :#{ALIAS} | #{observation.fetch('table').map { ":#{_1.first}" }.join(' | ')}"

  def self.rbs(observation)
    <<~RBS
      module ActionDispatch
        class Response
          def self.rack_status_code: (#{union(observation)}) -> ::Integer
        end
      end

      module ActionController
        module Head
          def head: (#{union(observation)} status, ?untyped options) -> true
        end
      end
    RBS
  end

  # Each method's Symbol literals, read back from the RBS text, with the
  # shape the observation supports checked around them.
  def self.literals(text)
    found = {}
    RBS::Parser.parse_signature(text).last.each do |outer|
      outer.members.each do |decl|
        decl.members.each do |member|
          key = "#{outer.name.to_s.delete_prefix('::')}::#{decl.name}#{member.kind == :singleton ? '.' : '#'}#{member.name}"
          raise "Duplicate #{key}" if found.key?(key) || !member.overloads.one?

          found[key] = member.overloads.first.method_type
        end
      end
    end
    expected = {
      "ActionDispatch::Response.rack_status_code" => [[], "::Integer"],
      "ActionController::Head#head" => [["untyped"], "true"],
    }
    raise "Expected #{expected.keys}, got #{found.keys}" unless found.keys.sort == expected.keys.sort

    found.to_h do |key, type|
      optional, result = expected.fetch(key)
      fn = type.type
      raise "Unexpected shape of #{key}: #{type}" unless type.type_params.empty? && type.block.nil? &&
                                                       fn.required_positionals.one? && fn.optional_positionals.map { _1.type.to_s } == optional &&
                                                       fn.rest_positionals.nil? && fn.required_keywords.empty? && fn.optional_keywords.empty? &&
                                                       fn.rest_keywords.nil? && fn.trailing_positionals.empty? && fn.return_type.to_s == result

      members = fn.required_positionals.first.type
      raise "#{key} takes no union" unless members.is_a?(RBS::Types::Union)

      interfaces, symbols = members.types.partition { _1.is_a?(RBS::Types::Interface) }
      raise "#{key}: expected ::_ToI once" unless interfaces.map(&:to_s) == ["::_ToI"]
      raise "#{key}: expected Symbol literals" unless symbols.all? { _1.is_a?(RBS::Types::Literal) && _1.literal.is_a?(Symbol) }

      [key, symbols.map { _1.literal.to_s }]
    end
  end

  def self.argument(row)
    return "(.sym #{StatusCodeContract.lean_string(row.fetch('symbol'))})" if row.key?("symbol")

    row.fetch("argument") == "nil" ? ".nil" : "(.toI #{StatusCodeContract.lean_int(row.fetch('to_i'))})"
  end

  def self.certificate(observation, literals)
    rows = observation.fetch("symbols") + observation.fetch("convertible")
    observed = lambda do |field|
      rows.map { "(#{argument(_1)}, #{StatusCodeContract.outcome(_1.fetch(field))})" }.join(", ")
    end
    lists = literals.to_h { |key, names| [key, "[#{names.map { StatusCodeContract.lean_string(_1) }.join(', ')}]"] }
    <<~LEAN
      -- #{observation.fetch('gem')} with #{observation.fetch('rack')}
      -- rack_status_code #{observation.dig('rack_status_code', 'file')}:#{observation.dig('rack_status_code', 'line')} sha256 #{observation.dig('rack_status_code', 'method_sha256')}
      -- head #{observation.dig('head', 'file')}:#{observation.dig('head', 'line')} sha256 #{observation.dig('head', 'method_sha256')}
      import StatusCode
      open Sigfactory.StatusCode

      def table : Table := #{StatusCodeContract.table(observation.fetch('table'))}
      def obsolete : Table := #{StatusCodeContract.table(observation.fetch('obsolete'))}
      def statusLiterals : List String := #{lists.fetch('ActionDispatch::Response.rack_status_code')}
      def headLiterals : List String := #{lists.fetch('ActionController::Head#head')}
      def keys : List String := table.map Prod.fst
      def observedStatus : List (Arg × Outcome) := [#{observed.call('rack_status_code')}]
      def observedHead : List (Arg × Outcome) := [#{observed.call('head')}]

      theorem status_literals : statusLiterals = #{StatusCodeContract.lean_string(ALIAS)} :: keys := #{Contracts::Lean::DECIDED}
      theorem head_literals : headLiterals = statusLiterals := #{Contracts::Lean::DECIDED}
      theorem covered : ∀ name ∈ keys, name ∈ table.map Prod.fst := fun _ h => h
      theorem target : #{StatusCodeContract.lean_string(TARGET)} ∈ keys := #{Contracts::Lean::DECIDED}
      theorem ok : "ok" ∈ keys := #{Contracts::Lean::DECIDED}
      theorem status_typed : ∀ arg, Declared statusLiterals arg → ∃ n, railsRun table obsolete arg = .value n := by
        rw [status_literals]; exact rails_sound covered target
      theorem head_typed : ∀ arg, Declared headLiterals arg → ∃ n, headRun table obsolete arg = .value n := by
        rw [head_literals, status_literals]; exact head_sound covered target ok
      theorem status_conformanceed : observedStatus.all (fun (arg, outcome) => railsRun table obsolete arg == outcome) = true := #{Contracts::Lean::DECIDED}
      theorem head_conformanceed : observedHead.all (fun (arg, outcome) => headRun table obsolete arg == outcome) = true := #{Contracts::Lean::DECIDED}
      #{WITNESSES.map { "theorem head_raises_#{_1} : headRun table obsolete (.sym #{StatusCodeContract.lean_string(_1)}) = .argumentError := #{Contracts::Lean::DECIDED}" }.join("\n")}
    LEAN
  end
end

if $PROGRAM_NAME == __FILE__
  command, dir = ARGV
  abort "Usage: rails_status_contract.rb write|certify DIR" unless %w[write certify].include?(command) && dir

  observation_text = File.binread(File.join(dir, "observation.json"))
  observation = JSON.parse(observation_text)
  RailsStatusContract.check_observation(observation)
  rbs_path = File.join(dir, "rails_status.rbs")
  evidence_path = File.join(dir, "evidence.json")
  case command
  when "write"
    text = RailsStatusContract.rbs(observation)
    File.write(rbs_path, text)
    File.write(evidence_path, JSON.pretty_generate(
      "observation_sha256" => Digest::SHA256.hexdigest(observation_text),
      "rbs_sha256" => Digest::SHA256.hexdigest(text),
      "rack_status_code_sha256" => observation.dig("rack_status_code", "method_sha256"),
      "head_sha256" => observation.dig("head", "method_sha256"),
    ) + "\n")
    puts "Wrote the signatures of rack_status_code and head with #{observation.fetch('table').size + 1} Symbol literals."
  when "certify"
    evidence = JSON.parse(File.read(evidence_path))
    text = File.binread(rbs_path)
    abort "Stale observation" unless Digest::SHA256.hexdigest(observation_text) == evidence.fetch("observation_sha256")
    abort "Stale RBS" unless Digest::SHA256.hexdigest(text) == evidence.fetch("rbs_sha256")
    literals = RailsStatusContract.literals(text)
    File.write(File.join(dir, "RailsStatusCertificate.lean"), RailsStatusContract.certificate(observation, literals))
    puts "Prepared the Rails status certificate: #{observation.fetch('symbols').size + observation.fetch('convertible').size} observed calls each through rack_status_code and head."
  end
end
