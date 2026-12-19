# frozen_string_literal: true

require "test_helper"
require "sigfactory/parameters"
require "hegel"

# Parameters decides each parameter of a private method or an initialize
# from the calls the checker reached and the names in the checked text,
# with no checker, no file, and no Rails. Each way a call may reach the
# method without the checker saying so leaves every parameter untyped,
# with the place as the reason.
class ParametersTest < Minitest::Test
  include Hegel::Syntax::Methods
  P = Sigfactory::Parameters
  F = Sigfactory::Facts
  PATH = "app/models/crate.rb"

  def parameter(kind, name) = F::Parameter.new(kind: kind, name: name)

  def method(name = "pack", parameters = [parameter("req", "item")], open: nil, owner: "::Crate", callers: ["::Crate"])
    P::Method.new(owner: owner, name: name, parameters: parameters, callers: callers, open: open)
  end

  def call(name = "pack", arguments = [["int", "::Integer"]], line: 3, kind: "typed", reached: ["::Crate##{name}"], receiver: nil,
           receiver_type: nil, keywords: {}, spread: nil)
    P::Call.new(path: PATH, line: line, name: name, kind: kind, receiver: receiver, receiver_type: receiver_type, reached: reached,
                arguments: arguments, keywords: keywords, spread: spread)
  end

  def decide(method, calls, names = []) = P.decide([method], calls, names).to_h { [_1.parameter, _1.type || _1.reason] }

  def test_a_parameter_gets_the_union_of_what_every_call_passes
    calls = [call, call("pack", [["str", "::String"]], line: 4), call("pack", [["nil", "nil"]], line: 5)]
    assert_equal({ "item" => "::Integer | ::String | nil" }, decide(method, calls))
    assert_equal({ "item" => "::Integer" }, decide(method, [call, call(line: 9)]), "no call passes nil, so no nil")
  end

  def test_initialize_takes_the_calls_of_new
    found = method("initialize", [parameter("req", "base"), parameter("key", "step")])
    calls = [call("new", [["int", "::Integer"]], reached: ["::Crate.new"], receiver: "const", keywords: { "step" => "::Float" })]
    assert_equal({ "base" => "::Integer", "step" => "::Float" }, decide(found, calls))
  end

  def test_positional_arguments_fill_required_ones_first_then_optional_ones_in_order
    found = method("pack", [parameter("req", "a"), parameter("opt", "b"), parameter("opt", "c"), parameter("req", "d")])
    calls = [call("pack", [["int", "::Integer"], ["str", "::String"], ["sym", "::Symbol"], ["float", "::Float"]])]
    assert_equal({ "a" => "::Integer", "b" => "::String", "c" => "::Symbol", "d" => "::Float" }, decide(found, calls))
    calls << call("pack", [["int", "::Integer"], ["str", "::String"], ["float", "::Float"]], line: 7)
    assert_equal "the call at app/models/crate.rb:7 leaves it to its default, so sigfactory leaves it untyped", decide(found, calls).fetch("c")
    assert_equal "::Float", decide(found, calls).fetch("d")
  end

  def test_a_rest_takes_what_is_left_and_stays_untyped_itself
    found = method("pack", [parameter("req", "a"), parameter("rest", "more"), parameter("req", "z")])
    calls = [call("pack", [["int", "::Integer"], ["str", "::String"], ["str", "::String"], ["sym", "::Symbol"]])]
    assert_equal({ "a" => "::Integer", "z" => "::Symbol" }, decide(found, calls))
  end

  def test_each_parameter_is_decided_alone
    found = method("pack", [parameter("req", "a"), parameter("req", "b")])
    calls = [call("pack", [["int", "::Integer"], ["lvar", "untyped"]])]
    assert_equal({ "a" => "::Integer", "b" => "the value passed at app/models/crate.rb:3 is untyped, so sigfactory leaves it untyped" }, decide(found, calls))
  end

  def test_a_value_that_means_another_type_in_each_class_is_not_written
    assert_equal({ "item" => "the value passed at app/models/crate.rb:3 is self, which sigfactory does not write as a type, so sigfactory leaves it untyped" },
                 decide(method, [call("pack", [["self", "self"]])]))
  end

  def test_a_spread_call_leaves_every_parameter_untyped
    reason = "the call at app/models/crate.rb:3 passes a splat, which sigfactory does not match to parameters, so sigfactory leaves it untyped"
    assert_equal({ "item" => reason }, decide(method, [call("pack", [], spread: "a splat")]))
  end

  def test_arguments_that_do_not_fit_leave_every_parameter_untyped
    reason = "the arguments of the call at app/models/crate.rb:3 do not match its parameters, so sigfactory leaves it untyped"
    assert_equal({ "item" => reason }, decide(method, [call("pack", [["int", "::Integer"], ["int", "::Integer"]])]))
    found = method("pack", [parameter("keyreq", "size")])
    assert_equal({ "size" => reason }, decide(found, [call("pack", [])]))
    assert_equal({ "size" => reason }, decide(found, [call("pack", [], keywords: { "size" => "::Integer", "other" => "::Integer" })]))
  end

  def test_rests_and_blocks_get_no_decision
    found = method("pack", [parameter("rest", "items"), parameter("keyrest", "options"), parameter("block", "blk")])
    assert_empty P.decide([found], [call], [])
  end

  def test_a_method_open_from_the_start_leaves_every_parameter_untyped
    assert_equal({ "item" => "it overrides ::Box#pack, so sigfactory leaves its parameters untyped" },
                 decide(method(open: "it overrides ::Box#pack, so sigfactory leaves its parameters untyped"), [call]))
  end

  def test_no_call_leaves_it_untyped
    assert_equal({ "item" => "no call the checker read reaches it, so sigfactory leaves its parameters untyped" }, decide(method, []))
  end

  def test_a_symbol_or_a_string_of_the_name_opens_it
    symbol = P::Name.new(path: PATH, line: 2, owner: "::Other", name: "pack", how: "symbol", passes: nil)
    assert_equal({ "item" => ":pack at app/models/crate.rb:2 names it, and something may call it by that name, so sigfactory leaves its parameters untyped" },
                 decide(method, [call], [symbol]))
    string = symbol.with(how: "string")
    assert_equal({ "item" => "\"pack\" at app/models/crate.rb:2 names it, and something may call it by that name, so sigfactory leaves its parameters untyped" },
                 decide(method, [call], [string]))
  end

  def test_a_send_by_a_name_that_is_no_literal_opens_the_private_methods_of_its_class_and_no_other
    dynamic = P::Name.new(path: PATH, line: 8, owner: "::Crate", name: nil, how: "dynamic", passes: nil)
    assert_equal({ "item" => "a call at app/models/crate.rb:8 names the method it calls at run time, so sigfactory leaves its parameters untyped" },
                 decide(method, [call], [dynamic]))
    assert_equal({ "item" => "::Integer" }, decide(method, [call], [dynamic.with(owner: "::Shelf")]))
  end

  def test_a_send_on_a_receiver_that_may_be_one_of_its_classes_opens_it
    sent = call("send", [["lvar", "::Symbol"]], line: 6, reached: ["::BasicObject#__send__"], receiver: "lvar", receiver_type: "::Crate | nil")
    reason = "a call of send at app/models/crate.rb:6 on a receiver that may be any object names its method at run time, so sigfactory leaves its parameters untyped"
    assert_equal({ "item" => reason }, decide(method, [call, sent]))
    assert_equal({ "item" => reason }, decide(method, [call, sent.with(kind: "untyped", reached: [])]))
    assert_equal({ "item" => "::Integer" }, decide(method, [call, sent.with(receiver_type: "::Shelf")]))
    assert_equal({ "item" => "::Integer" }, decide(method, [call, sent.with(arguments: [["sym", "::Symbol"]])]), "a literal name is read from the text")
  end

# singleton_method hands out a Method of a singleton method, private or
# not, as ClosedWorld lists among the method objects.
def test_singleton_method_by_a_name_that_is_no_literal_opens_it
  sent = call("singleton_method", [["lvar", "::Symbol"]], line: 6, reached: ["::Object#singleton_method"], receiver: "lvar", receiver_type: "::Crate | nil")
  reason = "a call of singleton_method at app/models/crate.rb:6 on a receiver that may be any object names its method at run time, so sigfactory leaves its parameters untyped"
  assert_equal({ "item" => reason }, decide(method, [call, sent]))
end

  # Ruby's public_send and public_method refuse a private method, and
  # Active Support's try calls public_send, so none of them opens a
  # private method or an initialize. They still open a public one.
  def test_a_send_that_reaches_public_methods_alone_opens_no_private_one
    %w[public_send public_method try try!].each do |name|
      sent = call(name, [["lvar", "::Symbol"]], line: 6, reached: ["::Kernel##{name}"], receiver: "lvar", receiver_type: "untyped")
      assert_equal({ "item" => "::Integer" }, decide(method, [call, sent]), name)
      assert_equal({ "item" => "::Integer" }, decide(method("initialize"), [call("new", reached: ["::Crate.new"], receiver: "const"), sent]), name)
      assert_empty P.seen([method], [call, sent], [], {}), "#{name} may reach a public method"
      dynamic = P::Name.new(path: PATH, line: 8, owner: "::Crate", name: nil, how: "public", passes: nil)
      assert_equal({ "item" => "::Integer" }, decide(method, [call], [dynamic]), name)
      assert_empty P.seen([method], [call], [dynamic], {}), "#{name} on self may reach a public method"
    end
  end

  def test_a_call_of_the_name_the_checker_could_not_resolve_opens_it
    reason = "the checker could not resolve the call at app/models/crate.rb:5 (untyped), which may reach it, so sigfactory leaves its parameters untyped"
    assert_equal({ "item" => reason }, decide(method, [call, call(line: 5, kind: "untyped", reached: [])]))
    assert_equal({ "item" => reason }, decide(method, [call, call(line: 5, kind: "untyped", reached: [], receiver: "self")]))
    assert_equal({ "item" => "::Integer" }, decide(method, [call, call(line: 5, kind: "untyped", reached: [], receiver: "lvar")]),
                 "a private method is called through self alone")
  end

  def test_new_on_an_untyped_receiver_opens_every_initialize
    found = method("initialize")
    calls = [call("new", reached: ["::Crate.new"], receiver: "const"), call("new", line: 5, kind: "untyped", reached: [], receiver: "lvar")]
    assert_equal({ "item" => "the checker could not resolve the call at app/models/crate.rb:5 (untyped), which may reach it, so sigfactory leaves its parameters untyped" },
                 decide(found, calls))
  end

  def test_an_unresolved_new_whose_arguments_cannot_bind_leaves_initialize_closed
    found = method("initialize", [parameter("req", "base"), parameter("req", "step")])
    typed = call("new", [["int", "::Integer"], ["int", "::Integer"]], reached: ["::Crate.new"], receiver: "const")
    loose = call("new", [["lvar", "untyped"]], line: 5, kind: "untyped", reached: [], receiver: "send")
    shaped = ->(target, calls) { P.decide([target], calls, [], new_shape: true).to_h { [_1.parameter, _1.type || _1.reason] } }
    opened = "the checker could not resolve the call at app/models/crate.rb:5 (untyped), which may reach it, so sigfactory leaves its parameters untyped"
    both = { "base" => opened, "step" => opened }
    assert_equal(both, decide(found, [typed, loose]), "off by default")
    assert_equal({ "base" => "::Integer", "step" => "::Integer" }, shaped.(found, [typed, loose]), "one value cannot fill two")
    assert_equal(both, shaped.(found, [typed, loose.with(arguments: loose.arguments * 2)]))
    assert_equal(both, shaped.(found, [typed, loose.with(spread: "a splat")]))
    assert_equal({ "base" => "::Integer", "step" => "::Integer" }, shaped.(found, [typed, loose.with(arguments: [], keywords: { "key" => "untyped" })]),
                 "keywords to a method with none arrive as one hash")
    assert_equal(both, shaped.(found, [typed, loose.with(keywords: { "key" => "untyped" })]), "a value and a hash fill two")
    keyed = method("initialize", [parameter("keyreq", "base"), parameter("key", "step")])
    named = call("new", [], reached: ["::Crate.new"], receiver: "const", keywords: { "base" => "::Integer" })
    open_keyed = { "base" => opened, "step" => opened }
    refute_includes(shaped.(keyed, [named, loose.with(arguments: [], keywords: { "other" => "untyped" })]).values, opened, "a keyword it does not name")
    assert_equal(open_keyed, shaped.(keyed, [named, loose.with(arguments: [], keywords: { "base" => "untyped" })]))
    refute_includes(shaped.(keyed, [named, loose.with(arguments: [], keywords: { "step" => "untyped" })]).values, opened, "a required keyword left out")
    refute_includes(shaped.(keyed, [named, loose]).values, opened, "a positional value to keywords alone")
    rest = method("initialize", [parameter("keyreq", "base"), parameter("keyrest", "rest")])
    assert_equal({ "base" => opened }, shaped.(rest, [named, loose.with(arguments: [], keywords: { "base" => "untyped", "other" => "untyped" })]))
  end

  def test_an_unresolved_new_on_a_constant_of_another_class_leaves_initialize_closed
    found = method("initialize", callers: ["::Crate", "::Tin"])
    calls = [call("new", reached: ["::Crate.new"], receiver: "const")]
    refused = call("new", [["lvar", "untyped"]], line: 5, kind: "error", reached: [], receiver: "const", receiver_type: "singleton(::IPAddr)")
    assert_equal({ "item" => "::Integer" }, decide(found, calls + [refused]))
    opened = "the checker could not resolve the call at app/models/crate.rb:5 (error), which may reach it, so sigfactory leaves its parameters untyped"
    assert_equal({ "item" => opened }, decide(found, calls + [refused.with(receiver_type: "singleton(::Tin)")]), "a caller class itself")
    assert_equal({ "item" => opened }, decide(found, calls + [refused.with(receiver: "lvar")]), "a local may hold any class")
    assert_equal({ "item" => opened }, decide(found, calls + [refused.with(receiver_type: "(singleton(::IPAddr) | singleton(::Tin))")]), "a union may be a caller")
    assert_equal({ "item" => opened.sub("(error)", "(untyped)") }, decide(found, calls + [refused.with(kind: "untyped", receiver_type: "untyped")]))
  end

  def test_a_class_made_from_it_or_an_instance_allocated_opens_its_initialize
    found = method("initialize", callers: ["::Crate", "::Tin"])
    made = call("new", [["const", "singleton(::Tin)"]], line: 6, reached: ["::Class.new"], receiver: "const", receiver_type: "singleton(::Class)")
    calls = [call("new", reached: ["::Crate.new"], receiver: "const")]
    reason = "new at app/models/crate.rb:6 may build an instance without a call of new sigfactory sees, so sigfactory leaves its parameters untyped"
    assert_equal({ "item" => reason }, decide(found, calls + [made]))
    assert_equal({ "item" => "::Integer" }, decide(found, calls + [made.with(arguments: [["const", "singleton(::Shelf)"]])]))
    assert_equal({ "item" => "::Integer" }, decide(found, calls + [made.with(arguments: [])]), "Class.new with no superclass makes no Crate")
    allocated = call("allocate", [], line: 6, reached: ["::Class#allocate"], receiver: "const", receiver_type: "singleton(::Crate)")
    assert_equal({ "item" => reason.sub("new at", "allocate at") }, decide(found, calls + [allocated]))
  end

  def test_names_in_finds_symbols_strings_and_sends_by_a_name_that_is_no_literal
    text = <<~RUBY
      module Store
        class Crate
          before_save :pack
          private :hidden
          LABEL = "wrap"

          def go(name) = send(name)
          def literal = send(:fixed)
          def other(box) = box.send(name)
          def asked(name) = try(name)
          def keyed = run(size: 1, mode: :fast)
        end
      end
    RUBY
    found = P.names_in(PATH, text).map { [_1.line, _1.owner, _1.name, _1.how] }
    assert_equal [
      [3, "::Store::Crate", "pack", "symbol"],
      [5, "::Store::Crate", "wrap", "string"],
      [7, "::Store::Crate", nil, "dynamic"],
      [8, "::Store::Crate", "fixed", "symbol"],
      [10, "::Store::Crate", nil, "public"],
      [11, "::Store::Crate", "fast", "symbol"]
    ], found
  end

  def test_a_public_method_is_seen_when_only_calls_on_self_the_checker_resolved_reach_it
    found = method("pack")
    seen = Set[["::Crate", :pack]]
    assert_equal seen, P.seen([found], [call, call(line: 4, receiver: "self")], [], {})
    other = call("pack", line: 8, receiver: "lvar", receiver_type: "::Crate")
    assert_empty P.seen([found], [call, other], [], {}), "a caller on another receiver did what the walk does not see"
    unresolved = call("pack", line: 9, kind: "untyped", receiver: "lvar", reached: [])
    assert_empty P.seen([found], [call, unresolved], [], {}), "an untyped receiver may be a crate"
    elsewhere = call("pack", line: 9, receiver: "lvar", receiver_type: "::Box", reached: ["::Box#pack"])
    assert_equal seen, P.seen([found], [call, elsewhere], [], {}), "a call that reaches another method is not one of its"
    assert_empty P.seen([found], [call], [], { "pack" => "app/views/crates/show.html.erb" })
    assert_empty P.seen([found], [call], [P::Name.new(path: PATH, line: 2, owner: "::Crate", name: "pack", how: "symbol", passes: nil)], {})
    assert_empty P.seen([method("pack", open: "Rails runs it")], [call], [], {})
    assert_empty P.seen([found], [], [], {}), "no call reaches it"
  end

  # A file the checker gave no answer for may hold a call of the method,
  # which no call the checker answered with shows.
  def test_a_file_the_checker_gave_no_answer_for_keeps_a_method_it_names_open
    words = P.words({ "app/helpers/crate_helper.rb" => "def wrap = pack(item)\n", "app/models/crate.rb" => "pack(1)\n" })
    assert_equal "app/helpers/crate_helper.rb", words["pack"]
    found = P.decide([method], [call], [], unchecked: words).to_h { [_1.parameter, _1.reason] }
    assert_equal({ "item" => "app/helpers/crate_helper.rb names it, and the checker gave no answer for that file, so sigfactory leaves its parameters untyped" }, found)
    assert_equal({ "item" => "::Integer" }, decide(method, [call]), "with every file answered the call decides it")
    # A reason the checked code gives comes first, as it holds whichever
    # checker gave no answer for the other file.
    sent = call("send", [["lvar", "::Symbol"]], line: 6, reached: ["::BasicObject#__send__"], receiver: "lvar", receiver_type: "::Crate | nil")
    reason = "a call of send at app/models/crate.rb:6 on a receiver that may be any object names its method at run time, so sigfactory leaves its parameters untyped"
    assert_equal({ "item" => reason }, P.decide([method], [call, sent], [], unchecked: words).to_h { [_1.parameter, _1.reason] })
  end

  def public_decide(method, calls, names = [], unread = {}) = P.decide_public([method], calls, names, unread).to_h { [_1.parameter, _1.type || _1.reason] }

  def test_names_in_counts_the_plain_arguments_a_send_passes
    text = "class Crate\n  def a(n) = send(n)\n  def b(n) = send(n, 1, 2)\n  def c(n, *r) = send(n, *r)\n  def d(n) = send(n, k: 1)\nend\n"
    assert_equal [0, 2, nil, nil], P.names_in(PATH, text).select { _1.how == "dynamic" }.map(&:passes)
  end

  def test_a_public_method_takes_every_call_of_its_name_on_any_receiver_in_the_closed_world
    found = method("pack")
    on_other = call("pack", [["str", "::String"]], line: 4, receiver: "lvar", receiver_type: "::Crate")
    assert_equal({ "item" => "::Integer | ::String" }, public_decide(found, [call, on_other]))
    untyped = call("pack", [["int", "::Integer"]], line: 5, kind: "untyped", reached: [], receiver: "lvar")
    assert_equal "the checker could not resolve the call at app/models/crate.rb:5 (untyped), which may reach it, so sigfactory leaves its parameters untyped",
                 public_decide(found, [call, untyped]).fetch("item")
    assert_equal "app/views/crates/show.html.erb names it, and the check does not read that file, so sigfactory leaves its parameters untyped",
                 public_decide(found, [call], [], { "pack" => "app/views/crates/show.html.erb" }).fetch("item")
    assert_equal "a view mixes in Crate, so sigfactory leaves its parameters untyped", public_decide(method(open: "a view mixes in Crate"), [call]).fetch("item")
  end

  def test_a_send_by_a_computed_name_opens_only_the_methods_its_arguments_fit
    sent = call("public_send", [["lvar", "::String"]], line: 6, reached: ["::Kernel#public_send"], receiver: "lvar", receiver_type: "untyped")
    assert_equal({ "item" => "::Integer" }, public_decide(method, [call, sent]), "a call with no argument cannot run a method that requires one")
    optional = method("pack", [parameter("opt", "item")])
    assert_match(/public_send at app\/models\/crate.rb:6/, public_decide(optional, [call, sent]).fetch("item"))
    dynamic = P::Name.new(path: PATH, line: 8, owner: "::Crate", name: nil, how: "dynamic", passes: 1)
    assert_match(/a call at app\/models\/crate.rb:8/, public_decide(method, [call], [dynamic]).fetch("item"))
    assert_equal "::Integer", public_decide(method, [call], [dynamic.with(passes: 0)]).fetch("item")
  end

  class Courier
    def take(first, *rest) = [first, *rest]
    def relay(*xs) = send(*xs)
    def forward(...) = send(...)
    def through(name, *args) = method(name).call(*args)
  end

  def test_an_expanded_selector_can_supply_any_positive_number_of_values
    Hegel.test(test_cases: 20, seed: 32) do |tc|
      count = tc.draw(integers(min_value: 1, max_value: 20))
      values = (1..count).to_a
      box = Courier.new
      assert_equal values, box.relay(:take, *values)
      assert_equal values, box.forward(:take, *values)
      assert_equal values, box.through(:take, *values)
    end
  end

  def test_selector_expansion_and_method_objects_do_not_bound_the_arity
    ["send(*xs)", "send(...)", "send(**xs)", "public_send(*xs)", "method(n).call(1)",
     "public_method(n).call(1)", "instance_method(n)", "alias_method(n, m)"].each do |expr|
      names = P.names_in(PATH, "class Crate; def go(n, ...); #{expr}; end; end")
      assert_nil names.fetch(0).passes, expr
      assert_match(/names the method/, public_decide(method, [call], names).fetch("item"), expr)
    end
    %w[method public_method instance_method].each do |name|
      reader = call(name, [["lvar", "::Symbol"]], receiver: "lvar", receiver_type: "::Crate")
      assert_match(/names its method/, public_decide(method, [call, reader]).fetch("item"))
    end
    %w[send public_send __send__].each do |name|
      names = P.names_in(PATH, "class Crate; def go(n); #{name}(n); end; end")
      assert_equal 0, names.fetch(0).passes
      assert_equal "::Integer", public_decide(method, [call], names).fetch("item")
    end
  end

  def test_the_class_can_return_an_unbound_instance_method
    %w[instance_method public_instance_method].each do |name|
      reader = call(name, [["lvar", "::Symbol"]], receiver: "const", receiver_type: "singleton(::Crate)")
      %w[singleton(::Crate) ::Module ::Class].each do |type|
        assert_match(/names its method/, public_decide(method, [call, reader.with(receiver_type: type)]).fetch("item"))
      end
      assert_equal "::Integer", public_decide(method, [call, reader.with(receiver_type: "singleton(::Shelf)")]).fetch("item")
    end
    box = Courier.new
    assert_equal ["extra"], Courier.instance_method(:take).bind_call(box, "extra")
  end

  def test_a_class_method_takes_the_calls_on_its_class_and_on_the_relations_that_forward_to_it
    found = P::Method.new(owner: "::Crate", name: "self.pack", parameters: [parameter("req", "item")],
                          callers: ["::Crate", "singleton(::Crate)", "::Crate::ActiveRecord_Relation"], open: nil,
                          forwarders: ["::Crate::ActiveRecord_Relation#pack"])
    on_class = call("pack", reached: ["::Crate.pack"], receiver: "const", receiver_type: "singleton(::Crate)")
    on_relation = call("pack", [["str", "::String"]], line: 4, reached: ["::Crate::ActiveRecord_Relation#pack"],
                       receiver: "lvar", receiver_type: "::Crate::ActiveRecord_Relation")
    decided = P.decide_public([found], [on_class, on_relation], [], {})
    assert_equal [["self.pack", "item", "::Integer | ::String"]], decided.map { [_1.method, _1.parameter, _1.type] }
    # An instance method of the name is another method: its call does not count.
    on_instance = call("pack", [["sym", "::Symbol"]], line: 5, reached: ["::Crate#pack"], receiver: "lvar", receiver_type: "::Crate")
    assert_equal "::Integer | ::String", public_decide(found, [on_class, on_relation, on_instance]).fetch("item")
    sent = call("public_send", [["lvar", "::Symbol"], ["int", "::Integer"]], line: 6, reached: ["::Kernel#public_send"],
                receiver: "lvar", receiver_type: "::Crate::ActiveRecord_Relation")
    assert_match(/public_send at app\/models\/crate.rb:6/, public_decide(found, [on_class, sent]).fetch("item"))
    held = call("pack", [["ivar", "::Integer | nil"]], line: 8, reached: ["::Crate.pack"], receiver: "const", receiver_type: "singleton(::Crate)")
    assert_match(/instance variable that may be nil there/, public_decide(found, [on_class, held]).fetch("item"))
    assert_match(/:pack at/, public_decide(found, [on_class], [P::Name.new(path: PATH, line: 7, owner: nil, name: "pack", how: "symbol", passes: nil)]).fetch("item"))
  end

  # Research (SIGFACTORY_SEND_ARITY): a send that hands a plain count of
  # arguments reaches only a method that accepts that many; any other
  # raises before its body runs.
  def test_a_send_of_a_plain_count_opens_only_a_method_that_accepts_it
    sent = call("send", [["lvar", "::Symbol"]], line: 6, reached: ["::BasicObject#__send__"], receiver: "lvar", receiver_type: "untyped")
    arity = ->(found, calls, names = []) { P.decide([found], calls, names, arity: true).to_h { [_1.parameter, _1.type || _1.reason] } }
    reason = "a call of send at app/models/crate.rb:6 on a receiver that may be any object names its method at run time, so sigfactory leaves its parameters untyped"
    assert_equal({ "item" => reason }, decide(method, [call, sent]), "off by default")
    assert_equal({ "item" => "::Integer" }, arity.(method, [call, sent]), "no argument cannot fill a required one")
    assert_equal({ "item" => reason }, arity.(method, [call, sent.with(arguments: [["lvar", "::Symbol"], ["int", "::Integer"]])]))
    optional = method("pack", [parameter("opt", "item")])
    assert_equal({ "item" => reason }, arity.(optional, [call, sent]), "an optional one may take its default")
    assert_equal({ "item" => reason }, arity.(method, [call, sent.with(spread: "splat")]))
    assert_equal({ "item" => reason }, arity.(method, [call, sent.with(keywords: { "x" => "::Integer" })]))
    unbound = call("method", [["lvar", "::Symbol"]], line: 6, reached: ["::Object#method"], receiver: "lvar", receiver_type: "untyped")
    assert_match(/names its method at run time/, arity.(method, [call, unbound]).fetch("item"), "a method object takes its arguments later")
    dynamic = P::Name.new(path: PATH, line: 8, owner: "::Crate", name: nil, how: "dynamic", passes: 0)
    assert_equal({ "item" => "::Integer" }, arity.(method, [call], [dynamic]))
    assert_match(/names the method it calls at run time/, arity.(method, [call], [dynamic.with(passes: nil)]).fetch("item"))
  end
end
