# frozen_string_literal: true

# The contract writes nothing when its conformance saw other values than
# the ones its signatures say, and when no conformance ran.

require "minitest/autorun"
require "tmpdir"
require_relative "../../../contracts"

class DurationTest < Minitest::Test
  Duration = Contracts.all.find { _1.name == "duration" }.implementation

  # A page whose conformance output is this document, or none.
  def page(observations)
    folder = Dir.mktmpdir
    File.write(File.join(folder, "observations.json"), JSON.generate(observations)) if observations
    Contracts::Page.new(Duration, Contracts::Run.new(folder:, text: "class ::Parcel\nend\n", report: {}))
  ensure
    Minitest.after_run { FileUtils.remove_entry(folder) }
  end

  def test_no_conformance_leaves_the_signatures_as_they_are
    written, report = Duration.render(page(nil).run)
    assert_equal "class ::Parcel\nend\n", written
    assert_equal "no conformance ran", report[:unresolved]
  end

  def test_other_loaded_sources_leave_the_signatures_as_they_are
    written, report = Duration.render(page({ unresolved: "lib/active_support/duration.rb of activesupport-0.0.0 differs from the locked archive" }).run)
    assert_equal "class ::Parcel\nend\n", written
    assert_match(/differs from the locked archive/, report[:unresolved])
  end
end
