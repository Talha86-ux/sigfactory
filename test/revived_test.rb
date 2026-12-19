# frozen_string_literal: true

require_relative "test_helper"

# A loader that revives an object from data sets its instance variables to
# what the data holds, with no write the checker sees, so a text that may
# revive one counts as a write of any variable (Outline.variable_sets).
class RevivedTest < Minitest::Test
  def any?(text) = Sigfactory::Outline.variable_sets(text).any? { _1[0].nil? }

  def test_a_loader_that_may_revive_an_object_writes_any_variable
    ['YAML.unsafe_load(text)', 'Psych.safe_load(text, permitted_classes: [Q])',
     'YAML.load(text, permitted_classes: classes)', 'Marshal.load(bytes)', "::Marshal.load(bytes)",
     'Oj.load(text)',
     'serialize :data, coder: YAML', 'coder = Psych', 'YAML.send(name, text)', 'Object.const_get("Marshal")',
     "class Q; def init_with(coder) = nil; end", "class Q; def marshal_load(data) = nil; end",
     "class Q; def self.json_create(data) = new; end", "YAML.unsafe_load_file(path)"].each do |text|
      assert any?(text), text
    end
  end

  # JSON revives only a class that defines json_create, which counts above.
  def test_a_load_of_plain_data_writes_nothing
    ['YAML.load(text)', 'YAML.safe_load(text)',
     'Psych.safe_load(text, aliases: true)', 'JSON.parse(text, symbolize_names: true)', 'YAML.dump(value)',
     'JSON.generate(value)', 'YAML.load_file(path)', 'JSON.parse(text, create_additions: true)', 'JSON.load(text)',
     'store :settings, coder: JSON'].each do |text|
      refute any?(text), text
    end
  end
end
