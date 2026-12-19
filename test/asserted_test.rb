# frozen_string_literal: true

require "test_helper"
require "hegel"
require "sigfactory/asserted"

# A plain project's type comments are its author's claims: body inference
# reads the text without them.
class AssertedTest < Minitest::Test
  include Hegel::Syntax::Methods

  COMMENTS = ["#: Integer", "# @type var x: Integer", "# @type ivar @x: Integer", "# @type self: Foo", "# @implements Object",
              "# @rbs x: Integer", "#:(no space)", "# a note", "# frozen_string_literal: true"].freeze

  def test_blank_takes_out_the_premises_and_keeps_every_place
    Hegel.test(test_cases: 60, seed: 1524) do |tc|
      comment = tc.draw(sampled_from(COMMENTS))
      place = tc.draw(sampled_from(%i[body above end string]))
      line = place == :body ? "    x = 1 #{comment}" : "    x = 1"
      above = place == :above ? "  #{comment}\n" : ""
      ending = place == :end ? "  end #{comment}" : "  end"
      inside = place == :string ? "    \"#{comment}\"\n" : ""
      text = "class Box\n#{above}  def size\n#{line}\n#{inside}    x\n#{ending}\nend\n"
      blanked = Sigfactory::Asserted.blank(text)
      assert_equal text.bytesize, blanked.bytesize, text
      assert_equal text.lines.map(&:bytesize), blanked.lines.map(&:bytesize), text
      premise = comment.match?(Sigfactory::Asserted::PREMISE)
      if premise && place != :string
        refute_includes blanked, comment, text
      else
        assert_equal text, blanked, text
      end
    end
  end

  def test_a_plain_project_infers_without_its_type_comments
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "lib"))
      File.write(File.join(root, "probe.gemspec"), "Gem::Specification.new { |s| s.name = %(probe) }")
      path = File.join(root, "lib/probe.rb")
      text = <<~APP
        class Holder
          def get = instance_variable_get(:@s)
        end

        class Box
          def cast
            x = Holder.new.get #: Integer
            x
          end

          def local
            # @type var y: Integer
            y = Holder.new.get
            y
          end

          def ivar
            # @type ivar @z: Integer
            @z = Holder.new.get
            @z
          end

          def later
            y = Holder.new.get
            # @type var y: Integer
            y
          end

          def stored(flag)
            @store = (1 if flag) #: Integer
          end

          def plain
            1
          end
        end
      APP
      File.write(path, text)
      status, _, err = Shop.sigfactory(root, "init")
      assert_equal 0, status, err
      File.write(File.join(root, "config/sigfactory.rb"), "Sigfactory.types_from_bodies = true\n")
      status, _, err = Shop.sigfactory(root, "rbs")
      assert_equal 0, status, err
      assert_equal text, File.read(path)
      decided = JSON.parse(File.read(File.join(root, ".sigfactory/results.json")))
      methods = decided.fetch("methods").to_h { [_1["name"], _1] }
      assert_equal "::Integer", methods.fetch("plain")["type"]
      # The comment claimed Integer for what instance_variable_get gives.
      %w[cast local ivar later].each { assert_nil methods.fetch(_1)["type"], methods.fetch(_1).inspect }
      # Without the cast the body gives what Ruby returns, nil included.
      refute_equal "::Integer", methods.fetch("stored")["type"]
      store = decided.fetch("variables").find { _1["name"] == "@store" }
      refute_equal "::Integer", store&.fetch("type")
      z = decided.fetch("variables").find { _1["name"] == "@z" }
      assert_nil z&.fetch("type"), z.inspect
    end
  end
end
