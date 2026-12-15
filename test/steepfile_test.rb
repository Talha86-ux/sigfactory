# frozen_string_literal: true

require "test_helper"
require "sigfactory/steepfile"

# A Steepfile's text with more libraries named: each `library` call lands
# where Steep reads it for the target meant, and no line moves.
class SteepfileTest < Minitest::Test
  TWO = <<~RUBY
    # The shop's targets.
    target :app do # the app
      signature "sig"
      library "date"
      check "app"
    end

    target "test" do |unused|
      check "test"
    end
  RUBY

  def test_a_target_that_sets_its_own_libraries_gets_the_call_in_its_block
    text = Sigfactory::Steepfile.with_libraries(TWO, [], { "app" => %w[json tmpdir] })
    assert_equal TWO.sub("do # the app", 'do library("json", "tmpdir"); # the app'), text
  end

  def test_the_targets_that_set_none_read_the_call_at_the_top_level
    text = Sigfactory::Steepfile.with_libraries(TWO, %w[json], {})
    assert_equal "#{TWO}\nlibrary(\"json\")\n", text
  end

  def test_a_block_with_a_parameter_gets_the_call_after_it
    text = Sigfactory::Steepfile.with_libraries(TWO, [], { "test" => %w[minitest] })
    assert_equal TWO.sub("do |unused|", 'do |unused| library("minitest");'), text
  end

  def test_nothing_to_name_leaves_the_text_as_it_is
    assert_same TWO, Sigfactory::Steepfile.with_libraries(TWO, [], { "app" => [] })
  end

  # A guess at which block makes the target could put the libraries in a
  # target that reads a collection.
  def test_a_target_the_text_does_not_show_under_its_name_gets_none
    looped = "%i[app lib].each do |name|\n  target(name) { check name.to_s }\nend\n"
    assert_equal looped, Sigfactory::Steepfile.with_libraries(looped, [], { "app" => %w[json] })
  end

  # Each target the text shows reads a marked call with its nil, and the
  # lines stay where they were.
  def test_every_target_the_text_shows_gets_the_switch
    text = Sigfactory::Steepfile.with_implicit_nil(TWO)
    assert_equal TWO.sub("do # the app", "do implicitly_returns_nil!; # the app").sub("|unused|", "|unused| implicitly_returns_nil!;"), text
    assert_equal TWO.lines.size, text.lines.size
    looped = "%i[app lib].each do |name|\n  target(name) { check name.to_s }\nend\n"
    assert_equal looped, Sigfactory::Steepfile.with_implicit_nil(looped)
  end

  def test_text_before_a_block_that_is_not_ascii_moves_nothing
    text = "# 店\ntarget(:app) { check \"app\" }\n"
    assert_equal "# 店\ntarget(:app) { library(\"json\"); check \"app\" }\n", Sigfactory::Steepfile.with_libraries(text, [], { "app" => %w[json] })
  end
end
