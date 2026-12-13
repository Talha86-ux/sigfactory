# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require_relative "../application/portable"
require_relative "portable_gem_constants"

class PortableGemConstantsTest < Minitest::Test
  def test_references_skip_classes_the_application_defines
    Dir.mktmpdir do |root|
      File.write("#{root}/Gemfile.lock", "    vcr (6.4.0)\n")
      Dir.mkdir("#{root}/app")
      File.write("#{root}/app/job.rb", "class RepoBasedJob\n  ScoutApm::Context.add\nend\nclass User\nend\n")
      plan = PortableGemConstants.plan(root, File.read("#{root}/Gemfile.lock"))
      assert_includes plan[:names], "ScoutApm::Context"
      refute_includes plan[:names], "User"
      refute_includes plan[:names], "RepoBasedJob"
    end
  end

  def test_declares_the_loaded_methods_and_refuses_a_misspelling
    signature = "module ::Rack\nend\n"
    constants = { "VCR" => { "kind" => "module", "instance" => [], "singleton" => ["use_cassette"] } }
    text = signature + PortableGemConstants.declare(signature, constants)
    text += PortableGemConstants.patches("Object" => { "instance" => ["stubs"] })
    assert_includes text, "module ::VCR\n  def self.use_cassette:"
    assert_includes text, "class ::Object\n  def stubs:"
    assert_equal({ accepted: 2, rejected: 2 }, PortableGemConstants.probe(text, constants, "Object" => { "instance" => ["stubs"] }))
  end
end
