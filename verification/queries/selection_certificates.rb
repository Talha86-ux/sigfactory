# frozen_string_literal: true

# Reconstruct the transition table from emitted RBS. Keep the SQL
# observations and the independent Lean semantics as separate checks.
require "rbs"
require "json"

module SelectionCertificates
  STATES = { "Full" => "⟨true, false, false⟩", "Status" => "⟨false, true, false⟩",
             "Total" => "⟨false, false, true⟩", "Both" => "⟨false, true, true⟩" }.freeze
  COMMANDS = { %w[select status] => "(.add .status)", %w[select total] => "(.add .total)",
               %w[reselect status] => "(.replace .status)", %w[reselect total] => "(.replace .total)",
               %w[joins customer] => ".joinCustomer", %w[newest_first] => ".newest" }.freeze

  def self.render(text, rows)
    decls = RBS::Parser.parse_signature(text).last.to_h { [_1.name.to_s, _1.members] }
    lines = ["import Selection", "open Sigfactory.Selection"]
    raise unless rows.size == 24
    STATES.each do |name, start|
      query = decls.fetch("::Order::_Query#{name}")
      first = query.find { _1.name == :first! }
      raise unless first.overloads.one? && first.overloads.first.method_type.to_s == "() -> ::Order::_Row#{name}"
      seen = []
      (query - [first]).each do |member|
        member.overloads.each do |overload|
          fn = overload.method_type.type
          args = fn.required_positionals.map { _1.type.literal.to_s }
          command = [member.name.to_s, *args]
          seen << command
          op = COMMANDS.fetch(command)
          result = fn.return_type.to_s
          target = STATES.keys.find { result == "::ActiveRecord::Relation & ::Order::_Query#{_1}" }
          state = STATES.fetch(target)
          matches = rows.select { _1.fetch("state") == name.downcase && _1.fetch("op") == command }
          raise unless matches.one?
          after = matches.first.fetch("after")
          raise unless (after.fetch("columns") - %w[status total]).empty?
          columns = after.fetch("columns").map { ".#{_1}" }.join(", ")
          fields = decls.fetch("::Order::_Row#{target}").map { _1.name.to_s }
          checks = ["step #{start} #{op} = #{state}", "#{state} = (summarize [#{columns}] : State)"]
          %w[status total].each do |key|
            present = fields.include?(key)
            raise unless after.fetch("readers").fetch(key) == present
            checks << "reads #{state} .#{key} = #{present}"
          end
          lines << "theorem path_#{lines.size} : #{checks.join(' ∧ ')} := by decide"
        end
      end
      raise unless seen.tally == COMMANDS.keys.tally
    end
    lines.join("\n") + "\n"
  end
end

if $PROGRAM_NAME == __FILE__
  root = ARGV.fetch(0)
  trace = JSON.parse(File.read("#{root}/selection_trace.json"))
  File.write("#{root}/SelectChecks.lean", SelectionCertificates.render(File.read("#{root}/selections.rbs"), trace.fetch("rows")))
end
