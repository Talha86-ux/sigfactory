# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require_relative "groups"
require_relative "run_folder"

class GroupsTest < Minitest::Test
  def test_errors_group_by_id_and_message_with_marks_largest_first
    nils = (1..4).map { RunFolder.error("app/models/parcel.rb", 10 - _1, "Type `(::String | nil)` does not have method `match?`") }
    other = RunFolder.error("app/models/crate.rb", 1, "Type `(::Integer | nil)` does not have method `zero?`")
    overload = RunFolder.error("app/models/crate.rb", 7, "Cannot find compatible overloading of method `where` of type `singleton(::Crate)`",
                               id: "Ruby::UnresolvedOverloading")
    Dir.mktmpdir do |dir|
      RunFolder.write(dir, last: [overload, *nils, other])
      assert_equal [
        "with_candidates: 6 errors in 2 groups",
        "5 Ruby::NoMethod Type `_` does not have method `_`",
        "  app/models/crate.rb:1:4",
        "  app/models/parcel.rb:6:4",
        "  app/models/parcel.rb:7:4",
        "1 Ruby::UnresolvedOverloading Cannot find compatible overloading of method `_` of type `_`",
        "  app/models/crate.rb:7:4"
      ], Groups.lines(dir)
    end
  end
end
