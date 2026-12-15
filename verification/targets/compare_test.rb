# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require_relative "compare"
require_relative "run_folder"

class CompareTest < Minitest::Test
  STAY = RunFolder.error("app/models/parcel.rb", 3, "Type `(::String | nil)` does not have method `strip`")
  GONE = RunFolder.error("app/models/parcel.rb", 9, "Type `(::Integer | nil)` does not have method `zero?`")
  CAME = RunFolder.error("app/models/crate.rb", 2, "Type `(::Integer | nil)` does not have method `zero?`")
  WARNING = RunFolder.error("app/models/crate.rb", 5, "Cannot find the declaration of constant: `Stamp`", severity: "warning")

  def test_the_errors_of_the_last_stage_that_one_run_alone_has
    Dir.mktmpdir do |dir|
      first = RunFolder.write("#{dir}/first", last: [STAY, GONE, WARNING], earlier: [CAME], untyped: 40)
      second = RunFolder.write("#{dir}/second", last: [STAY, CAME], untyped: 37)
      assert_equal [
        "with_candidates 2 errors -> with_candidates 2 errors",
        "untyped calls 40 -> 37",
        "only in the first (1):",
        "  app/models/parcel.rb:9:4 Ruby::NoMethod Type `(::Integer | nil)` does not have method `zero?`",
        "only in the second (1):",
        "  app/models/crate.rb:2:4 Ruby::NoMethod Type `(::Integer | nil)` does not have method `zero?`"
      ], Compare.lines(first, second)
    end
  end

  # An error moved by one column is another error.
  def test_an_error_at_another_column_is_another_error
    Dir.mktmpdir do |dir|
      first = RunFolder.write("#{dir}/first", last: [STAY])
      second = RunFolder.write("#{dir}/second", last: [STAY.merge(column: 5)])
      lines = Compare.lines(first, second)
      assert_includes lines, "only in the first (1):"
      assert_includes lines, "only in the second (1):"
    end
  end

  def test_a_folder_with_no_stage_stops
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "portable.json"), JSON.generate({ summary: {} }))
      error = assert_raises(RuntimeError) { Compare.lines(dir, dir) }
      assert_match(/holds no stage with diagnostics/, error.message)
    end
  end
end
