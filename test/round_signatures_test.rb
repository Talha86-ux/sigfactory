# frozen_string_literal: true

require "test_helper"

# Between rounds only the generated signatures change. Check the types
# in a caller whose own source and declaration stay the same.
class RoundSignaturesTest < Minitest::Test
  class Reader < Sigfactory::Project
    def reads = @reads ||= []

    def source(path)
      reads << path
      super
    end
  end

  def test_a_changed_signature_reaches_the_caller_and_a_deleted_one_leaves_no_type
    Dir.mktmpdir do |dir|
      Probe.write(dir, "Steepfile", "target :shop do\n  check 'app'\n  signature 'sig'\nend\n")
      Probe.write(dir, "app/order.rb", "class Order\n  def total = amount\nend\n")
      Probe.write(dir, "sig/order.rbs", "class Order\n  def total: () -> untyped\nend\n")
      path = "sig/amount.rbs"
      project = Reader.new(dir)
      %w[Integer String].each do |type|
        Probe.write(dir, path, "class Order\n  def amount: () -> ::#{type}\nend\n")
        project.reads.clear
        project.reread_signatures([path])
        assert_equal "::#{type}", project.results.fetch(0).body
        assert_equal [path], project.reads if type == "String"
      end
      project.reads.clear
      project.reread_signatures([])
      assert_equal "::String", project.results.fetch(0).body
      assert_empty project.reads
      File.delete(File.join(dir, path))
      project.reread_signatures([path])
      assert_equal "untyped", project.results.fetch(0).body
    end
  end
end
