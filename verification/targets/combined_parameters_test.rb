# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require_relative "combined_parameters"

class CombinedParametersTest < Minitest::Test
  def method_for(name)
    Sigfactory::Parameters::Method.new(owner: "::Cart", name:, callers: ["::Cart"], open: nil,
      parameters: [Sigfactory::Facts::Parameter.new(kind: "req", name: "item")])
  end

  def test_regeneration_keeps_the_return_and_a_new_untyped_entry_undoes_the_argument
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(%w[lib sig/sigfactory sig/own_results].map { File.join(root, _1) })
      File.write("#{root}/Steepfile", "target :app do\n  disable_collection\n  check 'lib'\n  signature 'sig'\nend\n")
      own = "#{root}/sig/own_results/results.rbs"
      initial = "class ::Cart\n  private def key: (untyped item) -> ::String\nend\n"
      File.write(own, initial)
      file = "#{root}/sig/sigfactory/cart.rbs"
      File.write(file, "class ::Cart\n  def order: (untyped) -> untyped\n  private def count: (untyped item) -> untyped\nend\n")
      code = "#{root}/lib/cart.rb"
      text = <<~RUBY
        class Cart
          def order(other)
            key("tea")
            count("tea")
          end
          private
          def key(item) = "tea"
          def count(item) = item.size
        end
      RUBY
      File.write(code, text)
      methods = %w[key count].map { method_for(_1) }
      decide = -> { CombinedParameters.decide(Sigfactory::Project.open(root), methods, root) }
      decisions = decide.call
      assert_equal ["::String", "::String"], decisions.map(&:type)
      assert_equal decisions, CombinedParameters.write(root, methods, decisions)
      assert_includes File.read(own), "private def key: (::String item) -> ::String"
      assert_includes File.read(own), "private def count: (::String item) -> untyped"
      File.write(code, text.sub('key("tea")', 'key(other)'))
      File.write(own, initial)
      assert_equal ["count"], decide.call.map(&:method)
      File.write(code, text)
      assert_empty CombinedParameters.decide(Sigfactory::Project.open(root), [method_for("key").with(open: "external")], root)
    end
  end

  def test_new_calls_from_first_round_parameters_and_a_later_unknown_entry
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(%w[lib sig/own_results].map { File.join(root, _1) })
      File.write("#{root}/Steepfile", "target :app do\n  disable_collection\n  check 'lib'\n  signature 'sig'\nend\n")
      own = "#{root}/sig/own_results/results.rbs"
      initial = <<~RBS
        class ::Cart
          def order: (untyped other) -> untyped
          private def pack: (label: untyped, amount: untyped) -> ::String
          private def display_item: (untyped item) -> untyped
        end
      RBS
      code = "#{root}/lib/cart.rb"
      text = <<~RUBY
        class Cart
          def order(other)
            pack(label: "tea", amount: 4)
          end
          private
          def pack(label:, amount:)
            display_item(label)
            display_item(amount)
            "tea"
          end
          def display_item(item) = item.to_s
        end
      RUBY
      params = %w[label amount].map { Sigfactory::Facts::Parameter.new(kind: "keyreq", name: _1) }
      methods = [method_for("pack").with(parameters: params), method_for("display_item")]
      project = -> { Sigfactory::Project.open(root) }
      File.write(code, text)
      File.write(own, initial)
      snapshots = []
      result = CombinedParameters.settle(root, methods, project.call, keep: -> { snapshots << File.read(own) }, &project)
      assert_equal 1, snapshots.size
      assert_includes snapshots.first, "pack: (label: ::String, amount: ::Integer) -> ::String"
      assert_includes snapshots.first, "display_item: (untyped item) -> untyped"
      assert_equal "confirmed", result[:status]
      assert_equal [2, 1], result[:rounds]
      assert_includes File.read(own), "pack: (label: ::String, amount: ::Integer) -> ::String"
      assert_includes File.read(own), "display_item: (::Integer | ::String item) -> untyped"
      assert_equal [7, 8], result[:parameters].last.fetch(:sources).map { _1[1] }
      File.write(own, initial)
      result = CombinedParameters.settle(root, methods, project.call) do
        File.write(code, text.sub('amount: 4)', 'amount: 4); pack(label: "tea", amount: "four")'))
        File.write(own, initial)
        project.call
      end
      assert_equal "withdrawn", result[:status]
      widened = result[:withdrawn].find { _1[:parameter] == "amount" }
      assert_equal "::Integer | ::String", widened[:current]
      assert_equal 2, widened[:now].size

      File.write(own, initial)
      cycle = text.sub("display_item(label)", "pack(label: label, amount: amount)")
      File.write(code, cycle)
      result = CombinedParameters.settle(root, methods, project.call) { flunk "a cycle has no independent proof" }
      assert_equal "unchanged", result[:status]
      assert_equal initial, File.read(own)
      File.write(code, text)

      File.write(own, initial)
      unknown = text.sub('amount: 4', 'amount: other')
      result = CombinedParameters.settle(root, methods, project.call) do
        File.write(code, unknown)
        project.call
      end
      assert_equal "withdrawn", result[:status]
      assert_equal ["amount"], result[:withdrawn].map { _1.fetch(:parameter) }
      assert_match(/untyped/, result[:withdrawn].first.fetch(:reason))

      File.write(own, initial)
      result = CombinedParameters.settle(root, methods, project.call, &project)
      assert_equal ["label"], result[:parameters].map { _1.fetch(:parameter) }
      assert_includes File.read(own), "display_item: (untyped item) -> untyped"
    end
  end
end
