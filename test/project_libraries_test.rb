# frozen_string_literal: true

require "test_helper"

# A project that reads standard libraries its Steepfile does not name: the
# booted app says which ones it can call, and the Steepfile is written
# before the app is read.
class ProjectLibrariesTest < Minitest::Test
  RUBY = <<~RUBY
    JSON.parse("{}")
    Dir.mktmpdir
    JSON.prase("{}")
  RUBY

  def project(dir, steepfile)
    Probe.write(dir, "Steepfile", steepfile)
    Probe.write(dir, "lib/reader.rb", RUBY)
    Sigfactory::Project.open(dir)
  end

  def lines(project) = project.diagnostics.map { |diagnostic, _| "#{diagnostic.line}: #{diagnostic.message}" }

  def test_the_checker_reads_the_libraries_named_beside_the_steepfiles_own
    Dir.mktmpdir do |dir|
      project = project(dir, "target :lib do\n  check \"lib\"\nend\n")
      assert_equal ["1: Cannot find the declaration of constant: `JSON`", "2: Type `singleton(::Dir)` does not have method `mktmpdir`", "3: Cannot find the declaration of constant: `JSON`"],
                   lines(project)

      project.reading(%w[json tmpdir])
      assert_equal %w[json tmpdir], project.added_libraries
      assert_equal ["3: Type `singleton(::JSON)` does not have method `prase`"], lines(project)
      assert_equal "target :lib do\n  check \"lib\"\nend\n", File.read(File.join(dir, "Steepfile"))

      # Each call starts from the Steepfile as it is written.
      project.reading(%w[tmpdir])
      assert_equal %w[tmpdir], project.added_libraries
      assert_equal ["1: Cannot find the declaration of constant: `JSON`", "3: Cannot find the declaration of constant: `JSON`"], lines(project)
    end
  end

  # Named twice, a library would be a line the Steepfile's reader has to
  # take care of, and the facts would be read again for nothing.
  def test_a_library_the_steepfile_names_is_not_named_again
    Dir.mktmpdir do |dir|
      project = project(dir, "target :lib do\n  library \"json\"\n  check \"lib\"\nend\n")
      assert_equal %w[json], project.read_libraries(%w[date json tmpdir])
      project.reading(%w[json tmpdir])
      assert_equal %w[tmpdir], project.added_libraries
      assert_equal %w[json tmpdir], project.read_libraries(%w[date json tmpdir])
      assert_equal ["3: Type `singleton(::JSON)` does not have method `prase`"], lines(project)
    end
  end

  def test_the_declarations_hold_what_the_libraries_declare
    Dir.mktmpdir do |dir|
      project = project(dir, "target :lib do\n  signature \"sig\"\n  check \"lib\"\nend\n")
      declared = -> { Sigfactory::Declarations.read(dir, project.libraries("sig/sigfactory/x.rbs")) }
      refute declared.call.declared?("JSON")
      project.reading(%w[json])
      assert declared.call.declared?("JSON")
    end
  end

  # The collection's lock names the standard libraries of the bundle, some
  # by signatures of its own, as it does logger: the same library from the
  # lock and from RBS is declared twice, and nothing loads.
  def test_a_target_that_uses_a_collection_gets_none
    Dir.mktmpdir do |dir|
      Shop::Collection.name_in(Shop.copy(dir))
      project = Sigfactory::Project.open(dir)
      project.reading(%w[json logger tmpdir])
      assert_equal [], project.added_libraries
    end
  end

  # The shop itself has no collection, so its one target gets each.
  def test_a_target_that_uses_no_collection_gets_each
    project = Sigfactory::Project.open(Shop::DIR)
    project.reading(%w[json logger tmpdir])
    assert_equal %w[json logger tmpdir], project.added_libraries
  end

  # What the lock names is read, whoever wrote the signatures.
  def test_a_library_a_collection_locks_is_read
    Shop::Collection.require!(self)
    Dir.mktmpdir do |dir|
      Shop::Collection.name_in(Shop.copy(dir))
      assert_equal %w[json logger], Sigfactory::Project.open(dir).read_libraries(%w[json logger zlib])
    end
  end
end
