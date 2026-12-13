# frozen_string_literal: true

require "json"

module ActionCertificates
  def self.ident(name)
    raise unless name.match?(/\A[a-zA-Z_]\w*[!?]?\z/)
    name.dump
  end

  def self.render(report)
    lines = ["import Action", "open Sigfactory.Action"]
    report.fetch("controllers").each do |controller|
      finder = controller.fetch("finder")
      bang = { "find_by!" => true, "find_by" => false }.fetch(finder.fetch("via"))
      mode = controller.fetch("mode")
      raise unless %w[only except all].include?(mode)
      names = controller.fetch("names").map { ident(_1) }
      filter = mode == "all" ? ".all" : "(.#{mode} [#{names.join(', ')}])"
      controller.fetch("entries").each do |entry|
        name = ident(entry.fetch("name"))
        owner = "::#{finder.fetch('owner')}"
        required = { owner => true, "#{owner}?" => false }.fetch(entry.fetch("type"))
        lines << "theorem action_#{lines.size} : applies #{name} #{filter} = #{entry.fetch('runs')} ∧ " \
                 "(applies #{name} #{filter} && #{bang}) = #{required} := by decide"
      end
    end
    lines.join("\n") + "\n"
  end
end

if $PROGRAM_NAME == __FILE__
  root = ARGV.fetch(0)
  report = JSON.parse(File.read("#{root}/portable.json"))
  File.write("#{root}/ActionChecks.lean", ActionCertificates.render(report.fetch("actions")))
end
