# frozen_string_literal: true

# Check call sites in a shop controller. A private reader cannot rely
# on a test in one caller if another path can sign out first.
require "test_helper"
require "hegel"
require "sigfactory/guards"

class GuardSitesTest < Minitest::Test
  include Hegel::Syntax::Methods

  GUARD = Sigfactory::Guards::Guard.new(callback: "authenticate_member!", reader: "current_member", test: "member_signed_in?",
    type: "::Sigfactory::Guards::_Member", clears: ["sign_out"], kept: "@current_member", library: true, owner: "Shop::Helpers")

  def test_every_path_to_a_private_method_must_hold
    Hegel.test(test_cases: 80, seed: 19) do |tc|
      calls = tc.draw(arrays(sampled_from(["receipt if member_signed_in?", "receipt if current_member",
        "receipt", "send(:receipt)", "if current_member; sign_out; receipt; end",
        "if current_member; @current_member = nil; receipt; end"]), min_size: 1, max_size: 4))
      methods = calls.each_with_index.map { |call, i| "def show_#{i}; #{call}; end" }
      text = <<~RUBY
        class OrdersController < ActionController::Base
          #{methods.join("\n")}
          private
          def receipt
            current_member.email
          end
        end
      RUBY
      notes, = Sigfactory::Guards.notes({ "orders.rb" => text }, [], [GUARD])
      assert_equal calls.all? { _1.start_with?("receipt if") }, notes.any? { _1.line == calls.length + 3 }, calls.inspect
    end
  end
end
