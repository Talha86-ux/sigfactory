# frozen_string_literal: true

require "test_helper"
require "tmpdir"

class BlockBreakTest < Minitest::Test
  def test_break_reaches_results_writes_and_arguments
    skip "scarp results unavailable" unless Sigfactory::ScarpProject.results_supported?

    Dir.mktmpdir do |root|
      Probe.write(root, "hidden.gemspec", 'Gem::Specification.new { |s| s.name = "hidden" }')
      Probe.write(root, "lib/hidden.rb", <<~SOURCE)
        class Hidden
          def init
            x = [1].each { break "s" }
            @a = x.itself
          end
          def read = @a
          def bare = [1].each { break }
          def reverse = [1].reverse_each { break }
          def wrapper = bare
          def packed = [bare]
          def inner = [1].each { [2].each { break }; 2 }
          def control = [1].each { next }
          def after
            [1].each { break }
            42
          end
          def direct
            x = [1].each { break "s" }
            x.itself
          end
          def param
            x = [1].each { break "s" }
            accept(x)
          end
          def size = @size ||= 3
          private
          def accept(v) = v
        end
      SOURCE
      status, _, err = Shop.sigfactory(root, "init")
      assert_equal 0, status, err
      File.write(File.join(root, "config/sigfactory.rb"), "Sigfactory.types_from_bodies = true\n")
      status, _, err = Shop.sigfactory(root, "rbs")
      assert_equal 0, status, err
      rbs = File.read(File.join(root, "sig/sigfactory/hidden.rbs"))
      refute_includes rbs, "@a:"
      assert_includes rbs, "accept: (untyped v)"
      %w[init read bare reverse direct param wrapper].each do |name|
        assert_match(/def #{name}: .* -> untyped$/, rbs)
      end
      # bare's own result is untyped, so a literal of it alone leaves nothing out.
      assert_match(/def packed: .* -> ::Array\[untyped\]$/, rbs)
      %w[after size].each { |name| assert_match(/def #{name}: .* -> ::Integer$/, rbs) }
      %w[control inner].each { |name| assert_match(/def #{name}: .* -> ::Array\[::Integer\]$/, rbs) }
    end
  end
end
