# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Steep 2.1.0 raises in its own code on a call on an untyped receiver that
# passes an anonymous `**` on: it logs the error as FATAL and types the
# code it raised on as untyped, with no calls in it. Project says which
# file it was and what Steep raised, and keeps the log quiet.
class SteepErrorsTest < Minitest::Test
  PATH = "lib/tea.rb"

  RUBY = <<~RUBY
    class Tea
      def pour(**, &)
        kettle.steep(cups: 1, **, &)
      end

      def kettle = nil
    end
  RUBY

  RBS = <<~RBS
    class Tea
      def pour: (**untyped) ?{ () -> void } -> void
      def kettle: () -> untyped
    end
  RBS

  RAISED = "Steep raised RuntimeError in Steep::TypeConstruction#type_hash"

  def with_tea
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "Steepfile"), "target :lib do\n  check \"lib\"\n  signature \"sig\"\nend\n")
      FileUtils.mkdir_p([File.join(dir, "lib"), File.join(dir, "sig")])
      File.write(File.join(dir, PATH), RUBY)
      File.write(File.join(dir, "sig/tea.rbs"), RBS)
      yield dir
    end
  end

  def test_steep_names_the_file_it_raised_on_and_logs_nothing
    with_tea do |dir|
      project = Sigfactory::Project.new(dir)
      found = nil
      out, err = capture_subprocess_io { found = project.diagnostics([PATH]) }
      assert_equal ["#{PATH}:3:17: [error] Steep stopped on this code, so it is not checked: UnexpectedError: (RuntimeError)"], found.map { _1.first.to_s }
      assert_equal({ PATH => RAISED }, project.failed)
      assert_equal ["", ""], [out, err]
    end
  end

  def test_a_file_steep_reads_again_without_the_error_is_no_longer_failed
    with_tea do |dir|
      project = Sigfactory::Project.new(dir)
      project.calls([PATH])
      assert_equal({ PATH => RAISED }, project.failed)
      File.write(File.join(dir, PATH), RUBY.sub("kettle.steep(cups: 1, **, &)", "kettle.steep(cups: 1)"))
      project.reread
      assert_equal %w[kettle steep], project.calls([PATH]).map(&:name).sort
      assert_empty project.failed
    end
  end

  def test_scarp_answers_for_the_file
    skip "scarp is not available" unless Sigfactory::ScarpProject.available?

    with_tea do |dir|
      project = Sigfactory::ScarpProject.new(dir)
      assert_equal %w[kettle steep], project.calls([PATH]).map(&:name).sort
      assert_empty project.failed
    end
  end
end
