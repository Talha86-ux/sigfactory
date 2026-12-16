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

  APP = <<~RUBY
    folders = %w[app lib]
    target :app do
      signature "sig"
      ignore_signature "sig/sigfactory/_tests", "sig/old"
      library "json"
      configure_code_diagnostics(Steep::Diagnostic::Ruby.strict)
      check(*folders)
    end
  RUBY

  # The tests' target is the app's block again, at the end of the text, so
  # it reads what the app's target reads, and Steep keeps its signatures
  # from the app's target. No line of the text moves.
  def test_a_copy_of_a_target_checks_the_tests_with_more_signatures
    text = Sigfactory::Steepfile.with_copy(APP, "app", "sigfactory_tests", ignored: %w[app lib], checks: %w[test], signatures: %w[sig/sigfactory/_tests])
    text = Sigfactory::Steepfile.with_ignored_signatures(text, "app", %w[sig/sigfactory/_tests])
    assert_equal APP.lines.first(6), text.lines.first(6).map { _1.sub(' ignore_signature("sig/sigfactory/_tests");', "") }
    project = Steep::Project.new(steepfile_path: Pathname("/shop/Steepfile"))
    Steep::Project::DSL.parse(project, text)
    app, tests = project.targets
    assert_equal ["sigfactory_tests", true, false], [tests.name.to_s, tests.unreferenced, app.unreferenced]
    assert app.possible_source_file?(Pathname("lib/a.rb"))
    refute tests.possible_source_file?(Pathname("lib/a.rb"))
    assert tests.possible_source_file?(Pathname("test/a_test.rb"))
    refute app.possible_signature_file?(Pathname("sig/sigfactory/_tests/object.rbs"))
    assert tests.possible_signature_file?(Pathname("sig/sigfactory/_tests/object.rbs"))
    assert tests.possible_signature_file?(Pathname("sig/order.rbs"))
    refute tests.possible_signature_file?(Pathname("sig/old/order.rbs"))
    assert_equal [app.options.libraries, app.code_diagnostics_config], [tests.options.libraries, tests.code_diagnostics_config]
  end

  def test_no_copy_of_a_target_the_text_does_not_show
    looped = "%i[app lib].each do |name|\n  target(name) { check name.to_s }\nend\n"
    assert_same looped, Sigfactory::Steepfile.with_copy(looped, "app", "sigfactory_tests", ignored: [], checks: %w[test], signatures: [])
  end
end
