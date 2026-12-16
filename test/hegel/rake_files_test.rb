# frozen_string_literal: true

require "test_helper"
require "sigfactory/rake_files"
require "hegel"

# The text the checker reads for a Rake file keeps every line of the file
# where it was, and every column. Only a leading line that holds no
# code, and one line after the last are the checker's. A text Ruby would
# refuse as a method body is read as it is, with the reason.
class RakeFilesPropertyTest < Minitest::Test
  include Hegel::Syntax::Methods

  SETTINGS = { test_cases: 100, seed: 11 }.freeze

  STATEMENTS = [
    "namespace :orders do", "end", "desc \"Tidy\"", "task tidy: :environment do |t, args|", "Order.where(status: 1)",
    "def ready? = true", "def self.later; end", "x = [1, 2].map { _1 + 1 }", "return unless ready?", "puts <<~TEXT\n  done\nTEXT", "# a note", ""
  ].freeze

  def test_every_line_after_the_first_stays_where_it_was
    Hegel.test(**SETTINGS) do |tc|
      first = tc.draw(sampled_from(["", "# frozen_string_literal: true", "  # why", "\t"]))
      # Balanced blocks: each opener drawn is closed at the end.
      body = Array.new(tc.draw(integers(min_value: 0, max_value: 8))) { tc.draw(sampled_from(STATEMENTS - ["end"])) }
      opened = body.count { _1.end_with?(" do", " do |t, args|") }
      lines = [first, *body, *Array.new(opened, "end")]
      text = lines.join("\n") + (tc.draw(booleans) ? "\n" : "")
      wrapped, reason = Sigfactory::RakeFiles.wrap(text)
      assert_nil reason
      assert Prism.parse(wrapped.to_s).success?, wrapped
      read = wrapped.to_s.lines
      assert_equal text.lines.drop(1).map(&:chomp), read.drop(1).take([text.lines.size - 1, 0].max).map(&:chomp)
      assert_equal "class ::#{Sigfactory::RakeFiles::MAIN}; def #{Sigfactory::RakeFiles::BODY}\n", read.first
      assert_equal "end; end\n", read.last
    end
  end

  def test_literal_requires_keep_their_places_above_the_task
    Hegel.test(**SETTINGS) do |tc|
      header = Array.new(tc.draw(integers(min_value: 1, max_value: 5))) { tc.draw(sampled_from(["require 'set'\n", "require \"shop/tasks\"\n"])) }
      task = "task :orders do\n  Order.all\nend\n"
      wrapped, reason = Sigfactory::RakeFiles.wrap("#{header.join}\n#{task}")
      assert_nil reason
      assert_equal header, wrapped.to_s.lines.take(header.size)
      assert_equal task, wrapped.to_s.lines.drop(header.size + 1).take(3).join
    end
    assert_nil Sigfactory::RakeFiles.wrap("require feature\n\ntask :orders\n").first
  end

  def test_a_text_ruby_refuses_as_a_method_body_is_read_as_it_is
    {
      "task :a\n" => "its first line holds code",
      "# x\nLIMIT = 3\n" => "it writes a constant at line 2, which Ruby refuses in a method body",
      "# x\nnamespace :a do\n  class Helper; end\nend\n" => "it writes a class at line 3, which Ruby refuses in a method body",
      "# x\nmodule M; end\n" => "it writes a module at line 2, which Ruby refuses in a method body",
      "# x\ntask :a\n__END__\ndata\n" => "it has data after __END__",
      "# x\ntask :a do\n" => "it does not parse",
      "=begin\nold\n=end\ntask :a\n" => "its first line holds code"
    }.each do |text, reason|
      assert_equal [nil, reason], Sigfactory::RakeFiles.wrap(text), text
    end
  end

  def test_the_signature_includes_what_main_is_extended_with
    assert_equal "module Sigfactory\n  class RakeMain\n    include ::Rake::DSL\n    def __rake__: () -> untyped\n  end\nend\n",
                 Sigfactory::RakeFiles.signature(["Rake::DSL"])
    assert Sigfactory::RakeFiles.file?("lib/tasks/orders.rake")
    assert Sigfactory::RakeFiles.file?("Rakefile")
    refute Sigfactory::RakeFiles.file?("lib/tasks/orders.rb")
  end
end
