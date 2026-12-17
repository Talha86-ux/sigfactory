# frozen_string_literal: true

# The value of an indexed assignment can reach a method result or an
# argument even when the checker has no signature for the writer.
require "test_helper"
require "tmpdir"
require "hegel"

class IndexWriteValueTest < Minitest::Test
  include Hegel::Syntax::Methods

  def test_changing_the_switch_rechecks_the_same_shop
    original = ENV["SIGFACTORY_INDEX_WRITE_VALUE"]
    Shop.require!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      File.write(File.join(dir, Sigfactory::Init::CONFIG), "\nSigfactory.types_from_bodies = true\n", mode: "a")
      File.write("#{dir}/app/models/cart.rb", <<~RUBY)
        class Cart
          def write(box)
            box[0] = "book"
          end
          def call(box)
            keep(box[0] = "book")
          end
          private def keep(value)
            value
          end
        end
      RUBY
      [nil, "1", nil].each do |flag|
        ENV["SIGFACTORY_INDEX_WRITE_VALUE"] = flag
        status, _, error = Shop.sigfactory(dir, "rbs")
        assert_equal 0, status, error
        lines = File.readlines("#{dir}/sig/sigfactory/cart.rbs").grep(/def (write|call|keep):/)
        assert_equal 3, lines.size
        expected = flag ? "::String" : "untyped"
        assert lines.all? { _1.chomp.end_with?("-> #{expected}") }, lines.join
      end
    end
  ensure
    ENV["SIGFACTORY_INDEX_WRITE_VALUE"] = original
  end


  class Shelf
    attr_reader :saved

    def []=(_key, value)
      @saved = value
      :other
    end
  end

  def test_the_expression_keeps_the_one_value_the_writer_saw
    Hegel.test(test_cases: 40, seed: 7) do |tc|
      key = tc.draw(integers(min_value: -20, max_value: 20))
      box = Shelf.new
      calls = 0
      value = (box[key] = (calls += 1; key.to_s))
      assert_equal 1, calls
      assert_same box.saved, value
      assert_equal :other, box.public_send(:[]=, key, value)
    end
  end

  def test_only_plain_literal_writes_supply_a_value
    original = ENV.delete("SIGFACTORY_INDEX_WRITE_VALUE")
    Dir.mktmpdir do |dir|
      %w[lib sig].each { Dir.mkdir("#{dir}/#{_1}") }
      File.write("#{dir}/Steepfile", "target :shop do\n signature 'sig'\n check 'lib'\nend\n")
      expressions = { write: 'box[0] = "book"', direct: 'box.[]=(0, "book")', safe: 'box&.[]=(0, "book")',
                      named: 'box.send(:[]=, 0, "book")', many: 'box[0], box[1] = "a", "b"',
                      fallback: 'box[0] ||= "book"', other: 'box[0] = box', call: 'keep(box[0] = "book")',
                      explicit: 'keep(box.[]=(0, "book"))', keep: 'box' }
      code = expressions.map { |name, expr| "def #{name}(box); #{expr}; end" }
      methods = expressions.keys.map { "def #{_1}: (untyped) -> untyped" }
      File.write("#{dir}/lib/cart.rb", "class Cart\n#{code.join("\n")}\nend\n")
      File.write("#{dir}/sig/cart.rbs", "class Cart\n#{methods.join("\n")}\nend\n")
      project = Sigfactory::Project.open(dir)
      results = -> { project.results(["lib/cart.rb"]).to_h { [_1.name, _1.body] } }
      args = -> { project.calls(["lib/cart.rb"]).select { _1.name == "keep" }.map { _1.arguments.first.last } }
      before = results.call
      assert_equal "untyped", before.fetch("write")
      assert_equal %w[untyped untyped], args.call
      ENV["SIGFACTORY_INDEX_WRITE_VALUE"] = "1"
      assert_equal before.merge("write" => "::String"), results.call
      assert_equal %w[::String untyped], args.call
    end
  ensure
    ENV["SIGFACTORY_INDEX_WRITE_VALUE"] = original
  end
end
