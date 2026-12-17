# frozen_string_literal: true

require "test_helper"
require "steep"
require "sigfactory/format_arms"

# The value of a respond_to block that a def ends with, from the types the
# checker gave the calls its arms end with.
class FormatArmsTest < Minitest::Test
  A = Sigfactory::FormatArms

  # The def's body as the checker's parser reads it, and a lookup that
  # answers each call by its method name.
  def type(source, types, reached: [A::MIME_RESPONDS])
    root = Steep::Source.new_parser.parse(Parser::Source::Buffer.new("(test)", 1, source: source))
    calls = {}
    walk = ->(node) do
      next unless node.is_a?(Parser::AST::Node)

      if node.type == :send
        name = node.children[1]
        calls[A.place(node)] = name == :respond_to ? ["untyped", reached] : [types.fetch(name, "untyped"), []]
      end
      node.children.each { walk.(_1) }
    end
    walk.(root)
    A.type(root.children.last, ->(key) { calls[key] })
  end

  def test_the_value_is_the_union_of_the_arms
    source = <<~RUBY
      def index
        respond_to do |format|
          format.html { render action: "index" }
          format.json { redirect_to "/" }
          format.rss
        end
      end
    RUBY
    assert_equal "(::String | ::Integer | nil)", type(source, { render: "::String", redirect_to: "::Integer" })
  end

  def test_an_arm_that_raises_adds_no_type
    source = <<~RUBY
      def show
        respond_to do |format|
          format.html { render :show }
          format.json { raise NotFound }
        end
      end
    RUBY
    assert_equal "::String", type(source, { render: "::String" })
  end

  def test_an_untyped_arm_leaves_the_result_untyped
    source = <<~RUBY
      def show
        respond_to do |format|
          format.html { render :show }
          format.json { other }
        end
      end
    RUBY
    assert_nil type(source, { render: "::String" })
  end

  def test_a_variant_block_or_a_condition_is_not_read
    variant = <<~RUBY
      def show
        respond_to do |format|
          format.html { |variant| variant.phone { render :phone } }
        end
      end
    RUBY
    condition = <<~RUBY
      def show
        respond_to do |format|
          format.html { render :show } if ok?
        end
      end
    RUBY
    assert_nil type(variant, { render: "::String" })
    assert_nil type(condition, { render: "::String" })
  end

  def test_a_respond_to_the_checker_did_not_reach_in_action_controller_is_not_read
    source = <<~RUBY
      def show
        respond_to do |format|
          format.html { render :show }
        end
      end
    RUBY
    assert_nil type(source, { render: "::String" }, reached: ["::Other#respond_to"])
  end
end
