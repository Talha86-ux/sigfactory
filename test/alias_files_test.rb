# frozen_string_literal: true

require "test_helper"

# An alias copies the def its name holds when Ruby reads the alias. Where
# another file defines that name or the alias's own name on the same
# owner, which def that is depends on the order Ruby loads the files in.
class AliasFilesTest < Minitest::Test
  def test_an_alias_whose_names_another_file_defines_stays_untyped
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "lib/probe"))
      File.write(File.join(root, "probe.gemspec"), "Gem::Specification.new { |s| s.name = 'probe' }")
      File.write(File.join(root, "lib/probe.rb"), <<~APP)
        require_relative "probe/later"
        class Box
          def size_of
            1
          end
          alias count_of size_of

          def width
            2
          end
          alias breadth width

          def label
            :box
          end
          alias name_of label
        end
      APP
      File.write(File.join(root, "lib/probe/later.rb"), <<~APP)
        class Box
          def size_of
            "one"
          end

          def tag
            "box"
          end
          alias name_of tag
        end
      APP
      results = decided(root, "1")
      assert_equal "::Integer", results.fetch("breadth")["type"]
      %w[count_of name_of].each do |name|
        assert_nil results.fetch(name)["type"], results.fetch(name).inspect
      end
      assert_nil decided(root, nil).fetch("breadth")["type"]
    end
  end

  private

  def decided(root, switch)
    FileUtils.rm_rf(File.join(root, ".sigfactory"))
    previous = ENV["SIGFACTORY_OVERRIDES_ALIASES"]
    ENV["SIGFACTORY_OVERRIDES_ALIASES"] = switch
    unless File.exist?(File.join(root, "Steepfile"))
      status, _, err = Shop.sigfactory(root, "init")
      assert_equal 0, status, err
      File.write(File.join(root, "config/sigfactory.rb"), "Sigfactory.types_from_bodies = true\n")
    end
    status, _, err = Shop.sigfactory(root, "rbs")
    assert_equal 0, status, err
    JSON.parse(File.read(File.join(root, ".sigfactory/results.json"))).fetch("methods").select { _1["owner"] == "::Box" }.to_h { [_1["name"], _1] }
  ensure
    ENV["SIGFACTORY_OVERRIDES_ALIASES"] = previous
  end
end
