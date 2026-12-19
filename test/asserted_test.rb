# frozen_string_literal: true

require "test_helper"
require "hegel"
require "sigfactory/asserted"

# A plain project's type comments are its author's claims: a def that
# holds one gets no type from its body.
class AssertedTest < Minitest::Test
  include Hegel::Syntax::Methods

  def test_a_def_holds_a_type_comment_when_one_sits_in_its_lines
    Hegel.test(test_cases: 40, seed: 1527) do |tc|
      comment = tc.draw(sampled_from([nil, "#: Integer", "# @type var x: Integer", "# @type ivar @x: Integer", "# @implements Object", "# a note", "#:(no space)"]))
      place = tc.draw(sampled_from(%i[body above end]))
      line = comment && place == :body ? "    x = 1 #{comment}" : "    x = 1"
      above = comment && place == :above ? "  #{comment}\n" : ""
      ending = comment && place == :end ? "  end #{comment}" : "  end"
      text = "class Box\n#{above}  def size\n#{line}\n    x\n#{ending}\nend\n"
      found = Sigfactory::Asserted.scan(text)
      premise = comment && comment != "# a note"
      if premise && %i[body end].include?(place)
        assert_equal [2], found.map(&:line), text
        assert_equal [2, 3, 4, 5], found.first.lines, text
      else
        assert_empty found, text
      end
    end
  end

  def test_the_innermost_def_holds_the_comment
    text = "class Box\n  def outer\n    def inner\n      1 #: Integer\n    end\n    2\n  end\nend\n"
    assert_equal [3], Sigfactory::Asserted.scan(text).map(&:line)
  end

  def test_a_plain_project_leaves_a_def_with_a_type_comment_untyped
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "lib"))
      File.write(File.join(root, "probe.gemspec"), "Gem::Specification.new { |s| s.name = %(probe) }")
      File.write(File.join(root, "lib/probe.rb"), <<~APP)
        class Box
          def claimed(flag)
            value = {} if flag #: Hash[untyped, untyped]
            value
          end

          def stored(flag)
            @store = (1 if flag) #: Integer
          end

          def plain
            1
          end
        end
      APP
      status, _, err = Shop.sigfactory(root, "init")
      assert_equal 0, status, err
      File.write(File.join(root, "config/sigfactory.rb"), "Sigfactory.types_from_bodies = true\n")
      status, _, err = Shop.sigfactory(root, "rbs")
      assert_equal 0, status, err
      decided = JSON.parse(File.read(File.join(root, ".sigfactory/results.json")))
      methods = decided.fetch("methods").to_h { [_1["name"], _1] }
      assert_equal "::Integer", methods.fetch("plain")["type"]
      %w[claimed stored].each do |name|
        assert_nil methods.fetch(name)["type"], methods.fetch(name).inspect
        assert_includes methods.fetch(name)["reason"], "type comment"
      end
      store = decided.fetch("variables").find { _1["name"] == "@store" }
      assert_nil store&.fetch("type"), store.inspect
    end
  end
end
