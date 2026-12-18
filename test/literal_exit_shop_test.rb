# frozen_string_literal: true
# A discarded overload choice cannot change a subsequent unconditional
# result. A local that escapes the choice must still be left unknown.
require_relative "test_helper"

class LiteralExitShopTest < Minitest::Test
  def test_independent_literal
    old = ENV["SIGFACTORY_LITERAL_EXIT"]
    checker = ENV["SIGFACTORY_CHECKER"]
    skip unless Sigfactory::ScarpProject.available?
    ENV["SIGFACTORY_CHECKER"] = "scarp"
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      File.write(File.join(dir, Sigfactory::Init::CONFIG), "\nSigfactory.types_from_bodies = true\n", mode: "a")
      config = File.join(dir, "config/application.rb")
      File.write(config, File.read(config).sub('require "rails"', "require \"rails\"\nrequire \"action_controller/railtie\""))
      FileUtils.mkdir_p(File.join(dir, "app/controllers"))
      File.write(File.join(dir, "app/controllers/messages_controller.rb"), <<~'APP')
        class MessagesController < ActionController::Base
          def render_to_body(*)
            ["x"]
          end

          def label
            count = Integer("1", exception: params[:strict])
            "inbox/#{count}"
          end

          def fixed
            Integer("1", exception: params[:strict])
            "fixed"
          end

          def earlier(value)
            Integer("1", exception: params[:strict])
            return value if params[:other]
            "fixed"
          end

          def ordinal
            Integer("1", exception: params[:strict])
            42
          end

          def fraction
            Integer("1", exception: params[:strict])
            0.5
          end

          def marker
            Integer("1", exception: params[:strict])
            :ready
          end

          def publish
            count = Integer("1", exception: params[:strict])
            redirect_to "/inbox/#{count}"
          end

          def preview
            count = Integer("1", exception: params[:strict])
            render "inbox/#{count}"
          end

          def count
            value = Integer("1", exception: params[:strict])
            value
          end

          def rejected(value)
            count = Integer("1", exception: params[:strict])
            return value if params[:other]
            redirect_to "/inbox/#{count}"
          end

          private

          def _extract_redirect_to_status(*)
            "302"
          end
        end
      APP
      arms = %w[0 1 0].map do |mode|
        ENV["SIGFACTORY_LITERAL_EXIT"] = mode
        status, out, err = Shop.sigfactory(dir, "rbs")
        assert_equal 0, status, out + err
        text = File.read(File.join(dir, "sig/sigfactory/messages_controller.rbs"))
        assert_match(/def earlier: .* -> untyped$/, text)
        assert_match(/def count: .* -> untyped$/, text)
        assert_match(/def rejected: .* -> untyped$/, text)
        text
      end
      %w[label fixed].each do |name|
        assert_match(/def #{name}: .* -> untyped$/, arms.first)
        assert_match(/def #{name}: .* -> ::String$/, arms[1])
      end
      { ordinal: "Integer", fraction: "Float", marker: "Symbol" }.each do |name, type|
        assert_match(/def #{name}: .* -> untyped$/, arms.first)
        assert_match(/def #{name}: .* -> ::#{type}$/, arms[1])
      end
      assert_equal arms.first, arms.last
      assert_match(/def preview: .* -> untyped$/, arms.first)
      assert_match(/def preview: .* -> untyped$/, arms[1])
      assert_match(/def publish: .* -> untyped$/, arms.first)
      assert_match(/def publish: .* -> untyped$/, arms[1])
    end
  ensure
    ENV["SIGFACTORY_LITERAL_EXIT"] = old
    ENV["SIGFACTORY_CHECKER"] = checker
  end
end
