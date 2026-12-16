# frozen_string_literal: true

require "test_helper"
require "sigfactory/reflect"

# Which fixtures a fixture file names, read from its text alone.
class FixtureSetsTest < Minitest::Test
  def names(text) = Sigfactory::Reflect::FixtureSets.names(text)

  def test_the_top_level_keys_are_the_names
    assert_equal %w[aki ren], names(<<~YAML)
      # Two customers.
      aki:
        name: Aki
        token: <%= SecureRandom.hex %>

      ren:
        name: Ren
    YAML
  end

  def test_an_erb_tag_that_writes_nothing_makes_no_key
    assert_equal %w[aki], names(<<~YAML)
      <% digest = "x" %>
      aki:
        digest: <%= digest %>
    YAML
  end

  def test_defaults_is_no_fixture
    assert_equal %w[aki], names("DEFAULTS: &defaults\n  name: x\naki:\n  <<: *defaults\n")
  end

  def test_erb_that_can_make_a_key_settles_nothing
    assert_nil names("<% 3.times do |i| %>\ncustomer_<%= i %>:\n  name: x\n<% end %>\n")
    assert_nil names("<%= \"aki\" %>:\n  name: x\n")
  end

  def test_a_file_that_names_its_class_or_a_key_no_test_can_name_settles_nothing
    assert_nil names("_fixture:\n  model_class: Customer\naki:\n  name: x\n")
    assert_nil names("Aki-1:\n  name: x\n")
    assert_nil names("\"aki\":\n  name: x\n")
  end

  def test_a_word_yaml_reads_as_no_string_settles_nothing
    %w[yes no on off true null].each { assert_nil names("#{_1}:\n  name: x\n") }
    assert_equal ["y"], names("y:\n  name: x\n")
  end
end
