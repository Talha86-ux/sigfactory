# frozen_string_literal: true

# What the core extension contract writes on a made-up run, and that it
# writes nothing when no conformance ran or when its conformance found
# other files loaded than the ones it stands on.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "core_ext"

class CoreExtTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Parcel\nend\n"

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no conformance ran" }], written("core_ext", text: BEFORE)
  end

  def test_other_loaded_files_leave_the_signatures_as_they_are
    reason = "lib/active_support/core_ext/object/blank.rb of activesupport-0.0.0 differs from the locked archive"
    assert_equal [BEFORE, { unresolved: reason }], written("core_ext", text: BEFORE, observations: { unresolved: reason })
  end

  def test_a_relation_interface_gets_blank_and_present
    signature = "interface ::Parcel::_Query\n  def where: () -> ::Parcel::_Query\nend\n"
    assert_equal "interface ::Parcel::_Query\n  def blank?: () -> bool\n  def present?: () -> bool\n  def where: () -> ::Parcel::_Query\nend\n",
      Contracts::CoreExt.relations(signature)
  end

  def test_an_interface_that_has_blank_stays_as_it_is
    signature = "interface ::Parcel::_Query\n  def blank?: () -> bool\nend\n"
    assert_equal signature, Contracts::CoreExt.relations(signature)
  end

  ZONE = "lib/active_support/time_with_zone.rb"
  CALCULATIONS = "lib/active_support/core_ext/time/calculations.rb"

  def zoned_text(readers, minus, compare = nil)
    sources = { ZONE => { zoned_readers: readers }, CALCULATIONS => { time_minus: minus, time_compare: compare } }
    text, = written("core_ext", text: BEFORE, sources:, seen: Contracts::CoreExt::SEEN)
    text
  end

  def test_a_time_with_zone_gets_the_readers_its_loop_defines
    text = zoned_text(%w[year month day], Contracts::CoreExt::MINUS)
    assert_includes text, "class ::ActiveSupport::TimeWithZone\n  def month: () -> ::Integer\nend\n"
    assert_includes text, "class ::ActiveSupport::TimeWithZone\n  def day: () -> ::Integer\nend\n"
    refute_includes text, "def year:"
    assert_includes text, "  def -: (::Time | ::ActiveSupport::TimeWithZone) -> ::Float\nend\n"
    assert_includes text, "class ::Time\n  def -: (::Time | ::ActiveSupport::TimeWithZone) -> ::Float\n      | ...\nend\n"
    assert_includes text, "  def between?: (::Time | ::ActiveSupport::TimeWithZone, ::Time | ::ActiveSupport::TimeWithZone) -> bool\n"
  end

  def test_without_the_loop_and_the_aliases_month_and_time_minus_stay_out
    text = zoned_text([], nil)
    refute_includes text, "def month:"
    refute_includes text, "class ::Time\n  def -:"
    assert_includes text, "  def httpdate: () -> ::String\n"
    assert_includes text, "  def strftime: (::String) -> ::String\n"
  end

  def test_the_loop_is_read_only_when_each_reader_calls_the_same_name_on_the_time
    loop = <<~'SOURCE'
      class TimeWithZone
        %w(month day).each do |name|
          class_eval <<-EOV, __FILE__, __LINE__ + 1
            def #{name}    # def month
              time.#{name} #   time.month
            end            # end
          EOV
        end
      end
    SOURCE
    assert_equal %w[month day], Contracts::CoreExt.zoned_readers(Prism.parse(loop).value)
    assert_equal [], Contracts::CoreExt.zoned_readers(Prism.parse(loop.sub("time.\#{name}", "utc.\#{name}")).value)
  end

  def test_time_minus_is_read_from_the_order_of_the_aliases
    aliases = <<~SOURCE
      class Time
        alias_method :minus_without_duration, :-
        alias_method :-, :minus_with_duration
        alias_method :minus_without_coercion, :-
        alias_method :-, :minus_with_coercion
      end
    SOURCE
    assert_equal Contracts::CoreExt::MINUS, Contracts::CoreExt.time_minus(Prism.parse(aliases).value)
    swapped = aliases.lines.values_at(0, 3, 4, 1, 2, 5).join
    assert_nil Contracts::CoreExt.time_minus(Prism.parse(swapped).value)
  end

  def test_a_time_takes_a_time_with_zone_in_a_comparison_only_after_the_wrapper
    text = zoned_text([], nil, Contracts::CoreExt::COMPARE)
    %w[< <= > >=].each do |operator|
      assert_includes text, "class ::Time\n  def #{operator}: (::Time | ::ActiveSupport::TimeWithZone) -> bool\n      | ...\nend\n"
    end
    refute_includes zoned_text([], nil), "class ::Time\n  def <:"
  end

  def test_time_compare_is_read_from_the_order_of_the_aliases
    aliases = <<~SOURCE
      class Time
        alias_method :compare_without_coercion, :<=>
        alias_method :<=>, :compare_with_coercion
      end
    SOURCE
    assert_equal Contracts::CoreExt::COMPARE, Contracts::CoreExt.time_compare(Prism.parse(aliases).value)
    swapped = aliases.lines.values_at(0, 2, 1, 3).join
    assert_nil Contracts::CoreExt.time_compare(Prism.parse(swapped).value)
  end

  STRINGS = "lib/active_support/core_ext/string/starts_ends_with.rb"
  TRY = "lib/active_support/core_ext/object/try.rb"

  def called_text(aliases, tryable)
    sources = { ZONE => { zoned_readers: [] }, CALCULATIONS => { time_minus: nil }, STRINGS => { string_aliases: aliases },
      TRY => { tryable: } }
    text, = written("core_ext", text: BEFORE, sources:, seen: Contracts::CoreExt::SEEN)
    text
  end

  def test_the_string_aliases_and_try_follow_the_locked_files
    text = called_text([%w[starts_with? start_with?], %w[ends_with? end_with?]], true)
    assert_includes text, "class ::String\n  alias starts_with? start_with?\nend\n"
    assert_includes text, "class ::String\n  alias ends_with? end_with?\nend\n"
    assert_includes text, "class ::NilClass\n  def try: (*untyped) ?{ (*untyped) -> untyped } -> nil\nend\n"
    assert_includes text, "class ::Hash[unchecked out K, unchecked out V]\n  def compact_blank: () -> ::Hash[K, V]\nend\n"
    text = called_text([%w[starts_with? end_with?]], false)
    refute_includes text, "alias starts_with?"
    refute_includes text, "def try:"
  end

  def test_a_method_the_signatures_declare_is_not_declared_again
    methods = { ["::Object", :instance, "present?"] => true }
    assert_equal "", Contracts::CoreExt.reopen(methods, "::Object", ["def present?: () -> bool"])
    assert_equal "class ::Object\n  def blank?: () -> bool\nend\n", Contracts::CoreExt.reopen(methods, "::Object", ["def blank?: () -> bool"])
  end
end
