# frozen_string_literal: true

require "test_helper"

# The templates of a booted copy of the shop, as Reflect answers them: each
# compiled by its handler without a render, with the template's lines, the
# class whose views it is, and the text of its strict locals; a template
# whose handler fails is kept with the reason, and a file no handler reads
# is no template.
class TemplatesTest < Minitest::Test
  VIEWS = {
    "app/views/layouts/mailer.html.erb" => <<~ERB,
      <html>
        <body>
          <h1><%= store_name %></h1>
          <%= yield %>
        </body>
      </html>
    ERB
    "app/views/receipt_mailer/receipt.html.erb" => <<~ERB,
      <p><%= order_mention(@order) %></p>
      <%= render "orders/line", order: @order, note: nil %>
      <% @order.line_items.each do |item| %>
        <%= item.quantity %>
      <% end %>
    ERB
    "app/views/orders/_line.html.erb" => <<~ERB,
      <%# locals: (order:, note: nil) %>
      <span><%= order.number %></span>
      <%= note&.upcase %>
    ERB
    "app/views/receipt_mailer/receipt.text.broken" => "anything\n",
    "app/views/receipt_mailer/logo.svg" => "<svg/>\n",
    "config/initializers/broken_handler.rb" => <<~RUBY
      ActiveSupport.on_load(:action_view) do
        ActionView::Template.register_template_handler(:broken, ->(_template, _source) { raise ArgumentError, "this handler compiles nothing" })
      end
    RUBY
  }.freeze

  def setup = Shop.require!(self)

  def test_each_template_is_compiled_without_a_render
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      VIEWS.each do |path, text|
        FileUtils.mkdir_p(File.dirname(File.join(dir, path)))
        File.write(File.join(dir, path), text)
      end
      status, out, err = Shop.sigfactory(dir, "facts", "--json")
      assert_equal [0, ""], [status, err]
      facts = JSON.parse(out)
      templates = facts.fetch("templates").to_h { [_1.fetch("path"), _1] }

      assert_equal %w[app/views/layouts/mailer.html.erb app/views/orders/_line.html.erb app/views/receipt_mailer/receipt.html.erb app/views/receipt_mailer/receipt.text.broken],
                   templates.keys
      assert_includes facts.dig("inputs", "patterns"), "app/views/**/*"

      receipt = templates.fetch("app/views/receipt_mailer/receipt.html.erb")
      assert_equal({ "handler" => "erb", "format" => "html", "owner" => "::ReceiptMailer", "locals" => nil, "unread" => nil },
                   receipt.slice("handler", "format", "owner", "locals", "unread"))
      # The Ruby keeps the template's lines.
      lines = receipt.fetch("code").lines
      assert_includes lines[0], "order_mention(@order)"
      assert_includes lines[2], "@order.line_items.each"
      assert_includes lines[3], "item.quantity"

      line = templates.fetch("app/views/orders/_line.html.erb")
      assert_equal ["order:, note: nil", nil], line.values_at("locals", "owner")
      assert_includes line.fetch("code").lines[1], "order.number"

      assert_nil templates.fetch("app/views/layouts/mailer.html.erb").fetch("owner")

      broken = templates.fetch("app/views/receipt_mailer/receipt.text.broken")
      assert_equal [nil, "its handler (broken) raised ArgumentError: this handler compiles nothing"], broken.values_at("code", "unread")
    end
  end
end
