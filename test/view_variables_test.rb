# frozen_string_literal: true

require "test_helper"
require "hegel"
require "sigfactory/view_variables"

# The type of an instance variable a template reads, from the type decided
# for the controllers that render the template, on a made-up parcels
# controller and the shop's mailer: a write before every render gives the
# controller's type, and each render the text does not settle, or one that
# can come before a write, keeps the variable untyped with the reason.
class ViewVariablesTest < Minitest::Test
  include Hegel::Syntax::Methods
  VIEW = "::Sigfactory::Views::ParcelsController"
  LEFT = "so sigfactory leaves it untyped"
  NILABLE = "it can be nil (`::Parcel | nil`), and the checker does not narrow it after a test in a template, #{LEFT}"

  PARCELS = <<~RUBY
    class ParcelsController < ApplicationController
      before_action :find_parcel, only: [:edit]

      def show
        @parcel = Parcel.find(params[:id])
      end

      def index
        @parcels = Parcel.all
      end

      def edit
      end

      def update
        @parcel = Parcel.find(params[:id])
        render :edit
      end

      private

      def find_parcel
        @parcel = Parcel.find(params[:id])
      end
    end
  RUBY

  def place(text, name)
    line = text.lines.index { _1.match?(/def #{name}\b/) } or raise name
    Sigfactory::Facts::Place.new(path: "app/controllers/parcels_controller.rb", line: line + 1)
  end

  def controller(text, actions, callbacks = [Sigfactory::Facts::ActionCallback.new(method: "find_parcel", only: ["edit"], except: [], conditional: false)])
    names = text.scan(/def (\w+)/).flatten
    Sigfactory::Facts::Controller.new(name: "::ParcelsController", actions:, callbacks:, defined: names.to_h { [_1, place(text, _1)] })
  end

  def template(path, code, owners: ["::ParcelsController"], rendered_by: nil)
    Sigfactory::Facts::Template.new(default_render: [], path:, handler: "erb", format: "html", owner: owners.first, owners:, rendered_by:, locals: nil, undeclared_locals: nil,
                                    streamed: nil, unrendered: nil, code:, unread: nil)
  end

  def facts(controllers)
    view = Sigfactory::Facts::View.new(owner: "::ParcelsController", helpers: [], helper_methods: [])
    Shop.facts.with(controllers: [*Shop.facts.controllers, *controllers], views: [*Shop.facts.views, view])
  end

  def row(type, owner: "::ParcelsController", name: "@parcel", reason: nil)
    Sigfactory::Results::Variable.new(owner:, name:, type:, reason:)
  end

  def decide(templates, text: PARCELS, actions: %w[show index edit update], rows: [row("::Parcel")], controllers: nil, files: {}, writes: [])
    controllers ||= [controller(text, actions)]
    texts = { "app/controllers/parcels_controller.rb" => text, **files }
    Sigfactory::ViewVariables.decide(texts, facts(controllers), templates, rows, writes).to_h { [[_1.owner, _1.name], [_1.type, _1.reason]] }
  end

  def test_a_template_its_action_writes_before_its_end_reads_the_controllers_type
    found = decide([template("app/views/parcels/show.html.erb", "@parcel.weight\n")])

    assert_equal ["::Parcel", nil], found.fetch([VIEW, "@parcel"])
  end

  def test_a_before_action_and_a_render_after_a_write_both_count
    found = decide([template("app/views/parcels/edit.html.erb", "@parcel.weight\n")])

    assert_equal ["::Parcel", nil], found.fetch([VIEW, "@parcel"])
  end

  def test_a_return_to_the_action_needs_a_write
    page = template("app/views/parcels/edit.html.erb", "@parcel.weight")
    write = "@parcel = Parcel.find(params[:id])"
    Hegel.test(test_cases: 32, seed: 7) do |tc|
      helper = tc.draw(booleans)
      written = tc.draw(booleans)
      other = tc.draw(booleans)
      body = [written ? write : nil, "return if closed?", written ? nil : write, other ? "render :show" : nil].compact
      body.unshift("load_item", "end", "def load_item") if helper
      text = PARCELS.sub("def find_parcel\n    #{write}", "def find_parcel\n    #{body.join("\n    ")}")
      found = decide([page], text:)
      assert_equal written, found.fetch([VIEW, "@parcel"]).first == "::Parcel", text
    end
  end

  def test_the_callback_write_must_come_from_the_method_rails_found
    page = template("app/views/parcels/edit.html.erb", "@parcel.weight")
    current = controller(PARCELS, %w[edit update])
    places = current.defined.merge("find_parcel" => place(PARCELS, "index"))
    found = decide([page], controllers: [current.with(defined: places)])
    assert_nil found.fetch([VIEW, "@parcel"]).first
  end

  def test_an_action_that_ends_with_no_write_keeps_it_untyped
    found = decide([template("app/views/parcels/index.html.erb", "@parcel.weight\n")])

    assert_equal [nil, "ParcelsController#index can end before it writes @parcel, #{LEFT}"], found.fetch([VIEW, "@parcel"])
  end

  def test_a_render_before_the_write_keeps_it_untyped
    text = PARCELS.sub("    @parcel = Parcel.find(params[:id])\n    render :edit\n", "    render :edit\n    @parcel = Parcel.find(params[:id])\n")
    found = decide([template("app/views/parcels/edit.html.erb", "@parcel.weight\n")], text:)
    line = text.lines.index { _1.include?("render :edit") } + 1

    assert_equal [nil, "app/controllers/parcels_controller.rb:#{line} renders before ParcelsController#update writes @parcel, #{LEFT}"], found.fetch([VIEW, "@parcel"])
  end

  def test_a_return_before_the_write_counts_only_when_it_redirects
    guarded = PARCELS.sub("  def show\n", "  def show\n    return redirect_to(root_path) unless params[:id]\n")
    bare = PARCELS.sub("  def show\n", "  def show\n    return unless params[:id]\n")
    show = [template("app/views/parcels/show.html.erb", "@parcel.weight\n")]

    assert_equal ["::Parcel", nil], decide(show, text: guarded).fetch([VIEW, "@parcel"])
    assert_equal [nil, "app/controllers/parcels_controller.rb:5 returns before ParcelsController#show writes @parcel, #{LEFT}"],
                 decide(show, text: bare).fetch([VIEW, "@parcel"])
  end

# A return of head ends the request only as Action Controller defines
# head; one the app defines may return nil, and Rails then renders the
# template, which reads the variable before the write.
def test_a_return_of_a_halting_call_the_app_defines_needs_a_write
  headed = PARCELS.sub("  def show\n", "  def head(*) = nil\n\n  def show\n    return head(:ok) unless params[:id]\n")
  show = [template("app/views/parcels/show.html.erb", "@parcel.weight\n")]
  assert_match(/returns before ParcelsController#show writes @parcel, #{LEFT}\z/, decide(show, text: headed).fetch([VIEW, "@parcel"]).last)
  kept = PARCELS.sub("  def show\n", "  def show\n    return head(:ok) unless params[:id]\n")
  assert_equal ["::Parcel", nil], decide(show, text: kept).fetch([VIEW, "@parcel"])
end

  def test_a_return_of_a_halting_call_defined_without_a_def_needs_a_write
    show = [template("app/views/parcels/show.html.erb", "@parcel.weight\n")]
    ["define_method(\"head\") { |*| nil }", "attr_reader :head"].each do |line|
      headed = PARCELS.sub("  def show\n", "  #{line}\n\n  def show\n    return head(:ok) unless params[:id]\n")
      assert_match(/returns before ParcelsController#show writes @parcel, #{LEFT}\z/, decide(show, text: headed).fetch([VIEW, "@parcel"]).last, line)
    end
  end

  def test_a_render_the_text_does_not_name_keeps_every_page_untyped
    text = PARCELS.sub("    render :edit\n", "    render params[:view]\n")
    found = decide([template("app/views/parcels/show.html.erb", "@parcel.weight\n")], text:)

    assert_match(/renders a template the text does not name, #{LEFT}\z/, found.fetch([VIEW, "@parcel"]).last)
  end

  def test_a_render_outside_an_action_keeps_it_untyped
    text = PARCELS.sub("  def find_parcel\n", "  def missing\n    render :show\n  end\n\n  def find_parcel\n")
    found = decide([template("app/views/parcels/show.html.erb", "@parcel.weight\n")], text:)

    assert_match(/renders app\/views\/parcels\/show.html.erb outside an action of ParcelsController, #{LEFT}\z/, found.fetch([VIEW, "@parcel"]).last)
  end

  def test_a_partial_takes_the_views_of_the_templates_that_render_it
    show = template("app/views/parcels/show.html.erb", "render \"row\"\n")
    row = template("app/views/parcels/_row.html.erb", "@parcel.weight\n", rendered_by: ["app/views/parcels/show.html.erb"])
    from_code = template("app/views/parcels/_row.html.erb", "@parcel.weight\n", rendered_by: ["::ParcelsController"])
    unknown = template("app/views/parcels/_row.html.erb", "@parcel.weight\n")

    assert_equal ["::Parcel", nil], decide([show, row]).fetch([VIEW, "@parcel"])
    assert_equal [nil, "ParcelsController renders app/views/parcels/_row.html.erb from its code, #{LEFT}"], decide([show, from_code]).fetch([VIEW, "@parcel"])
    assert_equal [nil, "a render sigfactory cannot read may run app/views/parcels/_row.html.erb, #{LEFT}"], decide([show, unknown]).fetch([VIEW, "@parcel"])
  end

  def test_a_variable_a_template_writes_or_the_controller_leaves_untyped_stays_untyped
    show = template("app/views/parcels/show.html.erb", "@parcel.weight\n")
    writing = template("app/views/parcels/edit.html.erb", "@parcel = nil\n")

    assert_equal [nil, "a template writes it too, #{LEFT}"], decide([show, writing]).fetch([VIEW, "@parcel"])
    assert_equal [nil, "ParcelsController leaves @parcel untyped, #{LEFT}"],
                 decide([show], rows: [row(nil, reason: "why")]).fetch([VIEW, "@parcel"])
    assert_equal [nil, "ParcelsController never writes it, #{LEFT}"], decide([show], rows: []).fetch([VIEW, "@parcel"])
  end

def write(type, line: 4)
  Sigfactory::Results::Assignment.new(path: "app/controllers/parcels_controller.rb", line:, owner: "::ParcelsController", name: "@parcel", type:,
                                      within: "show", singleton: false)
end

def test_the_view_drops_the_nil_of_a_read_before_any_write
  show = [template("app/views/parcels/show.html.erb", "@parcel.weight\n")]

  assert_equal ["::Parcel", nil], decide(show, rows: [row("::Parcel | nil")], writes: [write("::Parcel")]).fetch([VIEW, "@parcel"])
end

def test_a_value_that_can_be_nil_stays_untyped
  show = [template("app/views/parcels/show.html.erb", "@parcel.weight\n")]
  rows = [row("::Parcel | nil")]

  assert_equal [nil, NILABLE], decide(show, rows:, writes: [write("::Parcel"), write("::Parcel?", line: 9)]).fetch([VIEW, "@parcel"])
  assert_equal [nil, NILABLE], decide(show, rows:).fetch([VIEW, "@parcel"])
end

  def test_a_mailer_renders_at_mail
    mailer = <<~RUBY
      class ReceiptMailer < ActionMailer::Base
        def receipt(order)
          @order = order
          mail(to: order.email)
        end

        def order_mention(order)
          mail(to: order.email)
          @order = order
        end
      end
    RUBY
    view = "::Sigfactory::Views::ReceiptMailer"
    rows = [row("::Order", owner: "::ReceiptMailer", name: "@order")]
    receipt = template("app/views/receipt_mailer/receipt.html.erb", "@order.number\n", owners: ["::ReceiptMailer"])
    mention = template("app/views/receipt_mailer/order_mention.html.erb", "@order.number\n", owners: ["::ReceiptMailer"])
    files = { "app/mailers/receipt_mailer.rb" => mailer }

    assert_equal ["::Order", nil], decide([receipt], rows:, files:).fetch([view, "@order"])
    assert_equal [nil, "app/mailers/receipt_mailer.rb:8 renders before ReceiptMailer#order_mention writes @order, #{LEFT}"],
                 decide([receipt, mention], rows:, files:).fetch([view, "@order"])
  end
end
