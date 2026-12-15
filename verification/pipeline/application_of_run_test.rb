# frozen_string_literal: true

require "minitest/autorun"
require "fileutils"
require "open3"
require "tmpdir"
require_relative "application_of_run"

class ApplicationOfRunTest < Minitest::Test
  SCRIPT = File.expand_path("application_of_run.rb", __dir__)

  def setup
    @dir = Dir.mktmpdir
    @shop = folder("shop", application: true)
    @app = folder("static", application: false)
    @booted = folder("booted", application: true)
    @gems = folder("gems", application: false)
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  def folder(name, application:)
    path = File.join(@dir, name)
    FileUtils.mkdir_p(File.join(path, "config"))
    File.write(File.join(path, "Gemfile"), "")
    File.write(File.join(path, "config", "application.rb"), "") if application
    path
  end

  def decide(app, target) = Pipeline::ApplicationOfRun.decide(app, @shop, target)

  def test_the_shop_run_boots_the_shop
    assert_equal [@shop, nil], decide(@shop, nil)
    assert_equal [@shop, nil], decide(@shop, "")
  end

  def test_a_named_copy_of_the_target_is_booted
    assert_equal [@booted, nil], decide(@app, File.join(@booted, "Gemfile"))
  end

  # The case a target run met: both variables named the same Gemfile, and
  # the conformance booted the shop. Only SIGFACTORY_TARGET_GEMFILE decides
  # the application, so the same file in SIGFACTORY_CONFORMANCE_GEMFILE
  # changes nothing.
  def test_the_target_is_booted_when_both_variables_name_it
    assert_equal [@booted, nil], decide(@app, File.join(@booted, "Gemfile"))
  end

  def test_a_target_run_with_no_copy_stops
    folder, reason = decide(@app, nil)
    assert_nil folder
    assert_match(/no copy of it is named: set SIGFACTORY_TARGET_GEMFILE/, reason)
  end

  def test_the_shop_named_as_the_target_of_another_application_stops
    folder, reason = decide(@app, File.join(@shop, "Gemfile"))
    assert_nil folder
    assert_match(/names the shop fixture's Gemfile, and the run checks/, reason)
  end

  def test_a_gemfile_with_no_application_beside_it_stops
    folder, reason = decide(@app, File.join(@gems, "Gemfile"))
    assert_nil folder
    assert_match(%r{holds no config/application.rb}, reason)
  end

  def test_the_command_prints_the_folder_or_stops
    out, err, status = Open3.capture3(RbConfig.ruby, SCRIPT, @app, @shop, File.join(@booted, "Gemfile"))
    assert status.success?, err
    assert_equal "#{@booted}\n", out
    out, err, status = Open3.capture3(RbConfig.ruby, SCRIPT, @app, @shop)
    refute status.success?
    assert_empty out
    assert_match(/SIGFACTORY_TARGET_GEMFILE/, err)
  end
end
