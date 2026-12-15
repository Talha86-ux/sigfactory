# frozen_string_literal: true

# What the contract notes on a made-up items controller: the type of the
# instance variable at each action's def line, nil where the callback
# skips the action or the finder may give nil; no note for a controller
# it cannot read.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "actions"
# The probe measures the uses with the checker of the pipeline.
require_relative "../../../../application/portable"

class ActionsTest < Minitest::Test
  include Contracts::ContractCase

  PATH = "app/controllers/items_controller.rb"
  MODELS = [{ owner: "Item", columns: [{ name: "id", type: "Integer" }] }].freeze

  def source(options = "", finder: "find_by!", extra: "")
    <<~SOURCE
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
  end

  # The checked files with the contract's notes, and its report.
  def noted(text, sources: {})
    files = { PATH => text.dup.freeze }
    _, report = written("actions", files:, checked: files, report: { models: MODELS }, sources:)
    copies = Contracts.annotated(files, report.fetch(:annotations, []))
    assert_equal text, files[PATH]
    assert_equal text.lines.size, copies[PATH].lines.size
    refute_match(/def helper #/, copies[PATH])
    [copies[PATH], report]
  end

  def types(...) = noted(source(...)).last.fetch(:controllers).flat_map { _1[:entries].map { |entry| entry[:type] } }

  # The bytes that the stage gave before it moved into this folder.
  def test_the_notes_are_the_copy_of_the_stage
    assert_equal <<~NOTED, noted(source).first
      class ApplicationController < ActionController::Base
      end
      class ItemsController < ApplicationController
        before_action :lookup
        def show # @type ivar @item: ::Item
          @item.id
        end
        def index # @type ivar @item: ::Item
        end
      #{'  '}
        private
        def lookup
          @item = Item.find_by!(id: 1)
        end
        def helper
          @item.id
        end
      end
    NOTED
    copy, report = noted(source(", except: [:show]"))
    assert_includes copy, "  def show # @type ivar @item: ::Item?\n    @item.id\n  end\n  def index # @type ivar @item: ::Item\n"
    controller = report.fetch(:controllers).first
    assert_equal ["ItemsController", PATH, "lookup", "except", ["show"], "@item", 4, 13],
                 controller.values_at(:owner, :path, :setter, :mode, :names, :variable, :callback, :assignment)
  end

  def test_dispatch
    assert_equal %w[::Item ::Item], types
    assert_equal %w[::Item ::Item?], types(", only: :show")
    assert_equal %w[::Item? ::Item], types(", except: [:show]")
    assert_equal %w[::Item? ::Item?], types(finder: "find_by")
  end

  def test_reject_unsupported
    assert_empty types(", if: :ready?")
    assert_empty types(", only: actions")
    assert_empty types(", only: :index, except: :show")
    assert_empty types(extra: "skip_before_action :lookup")
    assert_empty types(extra: "def reset; @item ||= 1; end")
    assert_empty types(extra: "def reset; @item, @other = pair; end")
    assert_empty types(finder: "fetch")
  end

  # Each note's type is the one the checker reads, in a class of its own
  # and at its action in the controller with the notes; the one note that
  # may be nil is refused as the model alone. That is one use of
  # `examples` and one use in each action.
  def test_the_checker_reads_each_note_in_the_controller
    copy, report = noted(source(", only: :show"))
    assert_equal 3, Contracts::Actions.probe("class ::Item\n  def id: () -> ::Integer\nend\n", report, { PATH => copy })
  end
end
