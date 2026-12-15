# frozen_string_literal: true

require_relative "test_helper"

# A concern with no name: a method that makes a module with Module.new,
# extends it with ActiveSupport::Concern, and gives it an included block,
# which Concern runs on each class that includes the module. The checker
# gives the block of Module.new the self Module, so the class macros in
# the included block were refused.
class AnonymousConcernTest < Minitest::Test
  STAMPED = <<~RUBY
    # frozen_string_literal: true

    module Stamped
      def self.[](column)
        Module.new do
          extend ActiveSupport::Concern

          included do
            before_save do |record|
              record.public_send(column)
            end
            scope :newest_stamped, -> { order(id: :desc) }
          end
        end
      end
    end
  RUBY

  # @rbs dir: String
  # @rbs model: String
  # @rbs line: String
  #: (String, String, String) -> void
  def include_in(dir, model, line)
    path = File.join(dir, "app/models/#{model}.rb")
    text = File.read(path)
    File.write(path, text.sub(/^(class \w+ < ApplicationRecord\n)/) { "#{_1}  #{line}\n" })
  end

  # The hosts come from the booted app: the classes that include a module
  # made with the block, and not a subclass of one, which only inherits
  # what the block did. The block's self is the union of their classes,
  # so a macro all of them answer is checked, and one none answers is
  # refused.
  def test_the_included_block_runs_on_the_classes_that_include_the_module
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      File.write(File.join(dir, "app/models/concerns/stamped.rb"), STAMPED)
      include_in(dir, "customer", "include Stamped[:email]")
      include_in(dir, "coupon", "include Stamped[:code]")
      _, out, = Shop.sigfactory(dir, "check", "--no-baseline")
      assert_empty out.lines.grep(%r{\Aapp/models/concerns/stamped\.rb}), out

      facts = Sigfactory::Facts.parse(File.read(File.join(dir, ".sigfactory/facts.json")))
      assert_equal [Sigfactory::Facts::AnonymousConcern.new(path: "app/models/concerns/stamped.rb", line: 8, hosts: %w[Coupon Customer])], facts.anonymous_concerns
      assert_includes File.read(File.join(dir, "sig/sigfactory/_concerns.rbs")), "[self: singleton(::Coupon) | singleton(::Customer)]"

      File.write(File.join(dir, "app/models/concerns/stamped.rb"), STAMPED.sub("scope :newest_stamped", "no_such_macro if column == :none\n        scope :newest_stamped"))
      _, refused, = Shop.sigfactory(dir, "check", "--no-baseline")
      assert_match(%r{\Aapp/models/concerns/stamped\.rb:12:.*no_such_macro}, refused.lines.grep(/stamped/).join, refused)
    end
  end

  # A class with no name that includes the concern runs the block too, and
  # RBS cannot name it, so the hosts are not settled: the block keeps the
  # self Module, as before, and the concern is listed as untyped.
  def test_a_class_with_no_name_leaves_the_hosts_unsettled
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      File.write(File.join(dir, "app/models/concerns/stamped.rb"), STAMPED)
      include_in(dir, "customer", "include Stamped[:email]")
      include_in(dir, "customer", "@stamped = Class.new(ApplicationRecord) { self.table_name = \"customers\"; include Stamped[:name] }")
      _, out, = Shop.sigfactory(dir, "check", "--no-baseline")
      refute_empty out.lines.grep(%r{\Aapp/models/concerns/stamped\.rb:8:}), out

      facts = Sigfactory::Facts.parse(File.read(File.join(dir, ".sigfactory/facts.json")))
      assert_equal [nil], facts.anonymous_concerns.map(&:hosts)
      refute File.exist?(File.join(dir, "sig/sigfactory/_concerns.rbs"))
      _, listed, = Shop.sigfactory(dir, "untyped")
      assert_includes listed, "a module or a class with no name includes it", listed
    end
  end
end
