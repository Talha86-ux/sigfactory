# frozen_string_literal: true

require_relative "test_helper"

# The constants an app sets at the top outside the one its file's name
# says: Zeitwerk does not expect them, yet the booted app has them. The
# checker called each unknown, although the code that names them runs.
class TopConstantsTest < Minitest::Test
  PROBE = <<~RUBY
    class Probe
      def run
        raise CouponExpired if COUPON_LIMIT > LIMIT_FROM_SIG
        SHOP_BUILD.size
      rescue NoSuchError
        nil
      end
    end
  RUBY

  def test_a_class_or_a_value_set_at_the_top_by_the_app_is_declared
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      coupon = File.join(dir, "app/models/coupon.rb")
      File.write(coupon, "class CouponExpired < StandardError; end\n\nCOUPON_LIMIT = 3\nLIMIT_FROM_SIG = 2\n\n#{File.read(coupon)}")
      File.write(File.join(dir, "config/initializers/build.rb"), "SHOP_BUILD = ENV.fetch(\"BUILD\", \"local\")\n")
      File.write(File.join(dir, "app/models/probe.rb"), PROBE)
      File.write(File.join(dir, "sig/limits.rbs"), "LIMIT_FROM_SIG: Integer\n")
      _, out, = Shop.sigfactory(dir, "check", "--no-baseline")
      assert_equal ["app/models/probe.rb:5:9: [warning] Cannot find the declaration of constant: `NoSuchError`\n"],
                   out.lines.grep(/probe\.rb|coupon\.rb/), out

      assert_equal "class ::CouponExpired < ::StandardError\nend\n", File.read(File.join(dir, "sig/sigfactory/coupon_expired.rbs")).lines.drop(1).join
      assert_equal "::COUPON_LIMIT: untyped\n::SHOP_BUILD: untyped\n", File.read(File.join(dir, "sig/sigfactory/_constants.rbs")).lines.drop(1).join
    end
  end
end
