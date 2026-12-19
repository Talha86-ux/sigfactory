# ActionMailer::Base#headers returns the message when given nil or false,
# the argument itself when given ActionController::Parameters, and a Hash
# only when given a Hash, so an argument the checker leaves untyped must
# not reach the Hash overload's result. Each value is what a run of Action
# Mailer 8.1 showed: h_arg called with nil, h_params with params[:extra]
# set to a hash, which a mailer's params hand back as Parameters.
# [name, nil, run-time value, target]
MESSAGE = %w[Mail::Message ActiveSupport::Dependencies::RequireDependency Object ActiveSupport::Tryable Kernel BasicObject].freeze
PARAMETERS = %w[
  ActionController::Parameters ActiveSupport::DeepMergeable ActiveSupport::Dependencies::RequireDependency
  Object ActiveSupport::Tryable Kernel BasicObject
].freeze
SHOP = {
  "insert" => [
    ["app/mailers/receipt_mailer.rb", "  private\n", <<~RUBY.gsub(/^(?=.)/, "  ")]
      def h_arg(given)
        headers(given)
      end

      def h_params
        headers(params[:extra])
      end

    RUBY
  ]
}.freeze
CASES = [
  ["h_arg an untyped argument", nil, "Instance[#{MESSAGE.inspect}]", "ReceiptMailer#h_arg"],
  ["h_params a params value", nil, "Instance[#{PARAMETERS.inspect}]", "ReceiptMailer#h_params"]
].freeze
