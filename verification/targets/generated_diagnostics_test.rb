# frozen_string_literal: true

# Only an unchanged shop signature can explain a shifted diagnostic.
require "minitest/autorun"
require "tmpdir"
require "fileutils"
require "hegel"
require_relative "generated_diagnostics"

class GeneratedDiagnosticsTest < Minitest::Test
  include Hegel::Syntax::Methods
  Check = OwnResults::GeneratedDiagnostics
  PRICE = "  def price: () -> Integer\n"
  OTHER = "  def total: () -> Integer\n"

  def row(line)
    { "path" => Check::FILE, "line" => line, "column" => 2, "severity" => "error",
      "id" => "Sigfactory::FalseSignature", "message" => "price is private" }
  end

  def shop(root, body, owner: "class Shop")
    path = File.join(root, Check::FILE)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, "#{owner}\n#{body}end\n")
    root
  end

  def test_only_the_line_can_move
    Dir.mktmpdir do |dir|
      a = shop("#{dir}/a", PRICE)
      b = shop("#{dir}/b", OTHER + PRICE)
      first = row(2).freeze
      last = row(3).freeze
      assert Check.same?(a, [first], b, [last])
      { "column" => 3, "message" => "total is private", "severity" => "warning", "id" => "other" }.each do |key, value|
        refute Check.same?(a, [first], b, [last.merge(key => value)])
      end
      refute Check.same?(a, [first.merge("path" => "shop.rb")], b, [last.merge("path" => "shop.rb")])
      [PRICE + PRICE, OTHER + PRICE.sub("price", "self.price"), OTHER + PRICE.sub("Integer", "String"),
       OTHER + PRICE.sub("price", "amount"), OTHER + "  private def price: () -> Integer\n"].each do |body|
        refute Check.same?(a, [first], shop(b, body), [last])
      end
      ["module Shop", "class Cart"].each do |owner|
        refute Check.same?(a, [first], shop(b, OTHER + PRICE, owner:), [last])
      end
    end
  end

  def test_the_relative_line_and_every_copy_must_match
    Dir.mktmpdir do |dir|
      body = PRICE + "           | (String) -> Integer\n"
      a = shop("#{dir}/a", body)
      b = shop("#{dir}/b", OTHER + body)
      refute Check.same?(a, [row(2)], b, [row(4)])
      Hegel.test(test_cases: 40, seed: 4) do |tc|
        count = tc.draw(integers(min_value: 1, max_value: 8))
        before = [row(2)] * count + [row(3)]
        after = [row(4)] + [row(3)] * count
        assert Check.same?(a, before, b, after)
        after[-1] = row(4)
        refute Check.same?(a, before, b, after)
      end
    end
  end
end
