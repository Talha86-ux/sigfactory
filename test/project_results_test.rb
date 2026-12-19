# frozen_string_literal: true

  require "test_helper"
  require "sigfactory/reassigned"

  # Project#results and Project#assignments answer with the types the checker
  # gave each checked def body, each return value, and each write to an
  # instance variable, from Steep and from scarp alike.
  class ProjectResultsTest < Minitest::Test
    def test_one_rejected_call_keeps_the_hold_in_either_order
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, "a.rb"), "def total; count; end\n")
        File.write(File.join(dir, "Steepfile"), "target :app do\n  check 'a.rb'\nend\n")
        project = Sigfactory::ScarpProject.new(dir)
        project.reading([])
        root = Steep::Source.new_parser.parse(Parser::Source::Buffer.new("a.rb", 1, source: File.read(File.join(dir, "a.rb"))))
        parents = project.send(:parents_of, root)
        typed = { "method_name" => "count", "kind" => "typed", "return_type" => "::Integer",
                  "start" => { "line" => 1, "column" => 11 }, "end" => { "line" => 1, "column" => 16 } }
        refused = typed.merge("kind" => "error")
        held = ->(*calls) {
          project.send(:body_ends_in, { "calls" => calls }, root, parents).last.include?([1, "total", false])
        }
        refute held.call(typed)
        assert held.call(typed, refused)
        assert held.call(refused, typed)
        assert held.call
        refute held.call(typed, refused.merge("method_name" => "other"))
      end
    end

    def test_partial_results
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, "app/models"))
        FileUtils.mkdir_p(File.join(dir, "sig"))
        File.write(File.join(dir, "Steepfile"), "target :app do\n  check 'app'\n  signature 'sig'\nend\n")
        File.write(File.join(dir, PATH), <<~CODE)
          class ProbeLoose
            def eigen(x)
              class << x; self; end
            end
            def looping(b)
              b ? 1 : loop { break "other" }
            end
            def self.superclass_metadata
              @superclass_metadata ||= superclass.respond_to?(:metadata) ? superclass.metadata : nil
            end
            def refused(b)
              b ? nil : choose("bad")
            end
            def copied(x, b)
              h = b ? choose("bad") : 1
              other = h
              return other if b
              nil
            end
            def early(x, b)
              return choose("bad") if b
              1
            end
            def prior
              @prior ||= 1
            end
            def falsey
              @flag &&= 1
            end
            def local(x)
              x ||= 1
              x
            end
            def each(&block)
              return enum_for(:each) unless block
              loop do
                yield @items.next
              end
              self
            end
            def fold(items)
              app = items.reverse.inject(1) { |a, e| e[a].tap { |x| x.freeze } }
              app
            end
            def copied_join(x,b)
              value = b ? x : 1
              other = value
              other
            end
            def restored(x,b)
              value = b ? x : 1
              copy = value
              value = 1
              value = copy
              value
            end
            def known_join(b)
              value = b ? "s" : 1
              other = value
              other
            end
            def state(x)
              @state ||= (x.value if x)
            end
            def matched(b, x)
              while b
                begin
                  break(x) if yield(x)
                ensure
                  b = false
                end
              end
            end
            def copied_loop(b)
              result = until b
                break 1, 2
              end
              result
            end
            def indirect(b, x)
              z = while b
                break x
              end
              y = z
              @other = y
              @group = (while b; break x; end)
              @branch = b ? (while b; break x; end) : 1
              @copy ||= z
              @independent = 2
              1
            end
            def forwarded_loop
              x = while true; break "s"; end
              consume(x, 2, key: x)
              @forwarded = x.itself
            end
            def sent_loop
              x = while true; break "s"; end
              x.itself
            end
            def nested_loop(b)
              while b
                [1].each { break 1 }
                break
              end
            end
            def discarded_loop(b)
              @loop_value = while b
                break 1
              end
              1
            end
            def known
              discarded = choose("bad")
              isolated = -> { return choose("bad") }
              { a: 1, b: 2 }
            end
          end
        CODE
        File.write(File.join(dir, "sig/probe_result.rbs"), <<~SIG)
          class ProbeLoose
            def eigen: (untyped) -> untyped
            def looping: (bool) -> untyped
            def self.superclass_metadata: () -> untyped
            def refused: (bool) -> untyped
            def choose: (Integer) -> Integer
            def consume: (untyped, Integer, key: untyped) -> void
            def copied: (untyped, bool) -> untyped
            def early: (untyped, bool) -> untyped
            @prior: (String | Integer)?
            @flag: (false | Integer)
            def prior: () -> untyped
            def falsey: () -> untyped
            def local: (untyped) -> untyped
            def each: () ?{ (untyped) -> untyped } -> untyped
            def fold: (Array[untyped]) -> untyped
            def copied_join: (untyped, bool) -> untyped
            def restored: (untyped, bool) -> untyped
            def known_join: (bool) -> untyped
            def state: (untyped) -> untyped
            def matched: (bool, untyped) { (untyped) -> bool } -> untyped
            def copied_loop: (bool) -> untyped
            def indirect: (bool, untyped) -> untyped
            def forwarded_loop: () -> untyped
            def sent_loop: () -> untyped
            def nested_loop: (bool) -> untyped
            def discarded_loop: (bool) -> untyped
            def known: () -> untyped
          end
        SIG
        checkers = [Sigfactory::Project]
        checkers << Sigfactory::ScarpProject if Sigfactory::ScarpProject.results_supported?
        checkers.each do |checker|
          project = checker.new(dir)
          project.reading([])
          rows = project.results([PATH])
          state = project.assignments([PATH]).find { _1.name == "@state" }
          assert_equal "untyped", state.type, checker.name
          loop_value = project.assignments([PATH]).find { _1.name == "@loop_value" }
          assert_equal "untyped", loop_value.type, checker.name
          writes = project.assignments([PATH]).to_h { |w| [w.name, w.type] }
          assert_equal ["untyped"] * 4, writes.values_at("@other", "@group", "@branch", "@copy"), checker.name
          assert_equal "untyped", writes["@forwarded"], checker.name
          consume = project.calls([PATH]).find { _1.name == "consume" }
          assert_equal ["untyped", "::Integer"], consume.arguments.map(&:last), checker.name
          assert_equal "untyped", consume.keywords.fetch("key"), checker.name
          assert_equal "::Integer", writes["@independent"], checker.name
          assert_equal ["untyped"] * 13 + ["(::String | ::Integer)", "untyped", "untyped", "untyped", "::Integer", "untyped", "untyped", "nil", "::Integer", "::Hash[::Symbol, ::Integer]"], rows.map(&:body), checker.name
        end
      end
    end

  # Kernel#raise never returns, so a guard that raises hides no value of
  # the body, while a loop typed bot still can end and give one.
  def test_a_raise_hides_no_value_and_a_loop_still_does
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "app/models"))
      FileUtils.mkdir_p(File.join(dir, "sig"))
      File.write(File.join(dir, "Steepfile"), "target :app do\n  check %(app)\n  signature %(sig)\nend\n")
      File.write(File.join(dir, "sig/probe_guard.rbs"), "class ProbeGuard\n  def guarded: (untyped) -> untyped\n  def failed: (untyped) -> untyped\n  def looped: () -> untyped\nend\n")
      File.write(File.join(dir, PATH), <<~CODE)
        class ProbeGuard
          def guarded(x)
            if x != 1
              raise ArgumentError, "not one: \#{x}"
            end
            true
          end
          def failed(x)
            fail "no" unless x
            :ok
          end
          def looped
            loop { }
            true
          end
        end
      CODE
      checkers = [Sigfactory::Project]
      checkers << Sigfactory::ScarpProject if Sigfactory::ScarpProject.results_supported?
      checkers.each do |checker|
        project = checker.new(dir)
        project.reading([])
        bodies = project.results([PATH]).to_h { [_1.name, _1.body] }
        assert_equal({ "guarded" => "bool", "failed" => "::Symbol", "looped" => "untyped" }, bodies.slice("guarded", "failed", "looped"), checker.name)
      end
    end
  end

  def test_a_literal_of_only_untyped_calls_leaves_nothing_out
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "app/models"))
      FileUtils.mkdir_p(File.join(dir, "sig"))
      File.write(File.join(dir, "Steepfile"), "target :app do\n  check %(app)\n  signature %(sig)\nend\n")
      File.write(File.join(dir, "sig/probe_list.rbs"), "class ProbeList\n  def wrapped: (untyped) -> untyped\n  def mixed: (untyped) -> untyped\n  def refused: (::Integer) -> untyped\n  def chosen: (untyped, untyped) -> untyped\n  def branched: (untyped, untyped) -> untyped\n  def nested: (untyped, untyped) -> untyped\n  def returned: (untyped, untyped) -> untyped\n  def read_twice: (untyped, untyped) -> untyped\n  def given: (untyped, untyped, untyped) -> untyped\nend\n")
      File.write(File.join(dir, PATH), <<~CODE)
        class ProbeList
          def wrapped(val)
            result = [val[0], val.last]
            result
          end
          def mixed(val)
            [1, val[0]]
          end
          def refused(n)
            [n.no_such_method]
          end
          def chosen(c, val)
            c ? [val[0]] : [1]
          end
          def branched(c, val)
            if c
              [val[0]]
            else
              [1]
            end
          end
          def nested(c, val)
            [c ? [val[0]] : [1]]
          end
          def returned(c, val)
            return [1] if c
            [val[0]]
          end
          def read_twice(c, val)
            x = [val[0]]
            return (c ? x : [1]) if c
            x
          end
          def given(c, val, result)
            result = [val[0]]
            result
          end
        end
      CODE
      checkers = [Sigfactory::Project]
      checkers << Sigfactory::ScarpProject if Sigfactory::ScarpProject.results_supported?
      checkers.each do |checker|
        project = checker.new(dir)
        project.reading([])
        bodies = project.results([PATH]).to_h { [_1.name, _1.body] }
        held = %w[mixed chosen branched nested returned read_twice].to_h { [_1, "untyped"] }
        assert_equal({ "wrapped" => "::Array[untyped]", "refused" => "::Array[untyped]", "given" => "::Array[untyped]", **held }, bodies.slice("wrapped", "refused", "given", *held.keys), checker.name)
      end
    end
  end

  PATH = "app/models/probe_result.rb"

  RBS = <<~RBS
    class ProbeResult
      @count: ::Integer

      def plain: () -> untyped
      def two_returns: (bool flag) -> untyped
      def ends_in_return: () -> untyped
      def empty_def: () -> untyped
      def self.cls_m: () -> untyped
      def self.sclass_m: () -> untyped
      def writes: () -> untyped
      def with_block: () -> untyped
    end

    module ProbeHelper
      def mod_m: () -> untyped
    end

    class ProbeLoose
      def memo: () -> untyped
      def listed: (untyped item) -> untyped
      def picked: (untyped item) -> untyped
      def pair: (untyped item) -> untyped
      def counted: (untyped item) -> untyped
      def firsts: (untyped item) -> untyped
      def sliced: (untyped item) -> untyped
      def attributes: () -> untyped
      def remembered: () -> untyped
      @sale: untyped
      def saved_sale: (untyped, bool, bool) -> untyped
    end
  RBS

  RUBY = <<~RUBY
    class ProbeResult
      @cls_iv = 1

      def plain = 42

      def two_returns(flag)
        return "hi" if flag
        return
      end

      def ends_in_return
        return :ok
      end

      def empty_def
      end

      def self.cls_m = "cls"

      class << self
        def sclass_m = 99
      end

      def unsigned_m = 123

      def writes
        @count = 1
        @memo ||= "s"
        @count += 2
        @first, @second = 10, :sym
      end

      def with_block
        [1].each { return "from_block" }
        _fn = -> { return 999 }
        1
      end
    end

    module ProbeHelper
      def mod_m = "bar"
    end

    class ProbeLoose
      def memo
        @memo ||= "s"
      end

      def listed(item)
        return Array(item) if item
        @listed = Array(item)
      end

      def picked(item)
        if item
          item.size
        end
      end

      def pair(item)
        return item, 1 if item
        return 2, 3
      end

      def counted(item) = Integer("1", exception: item)

      def firsts(item) = [1].first(item)

      def sliced(item) = [1].each_slice(item) { _1 }

      def attributes = { size: 1 }.merge(name: "x")

      def remembered
        @remembered ||= { size: 1 }
      end

      def saved_sale(item, sale, open)
        value = sale || (open && item)
        @sale = value
      end
    end
  RUBY

  EXPECTED_RESULTS = [
    Sigfactory::Results::Result.new(path: PATH, line: 4, owner: "::ProbeResult", name: "plain", singleton: false, body: "::Integer", body_text: "42", returns: []),
    Sigfactory::Results::Result.new(path: PATH, line: 6, owner: "::ProbeResult", name: "two_returns", singleton: false, body: "bot", body_text: "return", returns: ["::String", "nil"]),
    Sigfactory::Results::Result.new(path: PATH, line: 11, owner: "::ProbeResult", name: "ends_in_return", singleton: false, body: "bot", body_text: "return :ok", returns: ["::Symbol"]),
    Sigfactory::Results::Result.new(path: PATH, line: 15, owner: "::ProbeResult", name: "empty_def", singleton: false, body: "nil", body_text: nil, returns: []),
    Sigfactory::Results::Result.new(path: PATH, line: 18, owner: "::ProbeResult", name: "cls_m", singleton: true, body: "::String", body_text: "\"cls\"", returns: []),
    Sigfactory::Results::Result.new(path: PATH, line: 21, owner: "::ProbeResult", name: "sclass_m", singleton: true, body: "::Integer", body_text: "99", returns: []),
    Sigfactory::Results::Result.new(path: PATH, line: 26, owner: "::ProbeResult", name: "writes", singleton: false, body: "[::Integer, ::Symbol]", body_text: "@first, @second = 10, :sym", returns: []),
    Sigfactory::Results::Result.new(path: PATH, line: 33, owner: "::ProbeResult", name: "with_block", singleton: false, body: "::Integer", body_text: "1", returns: ["::String"]),
    Sigfactory::Results::Result.new(path: PATH, line: 41, owner: "::ProbeHelper", name: "mod_m", singleton: false, body: "::String", body_text: "\"bar\"", returns: []),
    # The write is a String, but the prior value is unknown.
    Sigfactory::Results::Result.new(path: PATH, line: 45, owner: "::ProbeLoose", name: "memo", singleton: false, body: "untyped", body_text: "@memo ||= \"s\"", returns: []),
    # Array(untyped) takes the first overload, the [] of Array(nil).
    Sigfactory::Results::Result.new(path: PATH, line: 49, owner: "::ProbeLoose", name: "listed", singleton: false, body: "untyped", body_text: "@listed = Array(item)", returns: ["untyped"]),
    # The checker joins the untyped branch into nil.
    Sigfactory::Results::Result.new(path: PATH, line: 54, owner: "::ProbeLoose", name: "picked", singleton: false, body: "untyped", body_text: "if item item.size end", input: "receiver `item` on line 56", returns: []),
    Sigfactory::Results::Result.new(path: PATH, line: 60, owner: "::ProbeLoose", name: "pair", singleton: false, body: "bot", body_text: "return 2, 3", returns: ["untyped", "[::Integer, ::Integer]"]),
    # An untyped keyword chooses the overload too: exception: false gives nil.
    Sigfactory::Results::Result.new(path: PATH, line: 65, owner: "::ProbeLoose", name: "counted", singleton: false, body: "untyped", body_text: "Integer(\"1\", exception: item)", returns: []),
    # One argument reaches only first(n), so the overload by an untyped
    # argument does not matter.
    Sigfactory::Results::Result.new(path: PATH, line: 67, owner: "::ProbeLoose", name: "firsts", singleton: false, body: "::Array[::Integer]", body_text: "[1].first(item)", returns: []),
    # A call with a block reaches only the overloads that take one.
    Sigfactory::Results::Result.new(path: PATH, line: 69, owner: "::ProbeLoose", name: "sliced", singleton: false, body: "::Array[::Integer]", body_text: "[1].each_slice(item) { _1 }", returns: []),
    # A hash the code builds with its keys written out, or a merge of one,
    # is built: Results leaves its Hash[Symbol, X] untyped.
    Sigfactory::Results::Result.new(path: PATH, line: 71, owner: "::ProbeLoose", name: "attributes", singleton: false, body: "::Hash[::Symbol, (::String | ::Integer)]",
                                    body_text: "{ size: 1 }.merge(name: \"x\")", returns: [], built: true),
    Sigfactory::Results::Result.new(path: PATH, line: 73, owner: "::ProbeLoose", name: "remembered", singleton: false, body: "untyped",
                                    body_text: "@remembered ||= { size: 1 }", returns: [], built: true),
    Sigfactory::Results::Result.new(path: PATH, line: 77, owner: "::ProbeLoose", name: "saved_sale", singleton: false, body: "untyped", body_text: "@sale = value", returns: [])
  ].freeze

  EXPECTED_ASSIGNMENTS = [
    Sigfactory::Results::Assignment.new(path: PATH, line: 2, owner: "::ProbeResult", name: "@cls_iv", type: "::Integer", within: nil, singleton: true),
    Sigfactory::Results::Assignment.new(path: PATH, line: 27, owner: "::ProbeResult", name: "@count", type: "::Integer", within: "writes", singleton: false),
    Sigfactory::Results::Assignment.new(path: PATH, line: 28, owner: "::ProbeResult", name: "@memo", type: "::String", within: "writes", singleton: false),
    Sigfactory::Results::Assignment.new(path: PATH, line: 29, owner: "::ProbeResult", name: "@count", type: "::Integer", within: "writes", singleton: false),
    Sigfactory::Results::Assignment.new(path: PATH, line: 30, owner: "::ProbeResult", name: "@first", type: "::Integer", within: "writes", singleton: false),
    Sigfactory::Results::Assignment.new(path: PATH, line: 30, owner: "::ProbeResult", name: "@second", type: "::Symbol", within: "writes", singleton: false),
    Sigfactory::Results::Assignment.new(path: PATH, line: 46, owner: "::ProbeLoose", name: "@memo", type: "::String", within: "memo", singleton: false),
    Sigfactory::Results::Assignment.new(path: PATH, line: 51, owner: "::ProbeLoose", name: "@listed", type: "untyped", input: "item", within: "listed", singleton: false),
    Sigfactory::Results::Assignment.new(path: PATH, line: 74, owner: "::ProbeLoose", name: "@remembered", type: "::Hash[::Symbol, ::Integer]", within: "remembered", singleton: false,
                                        built: true),
    Sigfactory::Results::Assignment.new(path: PATH, line: 79, owner: "::ProbeLoose", name: "@sale", type: "untyped", input: "value", within: "saved_sale", singleton: false)
  ].freeze

  def test_results_and_assignments_from_opened_checker
    with_probe_shop do |dir|
      project = Shop.project(dir)
      assert_equal EXPECTED_RESULTS, project.results([PATH])
      assert_equal EXPECTED_ASSIGNMENTS, project.assignments([PATH])
    rescue Sigfactory::ScarpProject::Unsupported => e
      skip e.message
    end
  end

  # With SIGFACTORY_LAST_STATEMENT=1, an overload an earlier statement chose
  # by an untyped argument reaches the value only through a local it writes.
  def test_an_earlier_statement_chooses_the_value_only_through_a_local
    rbs = "class ProbeChoice\n  def after_choice: (untyped item) -> untyped\n  def through_local: (untyped item) -> untyped\nend\n"
    ruby = <<~RUBY
      class ProbeChoice
        def after_choice(item)
          Integer("1", exception: item)
          "done"
        end

        def through_local(item)
          number = Integer("1", exception: item)
          number
        end
      end
    RUBY
    path = "app/models/probe_choice.rb"
    Dir.mktmpdir do |dir|
      Shop.copy(dir)
      File.write(File.join(dir, path), ruby)
      File.write(File.join(dir, "sig/probe_choice.rbs"), rbs)
      bodies = lambda do
        project = Sigfactory::Project.new(dir)
        project.reading(Shop.facts.libraries&.loaded || [])
        project.results([path]).map { [_1.name, _1.body] }
      end
      assert_equal [["after_choice", "untyped"], ["through_local", "untyped"]], bodies.call
      original = ENV["SIGFACTORY_LAST_STATEMENT"]
      begin
        ENV["SIGFACTORY_LAST_STATEMENT"] = "1"
        assert_equal [["after_choice", "::String"], ["through_local", "untyped"]], bodies.call
      ensure
        ENV["SIGFACTORY_LAST_STATEMENT"] = original
      end
    end
  end

  def test_steep_answers_and_reuses_typing_without_rechecking
    with_probe_shop do |dir|
      project = Sigfactory::Project.new(dir)
      project.reading(Shop.facts.libraries&.loaded || [])
      project.diagnostics([PATH])

      service = project.send(:service)
      checks = 0
      original = service.method(:typecheck_source)
      service.define_singleton_method(:typecheck_source) do |**kwargs|
        checks += 1
        original.call(**kwargs)
      end

      assert_equal EXPECTED_RESULTS, project.results([PATH])
      assert_equal EXPECTED_ASSIGNMENTS, project.assignments([PATH])
      assert_equal 0, checks
    end
  end

  def test_scarp_json_reader_parses_results_and_assignments
    file = {
      "path" => PATH,
      "kind" => "ruby",
      "status" => "typed",
      "results" => [
        {
          "start" => { "line" => 12, "column" => 2 },
          "class_name" => "::Shop::Order",
          "method_name" => "total",
          "singleton" => false,
          "body_type" => "::Integer",
          "returns" => [{ "type" => "nil" }, { "type" => "[]", "chosen_by_untyped" => true }]
        },
        {
          "start" => { "line" => 20, "column" => 2 },
          "class_name" => "::Shop::Order",
          "method_name" => "note",
          "singleton" => false,
          "body_type" => "nil",
          "untyped_branch" => true,
          "returns" => []
        }
      ],
      "assignments" => [
        {
          "start" => { "line" => 5, "column" => 4 },
          "class_name" => "::Shop::Order",
          "name" => "@lines",
          "type" => "::Array[::Shop::Line]",
          "method_name" => "initialize",
          "singleton" => false
        },
        {
          "start" => { "line" => 2, "column" => 2 },
          "class_name" => "::Shop::Order",
          "name" => "@default",
          "type" => "::Integer",
          "method_name" => nil,
          "singleton" => false
        },
        {
          "start" => { "line" => 8, "column" => 4 },
          "class_name" => "::Shop::Order",
          "name" => "@tags",
          "type" => "[]",
          "chosen_by_untyped" => true,
          "method_name" => "initialize",
          "singleton" => false
        }
      ]
    }

    assert_equal [
      Sigfactory::Results::Result.new(path: PATH, line: 12, owner: "::Shop::Order", name: "total", singleton: false, body: "::Integer", body_text: nil, returns: ["nil", "untyped"]),
      Sigfactory::Results::Result.new(path: PATH, line: 20, owner: "::Shop::Order", name: "note", singleton: false, body: "untyped", body_text: nil, returns: [])
    ], Sigfactory::ScarpProject.results_from(file)

    assert_equal [
      Sigfactory::Results::Assignment.new(path: PATH, line: 5, owner: "::Shop::Order", name: "@lines", type: "::Array[::Shop::Line]", within: "initialize", singleton: false),
      Sigfactory::Results::Assignment.new(path: PATH, line: 2, owner: "::Shop::Order", name: "@default", type: "::Integer", within: nil, singleton: false),
      Sigfactory::Results::Assignment.new(path: PATH, line: 8, owner: "::Shop::Order", name: "@tags", type: "untyped", within: "initialize", singleton: false)
    ], Sigfactory::ScarpProject.assignments_from(file)
  # The tree says which defs and writes build a hash with its keys written out.
  assert_equal [true, false], Sigfactory::ScarpProject.results_from(file, built: Set[[12, "total", false]]).map(&:built)
  assert_equal [false, false, true], Sigfactory::ScarpProject.assignments_from(file, built: Set[[8, "@tags"]]).map(&:built)
end

  def test_scarp_answers_results_itself_when_it_prints_the_facts
    skip "scarp is not available" unless Sigfactory::ScarpProject.executable?

    with_probe_shop do |dir|
      project = Sigfactory::ScarpProject.new(dir)
      answering = project.answering_results
      if Sigfactory::ScarpProject.results_supported?
        assert_same project, answering
      else
        assert_instance_of Sigfactory::Project, answering
      end
    end
  end

  def test_scarp_raises_clear_sentence_when_results_unsupported
    skip "scarp is not available" unless Sigfactory::ScarpProject.executable?
    skip "scarp prints results with the facts sigfactory reads" if Sigfactory::ScarpProject.results_supported?

    with_probe_shop do |dir|
      project = Sigfactory::ScarpProject.new(dir)
      project.reading(Shop.facts.libraries&.loaded || [])
      error = assert_raises(Sigfactory::ScarpProject::Unsupported) { project.results([PATH]) }
      assert_equal "scarp does not print results with the facts sigfactory reads", error.message
      error = assert_raises(Sigfactory::ScarpProject::Unsupported) { project.assignments([PATH]) }
      assert_equal "scarp does not print results with the facts sigfactory reads", error.message
    end
  end

  def test_steep_and_scarp_match_as_text
    skip "scarp is not available" unless Sigfactory::ScarpProject.executable?
    skip "scarp does not print results with the facts sigfactory reads" unless Sigfactory::ScarpProject.results_supported?

    with_probe_shop do |dir|
      libraries = Shop.facts.libraries&.loaded || []
      steep = Sigfactory::Project.new(dir).tap { _1.reading(libraries) }
      scarp = Sigfactory::ScarpProject.new(dir).tap { _1.reading(libraries) }

      assert_equal steep.results([PATH]).map(&:to_s), scarp.results([PATH]).map(&:to_s)
      assert_equal steep.assignments([PATH]).map(&:to_s), scarp.assignments([PATH]).map(&:to_s)
    end
  end

  # The checker types a hash literal from its typed keys and values alone:
  # `{ "v" => 3, "f" => item }` with an untyped item is
  # `::Hash[::String, ::Integer]`. A value read from such a literal is
  # untyped, and so is a write of a local that holds one, which
  # Workspace carries to every read (Reassigned.loose).
  def test_a_hash_literal_cannot_hide_an_untyped_element
    with_probe_shop do |dir|
      File.write(File.join(dir, PATH), <<~CODE)
        class ProbeLoose
          def built(item)
            { "v" => 3, "f" => item }
          end

          def read(item)
            { "v" => 3, **item }["v"]
          end

          def kept(item)
            h = { "v" => 3, "f" => item }
            h
          end

          def plain
            { "v" => 3, "f" => "x" }
          end

          # A source map built from a map and a file the checker cannot type.
          def mapped(map, file)
            { "version" => 3, "file" => file, "mappings" => map["mappings"] }
          end

          def symbols(item)
            { a: item, b: item }
          end

          def passed(open, item)
            app = open ? 1 : item
            take(app)
          end

          private

          def take(app) = nil
        end
      CODE
      File.write(File.join(dir, "sig/probe_result.rbs"), <<~SIG)
        class ProbeLoose
          def built: (untyped) -> untyped
          def read: (untyped) -> untyped
          def kept: (untyped) -> untyped
          def plain: () -> untyped
          def mapped: (untyped, untyped) -> untyped
          def symbols: (untyped) -> untyped
          def passed: (untyped, untyped) -> untyped
          def take: (untyped) -> untyped
        end
      SIG
      project = Sigfactory::Project.new(dir)
      project.reading(Shop.facts.libraries&.loaded || [])
      results = project.results([PATH]).to_h { [_1.name, _1.body] }
      assert_equal "untyped", results["built"]
      assert_equal "untyped", results["read"]
      assert_equal "untyped", results["kept"]
      assert_equal "::Hash[::String, (::Integer | ::String)]", results["plain"]
      assert_equal "untyped", results["mapped"]
      # Every value is untyped, and so is the value of the literal's type.
      assert_equal "::Hash[::Symbol, untyped]", results["symbols"]
      writes = project.local_writes([PATH]).map { [_1.name, _1.type, _1.loose] }
      assert_includes writes, ["h", "untyped", true]
      take = project.calls([PATH]).find { _1.name == "take" }
      assert_equal [["lvar", "untyped"]], take.arguments
    end
  end

  # A hash keeps what its elements can be only where the checker saw
  # them: an element that ends with an untyped branch, a value stored
  # later through a call on the local, and a write read inside a block.
  def test_a_hash_cannot_hide_an_untyped_value_it_holds
    with_probe_shop do |dir|
      File.write(File.join(dir, PATH), <<~CODE)
        class ProbeHeld
          def branched(x)
            h = { "k" => 1, "v" => (x ? x : 2) }
            h.fetch("v")
          end

          def stored(x)
            h = { "k" => 1 }
            h["v"] = x
            h.fetch("v")
          end

          def kept(x)
            h = { "k" => 1 }
            h.store("v", x)
            h
          end

          def looped(items)
            h = { "k" => 1 }
            items.each { |item| h["v"] = item }
            h.fetch("v")
          end

          def inside(x)
            h = { "k" => 1, "v" => x }
            [1].map { h.fetch("v") }
          end

          def shadowed(x)
            h = { "k" => 1 }
            [{ "k" => 2 }].map { |h| h["v"] = x; 1 }
            h.fetch("k")
          end

          def typed
            h = { "k" => 1 }
            h["v"] = 2
            h.fetch("v")
          end

          # The checker types `@x ||= y` as y, and drops an untyped y from
          # the join of the branches.
          def memo(x, args)
            if args.empty?
              @memo ||= x
            else
              1
            end
          end

          def record(x)
            user = Object.new
            user.instance_variable_set(:@name, x)
            user
          end
        end
      CODE
      File.write(File.join(dir, "sig/probe_result.rbs"), <<~SIG)
        class ProbeHeld
          def branched: (untyped) -> untyped
          def stored: (untyped) -> untyped
          def kept: (untyped) -> untyped
          def looped: (untyped) -> untyped
          def inside: (untyped) -> untyped
          def shadowed: (untyped) -> untyped
          def typed: () -> untyped
          def record: (untyped) -> untyped
          def memo: (untyped, untyped) -> untyped
          @memo: Integer?
        end
      SIG
      project = Sigfactory::Project.new(dir)
      project.reading(Shop.facts.libraries&.loaded || [])
      results = project.results([PATH]).to_h { [_1.name, _1.body] }
      %w[branched stored kept looped memo].each { assert_equal "untyped", results[_1], _1 }
      assert_equal "::Array[untyped]", results["inside"]
      assert_equal "::Integer", results["shadowed"]
      assert_equal "::Integer", results["typed"]
      # An object that is no container keeps its class whatever it holds.
      assert_equal "::Object", results["record"]
    end
  end

  # With scarp, a write of a container local that a later call of its def
  # hands an untyped value is loose, so Workspace leaves every read of the
  # local untyped (Reassigned.loose), as Project does with Steep's typing.
  def test_scarp_marks_a_container_a_call_hands_an_untyped_value
    text = <<~RUBY
      class Shelf
        def stored(x)
          h = { "k" => 1 }
          h["v"] = x
          h.fetch("v")
        end

        def typed
          h = { "k" => 1 }
          h["v"] = 2
          h.fetch("v")
        end

        def looped(items)
          h = { "k" => 1 }
          items.each { |item| h.store("v", item) }
          h
        end
      end
    RUBY
    call = ->(line, name, type) { Sigfactory::Parameters::Call.new(path: "a.rb", line: line, name: name, kind: "typed", receiver: "lvar", receiver_type: "::Hash[::String, ::Integer]", reached: [], arguments: [["str", "::String"], ["lvar", type]], keywords: {}, spread: nil) }
    calls = [call.(4, "[]=", "untyped"), call.(10, "[]=", "::Integer"), call.(16, "store", "untyped")]
    places = Set[[3, 4], [9, 4], [15, 4]]
    assert_equal Set[[3, 4], [15, 4]], Sigfactory::ScarpProject.handed_writes(text, calls, places)
    # Only the places the caller names, the writes of a container.
    assert_equal Set[[3, 4]], Sigfactory::ScarpProject.handed_writes(text, calls, Set[[3, 4], [9, 4]])
    assert Sigfactory::ScarpProject.holds_elements?("::Hash[::String, ::Integer]")
    assert Sigfactory::ScarpProject.holds_elements?("[::Integer, ::String]")
    refute Sigfactory::ScarpProject.holds_elements?("::Parcel")
  end

  # A parameter takes the type of what its calls pass, so a hash literal
  # whose type left out an untyped value cannot type it, whether it is
  # passed itself, as a keyword's value, or through a local and its copy,
  # as `annotate(request, data)` after `data = { count: count, key: key }`.
  def test_a_call_cannot_pass_a_hash_that_left_out_an_untyped_value
    with_probe_shop do |dir|
      File.write(File.join(dir, PATH), <<~CODE)
        class ProbePassed
          def matched(request, key)
            data = { key: key, count: 1, period: nil }
            annotate(request, data)
            annotate(request, { key: key, count: 1 })
            keyed(data: { key: key, count: 1 })
            annotate(request, { count: 1 })
            keyed(data: { count: 1 })
          end

          private

          def annotate(request, data) = data
          def keyed(data:) = data
        end
      CODE
      File.write(File.join(dir, "sig/probe_result.rbs"), "class ProbePassed\n  def matched: (untyped, untyped) -> untyped\nend\n")
      project = Sigfactory::Project.new(dir)
      project.reading(Shop.facts.libraries&.loaded || [])
      calls = project.calls([PATH]).select { %w[annotate keyed].include?(_1.name) }.sort_by(&:line)
      passed = calls.map { _1.arguments.last&.last || _1.keywords.fetch("data") }
      assert_equal ["untyped", "untyped", "untyped", "::Hash[::Symbol, ::Integer]", "::Hash[::Symbol, ::Integer]"], passed
    end
  end

  # scarp's document gives a literal's type alone, so a hash literal that
  # holds anything but literals is passed untyped.
  def test_scarp_passes_a_hash_of_more_than_literals_untyped
    text = <<~RUBY
      class Shelf
        def run(x)
          annotate(1, { key: x, count: 1 })
          keyed(data: { key: x }, other: x)
          annotate(1, { count: 1, tags: [:a] })
        end
      end
    RUBY
    call = ->(line, name, arguments, keywords) { Sigfactory::Parameters::Call.new(path: "a.rb", line: line, name: name, kind: "typed", receiver: nil, receiver_type: nil, reached: [], arguments: arguments, keywords: keywords, spread: nil) }
    calls = [call.(3, "annotate", [["int", "::Integer"], ["hash", "::Hash[::Symbol, ::Integer]"]], {}),
             call.(4, "keyed", [], { "data" => "::Hash[::Symbol, untyped]", "other" => "::String" }),
             call.(5, "annotate", [["int", "::Integer"], ["hash", "::Hash[::Symbol, (::Integer | ::Array[::Symbol])]"]], {})]
    found = Sigfactory::ScarpProject.unread_hashes(text, calls)
    assert_equal [["int", "::Integer"], ["hash", "untyped"]], found[0].arguments
    assert_equal({ "data" => "untyped", "other" => "::String" }, found[1].keywords)
    assert_equal calls[2], found[2]
  end

  def test_a_local_cannot_hide_an_untyped_branch
    with_probe_shop do |dir|
      File.write(File.join(dir, PATH), <<~CODE)
        class ProbeLoose
          def saved(item, sale, open)
            value = sale || (open && item)
            value
          end

          def explicit(item, sale, open)
            value = sale || (open && item)
            return value
          end

          def replaced(item, sale, open)
            value = sale || (open && item)
            value = 1
            other = sale || (open && item)
            value
          end
        end
      CODE
      File.write(File.join(dir, "sig/probe_result.rbs"), <<~SIG)
        class ProbeLoose
          def saved: (untyped, bool, bool) -> untyped
          def explicit: (untyped, bool, bool) -> untyped
          def replaced: (untyped, bool, bool) -> untyped
        end
      SIG
      project = Sigfactory::Project.new(dir)
      project.reading(Shop.facts.libraries&.loaded || [])
      results = project.results([PATH])
      assert_equal "untyped", results.fetch(0).body
      assert_equal ["untyped"], results.fetch(1).returns
      assert_equal "::Integer", results.fetch(2).body
    end
  end

# The checker types a local past a write in a block as its first write,
# and says nothing, so the body of last reads as nil. Results leaves it
# untyped when the place is among the defs Reassigned names.
def test_a_local_written_again_in_a_block_is_typed_as_its_first_write
  with_probe_shop do |dir|
    File.write(File.join(dir, PATH), <<~CODE)
      class ProbeLoose
        def last(items)
          found = nil
          items.each { |item| found = item }
          found
        end
      end
    CODE
    File.write(File.join(dir, "sig/probe_result.rbs"), <<~SIG)
      class ProbeLoose
        def last: (::Array[::String] items) -> untyped
      end
    SIG
    project = Sigfactory::Project.new(dir)
    project.reading(Shop.facts.libraries&.loaded || [])
    assert_empty project.diagnostics([PATH]).reject { _1.severity == :hint }
    results = project.results([PATH])
    assert_equal "nil", results.fetch(0).body
    method = Sigfactory::Results::Method.new(owner: "::ProbeLoose", name: "last", singleton: false, overloaded: false, declared: false, family: [], library: nil)
    assert_equal "nil", Sigfactory::Results.decide([method], results).fetch(0).type
    unfollowed = Sigfactory::Reassigned.defs(File.read(File.join(dir, PATH))).map { "#{PATH}:#{_1}" }
    decision = Sigfactory::Results.decide([method], results, unfollowed: unfollowed).fetch(0)
    assert_nil decision.type
    assert_equal "a local it reads is written again in a block, a lambda, a loop, a rescue, or an ensure (the def at #{PATH}:2), " \
                 "a write the checker does not follow, so sigfactory leaves its result untyped", decision.reason
    # The checker typed the write in the block, as a String, which its
    # type of the local, nil, leaves out: the def stays as it is.
    writes = project.local_writes([PATH]).sort_by { [_1.line, _1.column] }
    assert_equal [[3, 4, "found", "nil"], [4, 24, "found", "::String"]], writes.map { [_1.line, _1.column, _1.name, _1.type] }
    checks = Sigfactory::Reassigned.scan(File.read(File.join(dir, PATH))).checks
    assert_empty Sigfactory::Reassigned.followed(checks, writes.to_h { [[_1.line, _1.column], _1] }, Set.new)
  end
end

  def test_a_final_write_keeps_an_unknown_arm
    with_probe_shop do |dir|
      File.write(File.join(dir, PATH), <<~CODE)
        class ProbeLoose
          def pick(item, sale)
            @sale = if sale
              "tea"
            else
              item.price
            end
          end

          def replace(item, sale)
            @sale = sale ? "tea" : item.price; @sale = "coffee"
          end
        end
      CODE
      File.write(File.join(dir, "sig/probe_result.rbs"), <<~SIG)
        class ProbeLoose
          @sale: untyped
          def pick: (untyped, bool) -> untyped
          def replace: (untyped, bool) -> untyped
        end
      SIG
      checkers = [Sigfactory::Project]
      checkers << Sigfactory::ScarpProject if Sigfactory::ScarpProject.results_supported?
      checkers.each do |checker|
        project = checker.new(dir)
        project.reading(Shop.facts.libraries&.loaded || [])
        assert_equal ["untyped", "::String"], project.results([PATH]).map(&:body), checker.name
        assert_equal ["item", "item", nil], project.assignments([PATH]).map(&:input), checker.name
      end
    end
  end

  # A signature that adds an overload to a method of another library with
  # `| ...`, as bigdecimal does to Float#+, keeps that library's overloads.
  # An untyped argument reaches every one of them, so the checker's pick of
  # the added one says nothing of the value: a Float plus an untyped value
  # stays untyped, not the type the addition returns.
  SPAN_PATH = "app/models/probe_timer.rb"

  SPAN_RBS = <<~RBS
    class ProbeSpan
    end

    class Float
      def +: (ProbeSpan) -> ProbeSpan
           | ...
    end

    class ProbeTimer
      LIMIT: untyped

      def now: () -> ::Float
      def deadline: () -> untyped
    end
  RBS

  SPAN_RUBY = <<~RUBY
    class ProbeTimer
      LIMIT = Object.new

      def now = 1.0

      def deadline
        @deadline = now + LIMIT
      end
    end
  RUBY

  def test_an_untyped_argument_reaches_the_overloads_an_addition_keeps
    Dir.mktmpdir do |dir|
      Shop.copy(dir)
      File.write(File.join(dir, SPAN_PATH), SPAN_RUBY)
      File.write(File.join(dir, "sig/probe_timer.rbs"), SPAN_RBS)
      project = Shop.project(dir)
      if project.is_a?(Sigfactory::ScarpProject) && !Sigfactory::ScarpProject.with_fixes_supported?
        skip "the installed scarp reads a `| ...` member by the added overload alone (no --with-fixes)"
      end
      deadline = project.results([SPAN_PATH]).find { _1.name == "deadline" }
      assert_equal "untyped", deadline&.body
      assert_equal ["untyped"], project.assignments([SPAN_PATH]).select { _1.name == "@deadline" }.map(&:type)
    rescue Sigfactory::ScarpProject::Unsupported => e
      skip e.message
    end
  end

  def test_the_declared_results_an_override_must_fit
    with_probe_shop do |dir|
      File.write(File.join(dir, "sig/probe_bounds.rbs"), <<~SIG)
        class ProbeBound
          def label: () -> String?
                   | (Integer) -> (Symbol | bool)
          def mine: () -> self
          def each_one: [T] () { (T) -> void } -> T
          def run: (*untyped) -> untyped
          def done: () -> void
          def table: () -> Hash[String, untyped]
          def compare: (untyped) -> 0?
          def self.make: () -> Integer
        end
      SIG
      project = Sigfactory::Project.new(dir)
      project.reading(Shop.facts.libraries&.loaded || [])
      # The checker reads the project's own signature files when it checks.
      project.results([PATH])
      assert_equal [["::String"]], project.declared_bounds("Object", "to_s", false)
      assert_equal [["::String", "nil"], ["::Symbol", "bool"]], project.declared_bounds("::ProbeBound", "label", false)
      assert_nil project.declared_bounds("ProbeBound", "mine", false)
      assert_nil project.declared_bounds("ProbeBound", "each_one", false)
      assert_equal [["untyped"]], project.declared_bounds("ProbeBound", "run", false)
      assert_equal [["untyped"]], project.declared_bounds("ProbeBound", "done", false)
      assert_equal [["::Hash[::String, untyped]"]], project.declared_bounds("ProbeBound", "table", false)
      assert_equal [["::Integer"]], project.declared_bounds("ProbeBound", "make", true)
      assert_equal [["0", "nil"]], project.declared_bounds("ProbeBound", "compare", false)
      assert_nil project.declared_bounds("ProbeBound", "missing", false)
      assert_nil project.declared_bounds("NoSuchClass", "to_s", false)
    end
  end

  # A block given to a call with no receiver ends with a value each
  # checker types, as Steep does; one with a receiver, or another name,
  # is not asked about. A scarp that lists no blocks gives none.
  def test_the_value_of_a_named_call_s_block
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "app/models"))
      FileUtils.mkdir_p(File.join(dir, "sig"))
      File.write(File.join(dir, "Steepfile"), "target :app do\n  check %(app)\n  signature %(sig)\nend\n")
      File.write(File.join(dir, "sig/probe_list.rbs"), "class ProbeList\n  def self.let: (untyped) ?{ () [self: instance] -> untyped } -> untyped\n  def self.other: () ?{ () -> untyped } -> untyped\n  def size: () -> ::Integer\nend\n")
      File.write(File.join(dir, PATH), <<~CODE)
        class ProbeList
          let(:count) { 1 }
          let(:pair) do
            [size, "x"]
          end
          let(:unknown) { no_such_method }
          other { 2 }
          [1].each { 3 }
        end
      CODE
      checkers = [Sigfactory::Project]
      checkers << Sigfactory::ScarpProject if Sigfactory::ScarpProject.results_supported?
      checkers.each do |checker|
        project = checker.new(dir)
        project.reading([])
        project.results([PATH])
        rows = project.block_results([PATH], %w[let])
        next if rows.empty? && checker == Sigfactory::ScarpProject

        assert_equal [[2, "let", "::Integer"], [3, "let", "::Array[(::Integer | ::String)]"], [6, "let", "untyped"]], rows.map { [_1.line, _1.name, _1.body] }, checker.name
        assert_equal [nil], rows.map(&:owner).uniq
      end
    end
  end

  private

  def with_probe_shop
    Dir.mktmpdir do |dir|
      Shop.copy(dir)
      File.write(File.join(dir, PATH), RUBY)
      File.write(File.join(dir, "sig/probe_result.rbs"), RBS)
      yield dir
    end
  end
end
