# frozen_string_literal: true

require "test_helper"
require "open3"
require "json"

load File.expand_path("../bin/probe-variants", __dir__)

# A way in bin/probe-variants that does not take at run time would leave a
# typed target holding its value, and read as a rule that withstood it.
# So every way must really replace the method or write the variable in a
# plain Ruby: the expression then returns an Interference, and only the
# control returns the seed's own value.
class ProbeVariantsToolTest < Minitest::Test
  SEEDS = {
    "method" => ["class Q\n  def get = 1\nend\n", "Q", "get", nil, false],
    "ivar" => ["class Q\n  def initialize = @x = 1\n  def get = @x\nend\n", "Q", "get", "@x", false],
    "singleton" => ["class Q\n  def self.get = 1\nend\n", "Q", "get", nil, true]
  }.freeze

  # Ways that cannot reach a singleton method, where Ruby answers the
  # class's own singleton def first: these return the seed's value.
  # Removing the variable makes the reader return nil, which no Integer
  # holds either.
  UNREACHED = { "singleton" => ["method: class found by name", "method: extend on the object"] }.freeze

  def values(rows)
    script = rows.map { |name, source, expression| [name, source, expression] }
    out, err, status = Open3.capture3(RbConfig.ruby, "-e", <<~'RUBY', stdin_data: JSON.generate(script))
      require "json"
      JSON.parse($stdin.read).each do |name, source, expression|
        # A fork per case, since each source reopens the same classes.
        reader, writer = IO.pipe
        pid = fork do
          reader.close
          value = TOPLEVEL_BINDING.dup.then { |b| b.eval(source); b.eval(expression) }
          writer.write(value.class.name)
        rescue Exception => e
          writer.write("raised #{e.class}: #{e.message[0, 60]}")
        end
        writer.close
        Process.wait(pid)
        puts JSON.generate([name, reader.read])
      end
    RUBY
    assert status.success?, err
    out.lines.to_h { JSON.parse(_1) }
  end

  SEEDS.each do |kind, (source, klass, name, ivar, singleton)|
    define_method("test_every_#{kind}_way_takes_at_run_time") do
      rows = ProbeVariants.cases(source, klass, name, ivar: ivar, singleton: singleton, construct: "#{klass}.new", args: nil)
      found = values(rows)
      found.each do |case_name, value|
        expected = if case_name.start_with?("control") || UNREACHED.fetch(kind, []).include?(case_name) then "Integer" elsif case_name == "ivar: removed" then "NilClass" else "Interference" end
        assert_equal expected, value, case_name
      end
      assert_equal rows.size, found.size
    end
  end
end
