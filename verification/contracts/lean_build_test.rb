# frozen_string_literal: true

# Holds the build of Lean models to its promises on made-up models: a
# second ask builds nothing, a model two lists share is built once, a
# changed byte in a model or in one before it builds again, an import the list does not name fails, and the
# kept folder is never inside the checkout.

require "minitest/autorun"
require "tmpdir"
require_relative "lean_build"

class LeanBuildTest < Minitest::Test
  def setup
    skip "lean is not on the PATH" unless system("lean", "--version", out: File::NULL, err: File::NULL)
    @kept = Dir.mktmpdir
    @models = Dir.mktmpdir
    @was = ENV.fetch(Contracts::LeanBuild::KEPT, nil)
    ENV[Contracts::LeanBuild::KEPT] = @kept
    Contracts::LeanBuild.reset!
    write("Base.lean", "def base : Nat := 1\n")
    write("Top.lean", "import Base\ndef top : Nat := base + 1\n")
  end

  def teardown
    return unless @kept
    ENV[Contracts::LeanBuild::KEPT] = @was
    Contracts::LeanBuild.reset!
    FileUtils.remove_entry(@kept)
    FileUtils.remove_entry(@models)
  end

  def write(name, text) = File.write(File.join(@models, name), text).then { File.join(@models, name) }

  def list = [File.join(@models, "Base.lean"), File.join(@models, "Top.lean")]

  def test_a_second_ask_builds_nothing
    path = Contracts::LeanBuild.models(list)
    folders = path.split(File::PATH_SEPARATOR)
    assert_equal 2, folders.size
    folders.each { assert_equal @kept, File.dirname(_1) }
    top = File.join(folders.last, "Top.olean")
    assert File.file?(top)
    before = File.mtime(top)
    sleep 0.01
    assert_equal path, Contracts::LeanBuild.models(list)
    assert_equal before, File.mtime(top)
    assert_equal folders.map { File.basename(_1) }.sort, Dir.children(@kept).sort
  end

  def test_a_model_another_list_names_first_is_built_once
    base = Contracts::LeanBuild.models([File.join(@models, "Base.lean")])
    assert_equal base, Contracts::LeanBuild.models(list).split(File::PATH_SEPARATOR).first
    assert_equal 2, Dir.children(@kept).size
  end

  def test_a_changed_byte_builds_again
    first = Contracts::LeanBuild.models(list)
    write("Base.lean", "def base : Nat := 2\n")
    second = Contracts::LeanBuild.models(list)
    refute_equal first.split(File::PATH_SEPARATOR).last, second.split(File::PATH_SEPARATOR).last
    assert File.file?(File.join(second.split(File::PATH_SEPARATOR).last, "Top.olean"))
    write("Top.lean", "import Base\ndef top : Nat := base + 3\n")
    third = Contracts::LeanBuild.models(list)
    assert_equal second.split(File::PATH_SEPARATOR).first, third.split(File::PATH_SEPARATOR).first
    refute_includes [first, second].map { _1.split(File::PATH_SEPARATOR).last }, third.split(File::PATH_SEPARATOR).last
  end

def test_a_model_gets_the_shared_files_it_imports_ahead
  contract = Contracts.all.find { _1.name == "routes" }
  assert_equal [File.join(Contracts::SHARED, "Names.lean"), contract.model], Contracts.models(contract)
  assert_equal "Names", File.read(contract.model)[/^import (\w+)/, 1]
end

  def test_an_import_the_list_does_not_name_fails
    error = assert_raises(Contracts::LeanBuild::Failed) { Contracts::LeanBuild.models([File.join(@models, "Top.lean")]) }
    assert_match(/Top\.lean does not build/, error.message)
    assert_empty Dir.children(@kept)
  end

  def test_a_model_that_lean_refuses_fails
    bad = write("Bad.lean", "theorem wrong : 1 = 2 := by decide\n")
    assert_raises(Contracts::LeanBuild::Failed) { Contracts::LeanBuild.models([bad]) }
  end

  def test_the_kept_folder_is_outside_the_checkout
    ENV[Contracts::LeanBuild::KEPT] = File.join(Contracts::LeanBuild::CHECKOUT, "tmp", "lean")
    Contracts::LeanBuild.reset!
    error = assert_raises(ArgumentError) { Contracts::LeanBuild.models(list) }
    assert_match(/inside the checkout/, error.message)
  end

  def test_with_no_kept_folder_a_temporary_one_serves
    ENV.delete(Contracts::LeanBuild::KEPT)
    Contracts::LeanBuild.reset!
    built = Contracts::LeanBuild.models(list).split(File::PATH_SEPARATOR).last
    refute built.start_with?(@kept)
    refute built.start_with?(Contracts::LeanBuild::CHECKOUT)
    assert File.file?(File.join(built, "Top.olean"))
  end
end
