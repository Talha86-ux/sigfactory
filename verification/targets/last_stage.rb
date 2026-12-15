# frozen_string_literal: true

# The last stage of a run of application/portable_check.sh, read from the
# portable.json of its output folder. pipeline/chain.rb writes each stage that
# type checks the files as a hash with its diagnostics, in the order the
# stages run, so the last such hash in the file is the last stage. Reading
# it by its place, and not by a name, keeps compare.rb and groups.rb right
# when a stage is added after it.

require "json"

module LastStage
  # One diagnostic, as the stage writes it.
  Diagnostic = Data.define(:path, :line, :column, :id, :message) do
    def place = "#{path}:#{line}:#{column}"
    def order = [path.to_s, line.to_i, column.to_i, id.to_s, message.to_s]
  end

  # The stage's name, its errors, its count of untyped calls (nil when
  # the stage does not hold one), and its count of errors with each
  # diagnostic once, as the stage counts them (`distinct`).
  Stage = Data.define(:name, :errors, :untyped, :distinct_errors)

  def self.read(folder)
    file = File.join(folder, "portable.json")
    report = JSON.parse(File.read(file))
    name, stage = report.select { |_, value| value.is_a?(Hash) && value["diagnostics"].is_a?(Array) }.to_a.last
    raise "#{file} holds no stage with diagnostics" unless stage
    errors = stage.fetch("diagnostics").select { _1["severity"] == "error" }.map do |row|
      Diagnostic.new(*row.values_at("path", "line", "column", "id", "message"))
    end
    Stage.new(name:, errors:, untyped: stage["distinct_untyped"], distinct_errors: stage.fetch("distinct", {}).fetch("error", 0))
  end
end
