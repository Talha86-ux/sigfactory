# frozen_string_literal: true

require "test_helper"
require "sigfactory/guards"

# Which defs of a made-up shop's controllers run only after a callback
# that stops the request unless a member is signed in: actions the
# callback runs for, a private def only they call, and the cases that
# keep nil: an action the callback skips, a condition on the callback, a
# def that signs the member out, a body of the app's own that stops
# nothing, and a controller that does not descend from Action Controller.
class GuardsTest < Minitest::Test
  APPLICATION = <<~RUBY
    class ApplicationController < ActionController::Base
      def authenticate_member!
        redirect_to root_path unless member_signed_in?
      end
    end
  RUBY

  ORDERS = <<~RUBY
    class OrdersController < ApplicationController
      before_action :authenticate_member!, except: [:index]

      def show
        receipt
      end

      def update
        receipt
        sign_out current_member
      end

      def index
        current_member
      end

      def destroy
        forget
      end

      private

      def receipt
        current_member.name
      end

      def forget
        @current_member = nil
      end
    end
  RUBY

  #: (String, Integer) -> Sigfactory::Facts::Place
  def self.place(path, line) = Sigfactory::Facts::Place.new(path:, line:)

  ORDERS_CONTROLLER = Sigfactory::Facts::Controller.new(
    name: "::OrdersController",
    actions: %w[show update index destroy],
    callbacks: [Sigfactory::Facts::ActionCallback.new(method: "authenticate_member!", only: nil, except: %w[index], conditional: false)],
    defined: { "show" => place("orders.rb", 4), "update" => place("orders.rb", 8), "index" => place("orders.rb", 13),
               "destroy" => place("orders.rb", 17) }
  )

  GUARD = Sigfactory::Guards::Guard.new(
    callback: "authenticate_member!", reader: "current_member", test: "member_signed_in?",
    type: "::Sigfactory::Devise::_SignedMember", clears: %w[sign_in sign_out bypass_sign_in], kept: "@current_member", library: false,
    owner: "Teller::Helpers"
  )

  def notes(files: { "application.rb" => APPLICATION, "orders.rb" => ORDERS }, controllers: [ORDERS_CONTROLLER], guard: GUARD, **options)
    notes, refusals = Sigfactory::Guards.notes(files, controllers, [guard], **options)
    [notes.map { [_1.path, _1.line, _1.type] }, refusals.map { [_1.path, _1.line, _1.callback, _1.reason] }]
  end

  def test_an_action_the_callback_runs_for_and_the_private_def_it_calls_take_the_note
    assert_equal [[["orders.rb", 4, "::OrdersController & ::Sigfactory::Devise::_SignedMember"],
                   ["orders.rb", 23, "::OrdersController & ::Sigfactory::Devise::_SignedMember"]], []], notes
  end

  def test_a_private_def_keeps_nil_when_an_action_the_callback_skips_calls_it
    files = { "application.rb" => APPLICATION, "orders.rb" => ORDERS.sub("    current_member\n  end\n\n  def destroy", "    receipt\n  end\n\n  def destroy") }

    assert_equal [[["orders.rb", 4, "::OrdersController & ::Sigfactory::Devise::_SignedMember"]], []], notes(files:)
  end

  def test_a_condition_on_the_callback_guards_nothing
    callbacks = [ORDERS_CONTROLLER.callbacks.first.with(conditional: true)]

    assert_equal [[], []], notes(controllers: [ORDERS_CONTROLLER.with(callbacks:)])
  end

  def test_only_names_the_actions_it_guards
    callbacks = [ORDERS_CONTROLLER.callbacks.first.with(only: %w[destroy], except: [])]

    assert_equal [[], []], notes(controllers: [ORDERS_CONTROLLER.with(callbacks:)])
  end

  def test_the_library_callback_guards_only_where_the_library_def_answers
    files = { "application.rb" => APPLICATION.sub(/  def authenticate_member!.*?end\n/m, ""), "orders.rb" => ORDERS }

    assert_equal [[], []], notes(files:)
    assert_equal 2, notes(files:, guard: GUARD.with(library: true)).first.size
  end

  def test_each_shape_of_a_body_that_stops_the_request_guards
    ["redirect_to root_path unless current_member", "head :unauthorized if current_member.nil?",
     "render plain: 'no', status: 401 unless member_signed_in?", "raise Forbidden unless member_signed_in?"].each do |statement|
      files = { "application.rb" => APPLICATION.sub("redirect_to root_path unless member_signed_in?", statement), "orders.rb" => ORDERS }

      assert_equal 2, notes(files:).first.size, statement
    end
  end

  def test_a_body_of_another_shape_says_why
    {
      "store_location\n    redirect_to root_path unless member_signed_in?" =>
        "authenticate_member! has 2 statements, and only a body of one statement",
      "redirect_to root_path if member_signed_in?" => "authenticate_member! does not test current_member",
      "flash[:alert] = 'no' unless member_signed_in?" => "authenticate_member! does not stop the request",
      "redirect_to root_path unless member_signed_in? && admin?" => "authenticate_member! does not test current_member",
      "if member_signed_in?\n    else\n      redirect_to root_path\n    end" => "authenticate_member! is no `if` or `unless` with no other branch"
    }.each do |statement, reason|
      files = { "application.rb" => APPLICATION.sub("redirect_to root_path unless member_signed_in?", statement), "orders.rb" => ORDERS }
      found, refusals = notes(files:)

      assert_empty found, statement
      assert_equal [["application.rb", 2, "::ApplicationController#authenticate_member!"]], refusals.map { _1.first(3) }, statement
      assert refusals.first.last.start_with?(reason), refusals.first.last
    end
  end

  def test_an_app_def_of_a_name_the_rule_stands_on_guards_nothing
    files = { "application.rb" => APPLICATION.sub("  def authenticate_member!", "  def member_signed_in? = true\n\n  def authenticate_member!"),
              "orders.rb" => ORDERS }

    assert_equal [[], []], notes(files:)
  end

# render stops the request only as Action Controller defines it, by
# performing; a render the app defines may return having done nothing,
# and the action then runs with no member, wherever the def is.
def test_an_app_def_of_a_halting_call_guards_nothing
  %w[render redirect_to head raise].each do |name|
    files = { "application.rb" => APPLICATION, "orders.rb" => ORDERS, "lib/quiet.rb" => "module Quiet\n  def #{name}(*) = nil\nend\n" }
    assert_equal [[], []], notes(files:), name
  end
end

  def test_a_halting_call_defined_without_a_def_guards_nothing
    ["define_method(\"render\") { |*| nil }", "attr_reader :head", "alias_method \"redirect_to\", :to_s"].each do |line|
      files = { "application.rb" => APPLICATION, "orders.rb" => ORDERS, "lib/quiet.rb" => "module Quiet\n  #{line}\nend\n" }
      assert_equal [[], []], notes(files:), line
    end
  end

  def test_a_controller_that_does_not_descend_from_action_controller_is_not_guarded
    files = { "application.rb" => APPLICATION.sub("ActionController::Base", "Devise::SessionsController"), "orders.rb" => ORDERS }

    assert_equal [[], []], notes(files:)
  end

  def test_a_private_def_a_symbol_names_is_not_guarded
    files = { "application.rb" => APPLICATION, "orders.rb" => ORDERS.sub("before_action :authenticate_member!", "before_action :authenticate_member!\n  helper_method :receipt") }
    controllers = [ORDERS_CONTROLLER.with(defined: ORDERS_CONTROLLER.defined.transform_values { _1.with(line: _1.line + 1) })]

    assert_equal [[["orders.rb", 5, "::OrdersController & ::Sigfactory::Devise::_SignedMember"]], []], notes(files:, controllers:)
  end

  # A callback that runs after the guard runs before the action too: one
  # that signs the member out, or a block, which may, leaves nil.
  def test_a_later_callback_that_can_sign_out_takes_the_note_away
    later = Sigfactory::Facts::ActionCallback.new(method: "forget", only: %w[show], except: [], conditional: true)
    block = later.with(method: nil, only: nil)
    controllers = ->(callback) { [ORDERS_CONTROLLER.with(callbacks: [*ORDERS_CONTROLLER.callbacks, callback])] }

    assert_equal [[], []], notes(controllers: controllers.(later))
    assert_equal [[], []], notes(controllers: controllers.(block))
    assert_equal 2, notes(controllers: controllers.(later.with(method: "receipt"))).first.size
  end

def test_a_def_that_hands_self_to_other_code_takes_no_note
  logout = "class Logout\n  def initialize(controller) = @controller = controller\n  def run = @controller.sign_out(nil)\nend\n"
  ["Logout.new(self).run", "[self].each { _1.sign_out(current_member) }", "itself.sign_out current_member",
   "controller = self\n    controller.sign_out current_member", "tap { |c| Logout.new(c).run }"].each do |statement|
    orders = ORDERS.sub("  def show\n    receipt\n  end", "  def show\n    #{statement}\n    receipt\n  end")
    files = { "application.rb" => APPLICATION, "orders.rb" => orders, "logout.rb" => logout }

    refute_includes notes(files:).first.map { _1[1] }, 4, statement
  end
end

  def test_a_line_that_has_a_note_already_is_left
    assert_equal [[["orders.rb", 23, "::OrdersController & ::Sigfactory::Devise::_SignedMember"]], []],
                 notes(taken: { "orders.rb" => Set[4, 5] })
  end

  def test_a_call_after_sign_out_does_not_pass_the_guard_to_a_private_method
    text = ORDERS.sub("receipt\n    sign_out current_member", "sign_out current_member\n    receipt")
    files = { "application.rb" => APPLICATION, "orders.rb" => text }
    assert_equal [4], notes(files:).first.map { _1[1] }
  end

  def local(body)
    files = { "orders.rb" => "class OrdersController < ActionController::Base\n  def index\n#{body}\n  end\nend" }
    reads = []
    found, = Sigfactory::Guards.notes(files, [ORDERS_CONTROLLER], [GUARD], reads:)
    [found.map(&:line), reads.map(&:line)]
  end

  def test_one_def_note_must_fit_every_read
    ["current_member", "member_signed_in?", "current_member.present?"].each do |condition|
      assert_equal [[2], []], local("current_member.name if #{condition}")
    end
    assert_equal [[2], []], local("current_member.try(:email)\nreturn unless member_signed_in?\ncurrent_member.name")
    ["current_member&.email", "current_member.presence", "current_member.try { |m| m.email }",
     "saved = current_member.nil?", "current_member.email"].each do |read|
      assert_equal [[], [3]], local("#{read}\ncurrent_member.name if member_signed_in?"), read
    end
    ["sign_out", "@current_member = nil", "bypass_sign_in", "yield"].each do |clear|
      assert_equal [[], [5]], local("return unless member_signed_in?\n#{clear}\ncurrent_member.name"), clear
    end
  end

  def test_return_from_a_wrapper_still_reaches_the_action
    callback = ORDERS_CONTROLLER.callbacks.first.with(method: "require_member", only: %w[show])
    controller = ORDERS_CONTROLLER.with(callbacks: [callback])
    ["return if current_member", "return unless current_member"].each do |condition|
      wrapper = "  def require_member\n    #{condition}\n    authenticate_member!\n  end\n"
      files = { "application.rb" => APPLICATION.sub("class ApplicationController < ActionController::Base\n") { _1 + wrapper },
                "orders.rb" => ORDERS }
      found, = notes(files:, controllers: [controller])
      assert_equal condition == "return if current_member", found.any? { _1[1] == 4 }, condition
    end
  end
end
