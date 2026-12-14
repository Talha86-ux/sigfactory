# frozen_string_literal: true

require "minitest/autorun"
require "rbs"
require_relative "portable_capybara"

class PortableCapybaraTest < Minitest::Test
  DIRECT = <<~RUBY
    module ActionDispatch
      class IntegrationTest
        include Capybara::DSL

        def login_via_github
          visit "/"
        end
      end
    end
  RUBY

  def test_include_is_read_only_from_the_class_body
    assert PortableCapybara.included?(DIRECT)
    assert PortableCapybara.included?("class ActionDispatch::IntegrationTest\n  include ::Capybara::DSL\nend\n")
    refute PortableCapybara.included?("class ActionDispatch::IntegrationTest\n  def around\n    include Capybara::DSL\n  end\nend\n")
    refute PortableCapybara.included?("class ActionDispatch::IntegrationTest\n  if true\n    include Capybara::DSL\n  end\nend\n")
    refute PortableCapybara.included?("class OtherTest\n  include Capybara::DSL\nend\n")
    refute PortableCapybara.included?("class ActionDispatch::IntegrationTest\nend\n")
  end

  def test_extension_declares_each_conformanceed_method_once
    methods = {
      "session" => PortableCapybara::SESSION_EXACT.keys + %w[driver []],
      "element" => PortableCapybara::ELEMENT_EXACT.keys + %w[click []],
      "result" => %w[[] each size],
      "dsl" => PortableCapybara::DSL_EXACT.keys + %w[driver]
    }
    text = PortableCapybara.extension(methods)
    RBS::Parser.parse_signature(text)
    dsl = text[/module ::Capybara::DSL\n.*?\nend\n/m]
    PortableCapybara::DSL_EXACT.each_key do |name|
      assert_equal 1, dsl.scan("def #{name}:").size, name
    end
    assert_includes text, "include ::Capybara::DSL"
    assert_includes text, "def []:"
    certificate = PortableCapybara.certificate(text, methods.fetch("dsl"))
    assert_includes certificate, 'result "visit" = .untyped'
    assert_includes certificate, 'result "page" = .session'
    assert_includes certificate, 'result "fill_in" = .element'
    assert_includes certificate, 'result "text" = .string'
    assert_includes certificate, 'result "check" = .optionalElement'
    assert_includes certificate, 'result "has_content?" = .bool'
    assert_includes certificate, 'answers true'
    assert_includes certificate, 'answers false'
  end

  def test_a_helper_without_the_include_adds_nothing
    text, report = PortableCapybara.render("class ::ActionDispatch::IntegrationTest\nend\n",
      { "test/test_helper.rb" => "class ActionDispatch::IntegrationTest\nend\n" }, "/tmp", "", "")
    assert_equal "class ::ActionDispatch::IntegrationTest\nend\n", text
    assert_equal "test helper does not include Capybara::DSL", report[:unresolved]
  end
end
