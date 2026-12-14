# frozen_string_literal: true

require "test_helper"
require "hegel"
require "steep"
require "sigfactory/steepfile"

# A Steepfile drawn from targets that set their own libraries and targets
# that set none: with more libraries named, Steep reads the ones named for
# each target with the target's own, and every line keeps its place.
class SteepfilePropertyTest < Minitest::Test
  include Hegel::Syntax::Methods

  SETTINGS = { test_cases: 100, seed: 7 }.freeze

  NAMES = %w[date json logger tmpdir uri].freeze

  def libraries_of(dir, text)
    path = File.join(dir, "Steepfile")
    project = Steep::Project.new(steepfile_path: Pathname(path))
    Steep::Project::DSL.parse(project, text, filename: path)
    project.targets.to_h { [_1.name.to_s, _1.options.libraries] }
  end

  def test_each_target_reads_its_own_libraries_and_the_ones_named_for_it
    Steep.logger.level = ::Logger::FATAL
    Dir.mktmpdir do |dir|
      Hegel.test(**SETTINGS) do |tc|
        count = tc.draw(integers(min_value: 1, max_value: 4))
        own = Array.new(count) { tc.draw(booleans) ? tc.draw(arrays(sampled_from(NAMES), max_size: 2)) : nil }
        top = tc.draw(arrays(sampled_from(NAMES), max_size: 2))
        text = own.each_with_index.map do |names, index|
          opening = tc.draw(sampled_from(["do", "do # note", "do |_|"]))
          call = names && (names.empty? ? "  disable_collection\n" : "  library #{names.map(&:inspect).join(", ")}\n")
          "target :t#{index} #{opening}\n#{call}  check \"app\"\nend\n"
        end.join("\n")
        text = "library #{top.map(&:inspect).join(", ")}\n#{text}" unless top.empty?
        shared = tc.draw(arrays(sampled_from(NAMES), max_size: 3, unique: true))
        targets = own.each_index.select { own[_1] }.to_h { ["t#{_1}", tc.draw(arrays(sampled_from(NAMES), max_size: 3, unique: true))] }

        changed = Sigfactory::Steepfile.with_libraries(text, shared, targets)
        expected = own.each_with_index.to_h { |names, index| ["t#{index}", names ? targets.fetch("t#{index}") + names : top + shared] }
        assert_equal expected, libraries_of(dir, changed), changed
        assert_equal text.lines.size, changed.lines.take(text.lines.size).size
        text.lines.zip(changed.lines).each { |before, after| assert after.include?(before.chomp.sub(/ (#.*|\|_\|)\z/, "")), changed }
      end
    end
  end
end
