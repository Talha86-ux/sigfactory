# frozen_string_literal: true

# Holds the certificate of the parameter contract to what it is for: Lean
# accepts the alias that the table gives, and refuses one that lost a class,
# also when the generator's own list lost the same class, and one that
# holds another class. Each case runs the writer and Lean on a made-up
# output folder, so it needs `lean` and no application.

require "minitest/autorun"
require "json"
require "open3"
require "rbconfig"
require "tmpdir"
require_relative "portable_parameters"

class ParameterCertificatesTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)
  STRONG = "lib/action_controller/metal/strong_parameters.rb"
  TABLE = PortableParameters::SCALARS
  ALIAS = (TABLE - %w[NilClass TrueClass FalseClass]).map { "::#{_1}" } + ["bool"]

  def self.model
    @model ||= begin
      build = Dir.mktmpdir
      Minitest.after_run { FileUtils.remove_entry(build) }
      output, status = Open3.capture2e("lean", "-o", File.join(build, "Parameters.olean"), File.join(ROOT, "lean/Parameters.lean"))
      raise "lean/Parameters.lean does not build:\n#{output}" unless status.success?
      build
    end
  end

  # Whether Lean accepts the certificate that the writer gives for a
  # report and an RBS file with these lists, with what Lean printed.
  def certified(table: TABLE, scalars: TABLE, names: ALIAS)
    Dir.mktmpdir do |output|
      report = { parameters: { sources: { STRONG => { table: table } }, scalars: scalars } }
      File.write(File.join(output, "portable.json"), JSON.generate(report))
      File.write(File.join(output, "parameters.rbs"), <<~RBS)
        module ::ActionController
          type scalar_parameter = #{names.join(" | ")}
          type parameter_value = scalar_parameter | ::ActionController::Parameters | ::Array[::Object] | nil
        end
        class ::ActionController::Parameters
          def []: (::String | ::Symbol) -> ::ActionController::parameter_value
          def expect: (::Symbol) -> ::ActionController::scalar_parameter
        end
      RBS
      written, status = Open3.capture2e(RbConfig.ruby, File.join(__dir__, "parameter_certificates.rb"), output)
      raise "the writer failed:\n#{written}" unless status.success?
      printed, status = Open3.capture2e({ "LEAN_PATH" => self.class.model }, "lean", File.join(output, "ParameterChecks.lean"))
      [status.success?, printed]
    end
  end

  def test_the_alias_that_the_table_gives_is_accepted
    assert_equal [true, ""], certified
  end

  # The generator writes the report's list and the alias from one constant,
  # so a class it drops is gone from both. The table is the source's.
  def test_a_class_taken_out_of_the_report_and_the_alias_is_refused
    accepted, printed = certified(scalars: TABLE - %w[Numeric], names: ALIAS - %w[::Numeric])
    refute accepted
    assert_includes printed, "is false"
  end

  def test_a_class_changed_in_the_alias_alone_is_refused
    refute certified(names: ALIAS.map { _1 == "::Numeric" ? "::Integer" : _1 }).first
  end

  def test_an_alias_wider_than_the_table_is_refused
    refute certified(names: ALIAS + ["::Object"]).first
  end

  # A lock whose own table dropped a class gives a narrower alias, and that
  # alias is the right one for it.
  def test_a_table_that_dropped_a_class_takes_the_alias_without_it
    assert certified(table: TABLE - %w[Numeric], scalars: TABLE - %w[Numeric], names: ALIAS - %w[::Numeric]).first
  end
end
