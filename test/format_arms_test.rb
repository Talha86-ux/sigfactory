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
  def type(source, types, reached: [A::MIME_RESPONDS], defined: [])
    root = Steep::Source.new_parser.parse(Parser::Source::Buffer.new("(test)", 1, source: source))
    calls = {}
    walk = ->(node) do
      next unless node.is_a?(Parser::AST::Node)

      if %i[send csend].include?(node.type)
        name = node.children[1]
        calls[A.place(node)] = name == :respond_to ? ["untyped", reached] : [types.fetch(name, "untyped"), []]
      end
      node.children.each { walk.(_1) }
    end
    walk.(root)
    A.type(root.children.last, ->(key) { calls[key] }, defined)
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

  # A fail the app defines may be the method the call reaches, and return.
  def test_an_arm_that_ends_with_a_fail_the_app_defines_is_read_as_a_call
    source = <<~RUBY
      def show
        respond_to do |format|
          format.html { render :show }
          format.json { fail NotFound }
        end
      end
    RUBY
    assert_equal "::String", type(source, { render: "::String" })
    assert_nil type(source, { render: "::String" }, defined: [:fail])
    assert_equal "(::String | nil)", type(source, { render: "::String", fail: "nil" }, defined: [:fail])
  end

  # A safe navigation write gives nil where its receiver is nil.
  def test_a_safe_navigation_write_adds_nil
    source = <<~RUBY
      def update
        respond_to do |format|
          format.html { @item&.name = render(:show) }
          format.json { @item.name = render(:show) }
        end
      end
    RUBY
    assert_equal "(::String | nil)", type(source, { render: "::String" })
    assert_equal "::String", type(source.sub("@item&.name", "@item.name"), { render: "::String" })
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

  def test_an_arm_that_ends_with_an_assignment_or_an_if_takes_their_values
    source = <<~RUBY
      def index
        respond_to do |format|
          format.html {
            @title = "Messages"
            if ok?
              @message.name = fetch
            end
          }
          format.json { @last = done? ? stamp : "never" }
        end
      end
    RUBY
    assert_equal "(::Symbol | nil | ::Time | ::String)", type(source, { fetch: "::Symbol", stamp: "::Time", "name=": "::Integer" })
  end

  def test_a_statement_that_does_not_name_the_format_is_left_out
    source = <<~RUBY
      def check
        respond_to do |format|
          found = lookup
          format.html { render :form }
          format.json { render json: found }
        end
      end
    RUBY
    assert_equal "::String", type(source, { render: "::String", lookup: "::Integer" })
  end

  def test_a_safe_navigation_call_adds_nil
    source = <<~RUBY
      def show
        respond_to do |format|
          format.html { @record&.title }
        end
      end
    RUBY
    assert_equal "(::String | nil)", type(source, { title: "::String" })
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
  # break and next hand respond_to or the arm a value that no arm ends
  # with (respond_to returns what the chosen arm returns).
  def test_a_jump_in_the_block_or_an_arm_leaves_the_def_untyped
    broken = <<~RUBY
      def show
        respond_to do |format|
          break 42 if params[:c]
          format.html { render :show }
        end
      end
    RUBY
    assert_nil type(broken, { render: "::String" })
    nexted = <<~RUBY
      def show
        respond_to do |format|
          format.html do
            next 42 if params[:c]
            render :show
          end
        end
      end
    RUBY
    assert_nil type(nexted, { render: "::String" })
  end

  # Action Controller calls a block given with & as it calls a written one.
  def test_an_arm_given_a_block_with_an_ampersand_leaves_the_def_untyped
    source = <<~RUBY
      def show
        respond_to { |format| format.html(&renderer) }
      end
    RUBY
    assert_nil type(source, {})
  end
end
