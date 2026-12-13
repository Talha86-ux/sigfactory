# frozen_string_literal: true

require "minitest/autorun"
require_relative "portable_actions"

class PortableActionsTest < Minitest::Test
  def analyze(options = "", finder: "find_by!", extra: "", evidence: true)
    path = "app/controllers/items_controller.rb"
    text = <<~SOURCE
      class ApplicationController < ActionController::Base
      end
      class ItemsController < ApplicationController
        before_action :lookup#{options}
        def show
          @item.id
        end
        def index
        end
        #{extra}
        private
        def lookup
          @item = Item.#{finder}(id: 1)
        end
        def helper
          @item.id
        end
      end
    SOURCE
    files = { path => text.dup.freeze }
    models = { "Item" => { owner: "Item", columns: [{ name: "id", type: "Integer" }] } }
    copies, report = PortableActions.annotate(files, models, evidence)
    assert_equal text, files[path]
    assert_equal text.lines.size, copies[path].lines.size
    refute_match(/def helper #/, copies[path])
    report[:controllers].flat_map { _1[:entries].map { |entry| entry[:type] } }
  end

  def test_dispatch
    assert_equal %w[::Item ::Item], analyze
    assert_equal %w[::Item ::Item?], analyze(", only: :show")
    assert_equal %w[::Item? ::Item], analyze(", except: [:show]")
    assert_equal %w[::Item? ::Item?], analyze(finder: "find_by")
  end

  def test_reject_unsupported
    assert_empty analyze(", if: :ready?")
    assert_empty analyze(", only: actions")
    assert_empty analyze(", only: :index, except: :show")
    assert_empty analyze(extra: "skip_before_action :lookup")
    assert_empty analyze(extra: "def reset; @item ||= 1; end")
    assert_empty analyze(extra: "def reset; @item, @other = pair; end")
    assert_empty analyze(finder: "fetch")
    assert_empty analyze(evidence: nil)
  end
end
