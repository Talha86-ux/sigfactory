# frozen_string_literal: true

require "test_helper"
require "sigfactory/reassigned"

# Which defs read a local that is written again where the checker does not
# follow the write: in a block, a lambda, a loop, a rescue, an ensure, or a
# begin that a retry runs again.
class ReassignedTest < Minitest::Test
  def defs(text) = Sigfactory::Reassigned.defs(text)

  def test_a_local_written_again_in_a_block_counts
    assert_equal [1], defs(<<~RUBY)
      def last(items)
        found = nil
        items.each { |item| found = item }
        found
      end
    RUBY
  end

  def test_a_value_built_from_such_a_local_counts_too
    assert_equal [1], defs(<<~RUBY)
      def counted(items)
        count = 0
        items.each { count += 1 }
        [count]
      end
    RUBY
  end

  def test_a_loop_a_lambda_a_rescue_an_ensure_and_a_retry_count
    assert_equal [1, 6, 11, 20, 25], defs(<<~RUBY)
      def looped
        line = nil
        while (line = gets); end
        line
      end
      def called
        value = nil
        set = -> { value = 1 }
        value
      end
      def rescued
        value = 1
        begin
          risky
        rescue
          value = "failed"
        end
        value
      end
      def ensured
        value = 1
        begin; risky; ensure; value = 2; end
        value
      end
      def retried
        tries = 0
        begin
          tries = tries + 1
          risky
        rescue
          retry
        end
        tries
      end
    RUBY
  end

  def test_a_branch_a_block_local_a_block_parameter_and_an_unread_local_do_not_count
    assert_empty defs(<<~RUBY)
      def branched(flag)
        value = nil
        value = 1 if flag
        value
      end
      def local(items)
        items.each { |item| seen = item; seen }
      end
      def shadowed(items)
        value = nil
        items.each { |value| value = 1 }
        value
      end
      def unread(items)
        value = nil
        items.each { |item| value = item }
        nil
      end
    RUBY
  end

  def test_a_def_inside_a_def_or_a_class_is_its_own
    assert_equal [3], defs(<<~RUBY)
      def outer(items)
        value = nil
        def inner(items)
          value = nil
          items.each { |item| value = item }
          value
        end
        value
      end
    RUBY
  end
  # The writes of a local the checker typed settle it when each later one
  # is at the first one's type or a member of it, in a def with nothing
  # reported.
  def test_typed_writes_at_the_first_type_settle_a_local
    text = <<~RUBY
      def joined(items)
        text = ""
        items.each { |item| text += item }
        text
      end
    RUBY
    check = Sigfactory::Reassigned.scan(text).checks.fetch(0)
    assert_equal ["text", 2, 2], [check.name, check.first.line, check.first.column]
    assert_equal [[3, 22]], check.again.map { [_1.line, _1.column] }
    write = ->(line, column, type) { [[line, column], Sigfactory::Reassigned::LocalWrite.new(path: "a.rb", line:, column:, name: "text", type:)] }
    followed = ->(later, reported = Set.new) { Sigfactory::Reassigned.followed([check], [write.(2, 2, "(::String | nil)"), write.(3, 22, later)].to_h, reported) }
    assert_equal [check], followed.("::String")
    assert_empty followed.("::Integer")
    assert_empty followed.("untyped")
    assert_empty followed.("::String", Set[3])
  end

  # A target among the writes, or a first write in a block, leaves no
  # first write to settle the local.
  def test_other_shapes_have_no_first_write
    firsts = Sigfactory::Reassigned.scan(<<~RUBY).checks.map { [_1.name, _1.first.nil?] }
      def inner(items)
        a = 0 while items.pop
        a = 1
        items.each { |item| a = item }
        a
      end
      def target(items)
        b = nil
        items.each { |item| b, _ = item }
        b
      end
    RUBY
    assert_equal [["a", true], ["b", true]], firsts
  end

  # The checker keeps a tested local at its narrowed type past a write in
  # a block, so a write at a member of the first type can leave the type
  # it reads: pick returns Integer where it holds "t".
  def test_a_local_a_condition_reads_has_no_first_write
    firsts = Sigfactory::Reassigned.scan(<<~RUBY).checks.map { [_1.name, _1.first.nil?] }
      def pick(xs, flag)
        x = flag ? 1 : "s"
        if x.is_a?(Integer)
          xs.each { |v| x = "t" }
          return x
        end
        0
      end
      def present(xs, y)
        w = y
        return "" unless w
        xs.each { |v| w = nil }
        w
      end
      def safe(xs, y)
        z = y
        xs.each { |v| z = nil }
        z&.size
      end
      def opened(xs)
        o = ""
        xs.each { |v| o = "a" }
        binding.local_variable_set(:o, 1)
        o
      end
      def plain(xs, flag)
        u = "" if flag
        xs.each { |v| u = "a" }
        u
      end
    RUBY
    assert_equal [["x", true], ["w", true], ["z", true], ["o", true], ["u", false]], firsts
  end

  # A later write the checker follows must hold the first write's type
  # exactly: the checker carries the last followed type into the block,
  # so `x = nil` after `x = name_or_nil` leaves nil where the block writes
  # a String.
  def test_a_later_followed_write_holds_the_first_type_exactly
    text = <<~RUBY
      def joined(name, items)
        text = name
        text = nil
        items.each { |item| text = item }
        text
      end
    RUBY
    check = Sigfactory::Reassigned.scan(text).checks.fetch(0)
    assert_equal [[3, 2]], check.same.map { [_1.line, _1.column] }
    assert_equal [[4, 22]], check.again.map { [_1.line, _1.column] }
    write = ->(line, column, type) { [[line, column], Sigfactory::Reassigned::LocalWrite.new(path: "a.rb", line:, column:, name: "text", type:)] }
    followed = ->(same) { Sigfactory::Reassigned.followed([check], [write.(2, 2, "(::String | nil)"), write.(3, 2, same), write.(4, 22, "::String")].to_h, Set.new) }
    assert_empty followed.("nil")
    assert_equal [check], followed.("(::String | nil)")
  end

  def test_members_split_a_union_at_its_top
    assert_equal ["::String", "::Array[::Integer | nil]", "nil"], Sigfactory::Reassigned.members("::String | ::Array[::Integer | nil] | nil")
    assert_equal ["::String", "nil"], Sigfactory::Reassigned.members("(::String | nil)")
    assert_equal ["(::String | nil)", "(::Integer | nil)"], Sigfactory::Reassigned.members("(::String | nil) | (::Integer | nil)")
  end

  # A local whose write the checker typed while a part of its value is
  # untyped counts wherever it is read, and only then.
  def test_a_loose_write_counts_where_the_local_is_read
    text = <<~RUBY
      def kept(item)
        h = { "v" => 3, "f" => item }
        send_it(h["f"])
        h
      end

      def unread(item)
        h = { "v" => 3, "f" => item }
        1
      end
    RUBY
    found = Sigfactory::Reassigned.loose(text, Set[[2, 2], [8, 2]])
    assert_equal [1], found.defs
    assert_equal Set[3], found.lines
    assert_empty Sigfactory::Reassigned.loose(text, Set.new).defs
  end
  # A copy holds what the loose local holds, and the checker gives it the
  # same smaller type, so a call that reads the copy counts too.
  def test_a_copy_of_a_loose_local_is_loose
    text = <<~RUBY
      def copied(item)
        data = { d: item, c: 1 }
        copy = data
        again = copy
        note(again)
        other = 1
        note(other)
      end
    RUBY
    found = Sigfactory::Reassigned.loose(text, Set[[2, 2]])
    assert_equal [1], found.defs
    assert_equal Set[5], found.lines
    assert_equal %i[data copy again].to_set, Sigfactory::Reassigned.copied(Prism.parse(text).value.statements.body.first.body, [:data]).to_set
  end
end
