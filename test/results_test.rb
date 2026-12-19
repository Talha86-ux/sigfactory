# frozen_string_literal: true

require "test_helper"
require "sigfactory/signatures"

# The pure step, one rule at a time, on made-up answers of a checker about
# a parcel class: which methods get a result type, which variables get a
# type, the reason for each that stays untyped, and what Signatures writes
# from the decisions in the shop's skeletons.
class ResultsTest < Minitest::Test
  R = Sigfactory::Results
  OWNER = "::Parcel"

  # @rbs name: String
  def method_of(name, singleton: false, overloaded: false, declared: false, family: [], library: nil, owner: OWNER, bounds: nil)
    R::Method.new(owner: owner, name: name, singleton: singleton, overloaded: overloaded, declared: declared, family: family, library: library, bounds: bounds)
  end

  def result(name, body, returns = [], line: 3, singleton: false, owner: OWNER, body_text: nil, built: false)
    R::Result.new(path: "app/models/parcel.rb", line: line, owner: owner, name: name, singleton: singleton, body: body, body_text: body_text, returns: returns,
                  built: built)
  end

  def write(name, type, within: "ship", line: 5, singleton: false, owner: OWNER, built: false)
    R::Assignment.new(path: "app/models/parcel.rb", line: line, owner: owner, name: name, type: type, within: within, singleton: singleton, built: built)
  end

  def decide(methods, results, **options) = R.decide(methods, results, **options).map { [_1.name, _1.type, _1.reason] }

  def test_integer_memo_requires_the_old_value_too
    method = method_of("weight")
    memo = result("weight", "untyped", body_text: "@weight ||= 3")
    variable = R::Variable.new(owner: OWNER, name: "@weight", type: "::Integer", reason: nil)
    assert_nil R.decide([method], [memo]).first.type
    ["::Integer", "::Integer | nil"].each do |type|
      assert_equal "::Integer", R.decide([method], [memo], variables: [variable.with(type: type)]).first.type
    end
    [nil, "::String", "::String | ::Integer"].each do |type|
      assert_nil R.decide([method], [memo], variables: [variable.with(type: type)]).first.type
    end
    ["@weight &&= 3", "@weight ||= x", "@other ||= 3", "f; @weight ||= 3"].each do |text|
      assert_nil R.decide([method], [memo.with(body_text: text)], variables: [variable]).first.type
    end
    assert_nil R.decide([method], [memo.with(returns: ["::String"])], variables: [variable]).first.type
  end

  def test_a_method_gets_the_union_of_its_body_and_its_returns
    assert_equal [["weight", "::Integer", nil], ["label", "::String | ::Symbol | nil", nil], ["lookup", "::Parcel", nil]],
                 decide([method_of("weight"), method_of("label"), method_of("lookup", singleton: true)],
                        [result("weight", "::Integer"), result("label", "::Symbol | nil", ["nil", "::String"]),
                         result("lookup", "::Parcel", singleton: true)])
  end

  def test_a_body_that_ends_in_return_counts_only_its_returns
    assert_equal [["route", "::String | nil", nil]], decide([method_of("route")], [result("route", "bot", ["::String", "nil"])])
    assert_equal [["fail!", nil, "its body never returns a value (the def at app/models/parcel.rb:3), so sigfactory leaves its result untyped"]],
                 decide([method_of("fail!")], [result("fail!", "bot")])
  end

  def test_an_empty_body_is_nil
    assert_equal [["noop", "nil", nil]], decide([method_of("noop")], [result("noop", "nil")])
  end

  def test_only_the_unknown_body_names_its_input
    row = result("label", "untyped", body_text: "item.name").with(input: "receiver `item` on line 4")
    reason = decide([method_of("label")], [row]).first.last
    assert_includes reason, "because the receiver `item` on line 4 is untyped"
    early = row.with(body: "::String", returns: ["untyped"])
    refute_includes decide([method_of("label")], [early]).first.last, "receiver"
  end

  def test_a_value_that_is_untyped_as_a_whole_leaves_the_method_untyped
    assert_equal [["sender", nil, "a value it returns is untyped (the def at app/models/parcel.rb:3), so sigfactory leaves its result untyped"],
                  ["receiver", nil, "the value its body ends with (`repo.issues`) is untyped (the def at app/models/parcel.rb:3), so sigfactory leaves its result untyped"],
                  ["items", "::Array[untyped]", nil]],
                 decide([method_of("sender"), method_of("receiver"), method_of("items")],
                        [result("sender", "::String", ["untyped"]), result("receiver", "::String | untyped", body_text: "repo.issues"), result("items", "::Array[untyped]")])
  end

  # The checker widens the keys of `{ weight: w }` and of a merge of one to
  # Symbol. Hash[Symbol, X] is true, but it refuses
  # `Parcel.create(attributes)`, which takes keywords, so a hash the code
  # builds with its keys written out stays untyped. A hash keyed by
  # Symbol that no literal built, as `index_by(&:name)` gives, and a hash
  # with other keys keep their type.
  def test_a_hash_the_code_builds_with_symbol_keys_stays_untyped
    lost = "the checker does not keep the keys of this hash, and that type would refuse the keyword calls the code makes with it"
    assert_equal [["attributes", nil, "its result would be `::Hash[::Symbol, untyped] | nil`: #{lost} (the def at app/models/parcel.rb:3), so sigfactory leaves its result untyped"],
                  ["by_name", "::Hash[::Symbol, ::Parcel]", nil],
                  ["counts", "::Hash[::String, ::Integer]", nil],
                  ["rows", "::Array[::Hash[::Symbol, ::String]]", nil]],
                 decide([method_of("attributes"), method_of("by_name"), method_of("counts"), method_of("rows")],
                        [result("attributes", "::Hash[::Symbol, untyped]", ["nil"], built: true), result("by_name", "::Hash[::Symbol, ::Parcel]"),
                         result("counts", "::Hash[::String, ::Integer]", built: true), result("rows", "::Array[::Hash[::Symbol, ::String]]", built: true)])
    variables = R.variables([write("@attributes", "::Hash[::Symbol, ::String]", built: true, line: 7), write("@attributes", "nil"),
                             write("@by_name", "::Hash[::Symbol, ::Parcel]")])
    assert_equal [["@attributes", nil, "the value written at app/models/parcel.rb:7 is `::Hash[::Symbol, ::String]`: #{lost}, so sigfactory leaves it untyped"],
                  ["@by_name", "::Hash[::Symbol, ::Parcel] | nil", nil]],
                 variables.map { [_1.name, _1.type, _1.reason] }
  end

  def test_a_type_that_means_another_in_each_class_is_not_written
    %w[self instance class top void].each do |word|
      assert_equal [["it", nil, "the value its body ends with is #{word}, which sigfactory does not write as a type (the def at app/models/parcel.rb:3), so sigfactory leaves its result untyped"]],
                   decide([method_of("it")], [result("it", word)])
    end
    assert_equal [["it", "::Array[self]", nil]], decide([method_of("it")], [result("it", "::Array[self]")])
  end

  def test_a_predicate_type_of_the_checker_is_bool_and_a_type_rbs_cannot_read_is_not_written
    assert_equal [["empty?", "bool | nil", nil]],
                 decide([method_of("empty?")], [result("empty?", "<% Steep::AST::Types::Logic::Not %>", ["nil", "bool"])])
    assert_equal [["@shipped", "bool | nil", nil]],
                 R.variables([write("@shipped", "<% Steep::AST::Types::Logic::ReceiverIsNil %>")]).map { [_1.name, _1.type, _1.reason] }
    assert_equal [["route", nil, "its result would be `::Route &`, which RBS cannot read (the def at app/models/parcel.rb:3), so sigfactory leaves its result untyped"]],
                 decide([method_of("route")], [result("route", "::Route &")])
  end

  def test_a_declared_method_keeps_its_declaration
    assert_empty decide([method_of("weight", declared: true)], [result("weight", "::Integer")])
  end

  def test_initialize_and_overloads_stay_as_the_skeleton_writes_them
    assert_empty decide([method_of("initialize"), method_of("pick", overloaded: true)], [result("initialize", "nil"), result("pick", "::Integer")])
    assert_equal [["initialize", "::Parcel", nil]], decide([method_of("initialize", singleton: true)], [result("initialize", "::Parcel", singleton: true)])
  end

  def test_a_def_written_twice_a_def_in_a_block_and_a_method_with_no_def_stay_untyped
    left = "so sigfactory leaves its result untyped"
    assert_equal [["label=", "::String", nil],
                  ["weight", nil, "the app's files define it 2 times, #{left}"],
                  ["stamp", nil, "it is defined in a block at app/models/parcel.rb:9, which Ruby may run more than once or never, #{left}"],
                  ["made", nil, "the checker read no def of it, as with define_method or a file the check does not read, #{left}"]],
                 decide(%w[label= weight stamp made].map { method_of(_1) },
                        [result("label=", "::String"), result("weight", "::Integer", line: 3), result("weight", "::Integer", line: 7),
                         result("stamp", "::String", line: 9)],
                        in_blocks: ["app/models/parcel.rb:9"])
  end

  def test_an_attribute_reader_gets_the_type_of_its_variable
    untyped = "the value written at app/models/parcel.rb:5 is untyped, so sigfactory leaves it untyped"
    variables = [R::Variable.new(owner: OWNER, name: "@label", type: "::String", reason: nil),
                 R::Variable.new(owner: OWNER, name: "@weight", type: nil, reason: untyped)]
    readers = { [OWNER, "label"] => "@label", [OWNER, "weight"] => "@weight", [OWNER, "stamp"] => "@stamp", [OWNER, "code"] => "@code" }
    assert_equal [["label", "::String", nil],
                  ["weight", nil, "it is Ruby's attribute reader of @weight, which stays untyped: #{untyped}"],
                  ["stamp", nil, "it is Ruby's attribute reader of @stamp, for which sigfactory decides no type, so sigfactory leaves its result untyped"],
                  ["code", "::Integer", nil]],
                 decide(%w[label weight stamp code].map { method_of(_1) }, [result("code", "::Integer")], readers: readers, variables: variables)
  end

  def test_a_forward_gets_the_type_of_the_method_it_calls
    helpers = "::Parcel::HelperMethods"
    forwards = { [helpers, "label"] => [OWNER, "label"], [helpers, "weight"] => [OWNER, "weight"], [helpers, "made"] => [OWNER, "made"],
                 [helpers, "code"] => [OWNER, "code"] }
    methods = [method_of("label"), method_of("weight"), *%w[label weight made code].map { method_of(_1, owner: helpers) }]
    results = [result("label", "::String"), result("weight", "bot"), result("code", "::Integer", owner: helpers)]
    assert_equal [["label", "::String", nil],
                  ["weight", nil, "its body never returns a value (the def at app/models/parcel.rb:3), so sigfactory leaves its result untyped"],
                  ["label", "::String", nil],
                  ["weight", nil, "it returns what ::Parcel#weight returns, which stays untyped: its body never returns a value (the def at app/models/parcel.rb:3), so sigfactory leaves its result untyped"],
                  ["made", nil, "it returns what ::Parcel#made returns, for which sigfactory decides no type, so sigfactory leaves its result untyped"],
                  ["code", "::Integer", nil]],
                 decide(methods, results, forwards: forwards)
  end

  def test_a_forward_that_is_not_followed_stays_untyped_with_why
    helpers = "::Parcel::HelperMethods"
    why = "sigfactory reads what AbstractController::Helpers::ClassMethods#helper_method defines only while it is the method it checked"
    methods = [method_of("label"), method_of("label", owner: helpers), method_of("code", owner: helpers)]
    results = [result("label", "::String"), result("code", "::Integer", owner: helpers)]
    assert_equal [["label", "::String", nil], ["label", nil, "#{why}, so sigfactory leaves its result untyped"], ["code", "::Integer", nil]],
                 decide(methods, results, unforwarded: { [helpers, "label"] => why, [helpers, "code"] => why })
  end

  def test_a_class_forward_gets_the_type_of_its_instance_method
    forwards = { [OWNER, "label"] => [OWNER, "label"], [OWNER, "weight"] => [OWNER, "weight"], [OWNER, "made"] => [OWNER, "made"] }
    methods = [method_of("label"), method_of("weight"), *%w[label weight made].map { method_of(_1, singleton: true) },
               method_of("code", singleton: true)]
    results = [result("label", "::String"), result("weight", "bot"), result("code", "::Integer", singleton: true)]
    assert_equal [["label", "::String", nil],
                  ["weight", nil, "its body never returns a value (the def at app/models/parcel.rb:3), so sigfactory leaves its result untyped"],
                  ["label", "::String", nil],
                  ["weight", nil, "it returns what ::Parcel#weight returns, which stays untyped: its body never returns a value (the def at app/models/parcel.rb:3), so sigfactory leaves its result untyped"],
                  ["made", nil, "it returns what ::Parcel#made returns, for which sigfactory decides no type, so sigfactory leaves its result untyped"],
                  ["code", "::Integer", nil]],
                 decide(methods, results, class_forwards: forwards)
    why = "sigfactory reads what ActiveSupport::CurrentAttributes::<<self#method_added defines only while it is the method it checked"
    assert_equal [["label", "::String", nil], ["label", nil, "#{why}, so sigfactory leaves its result untyped"]],
                 decide([method_of("label"), method_of("label", singleton: true)], [result("label", "::String")],
                        class_unforwarded: { [OWNER, "label"] => why })
  end

  def test_a_delegate_gets_the_type_of_the_method_it_calls_on_its_target
    box = "::Box"
    delegate = ->(name, method, to, allow_nil = false) { R::Delegation.new(owner: OWNER, name:, method:, to:, allow_nil:) }
    delegations = [delegate.("label", "label", "box"), delegate.("maybe_label", "label", "maybe_box", true), delegate.("raw_label", "label", "maybe_box"),
                   delegate.("held_label", "label", "@box"), delegate.("loose_label", "label", "loose"), delegate.("sure_label", "label", "box", nil),
                   delegate.("shown", "inspect", "maybe_box", true), delegate.("chained", "label", "self_box"), delegate.("klass_label", "label", "Box")]
    methods = [method_of("box"), method_of("maybe_box"), method_of("loose"), method_of("label", owner: box), method_of("self_box"),
               *delegations.map { method_of(_1.name) }]
    results = [result("box", "::Box"), result("maybe_box", "::Box | nil"), result("loose", "::Box | ::Parcel"), result("label", "::String", owner: box),
               result("self_box", "::Box")]
    variables = [R::Variable.new(owner: OWNER, name: "@box", type: "::Box?", reason: nil)]
    decided = decide(methods, results, variables:, delegations:, nil_answers: Set["inspect"]).drop(5).to_h { [_1[0], _1.drop(1)] }
    assert_equal ["::String", nil], decided["label"]
    assert_equal ["::String | nil", nil], decided["maybe_label"]
    # Without allow_nil a nil target raises, so nothing is added.
    assert_equal ["::String", nil], decided["raw_label"]
    assert_equal ["::String", nil], decided["held_label"]
    assert_equal ["::String", nil], decided["chained"]
    assert_equal [nil, "it calls label on loose, whose type is ::Box | ::Parcel, not one class, so sigfactory leaves its result untyped"], decided["loose_label"]
    assert_equal [nil, "it calls inspect on maybe_box, which can be nil, and nil answers inspect itself, so sigfactory leaves its result untyped"], decided["shown"]
    assert_equal [nil, "it calls label on Box, which is no method or instance variable of ::Parcel, so sigfactory leaves its result untyped"], decided["klass_label"]
    assert_equal ["::String", nil], decided["sure_label"]
    why = "sigfactory reads what Module#delegate defines only while it is the method it checked"
    assert_equal [nil, "#{why}, so sigfactory leaves its result untyped"],
                 decide(methods, results, variables:, delegations:, undelegated: why).drop(5).to_h { [_1[0], _1.drop(1)] }["label"]
  end

  def test_a_delegate_reads_the_types_sigfactory_writes_for_readers
    delegations = [R::Delegation.new(owner: OWNER, name: "account_email", method: "email", to: "account", allow_nil: false),
                   R::Delegation.new(owner: OWNER, name: "maybe_email", method: "email", to: "account", allow_nil: true),
                   R::Delegation.new(owner: OWNER, name: "account_note", method: "note", to: "account", allow_nil: false)]
    written = { [OWNER, "account"] => "::Account?", ["::Account", "email"] => "::String?" }
    decided = decide(delegations.map { method_of(_1.name) }, [], delegations:, written:)
    assert_equal [["account_email", "::String?", nil], ["maybe_email", "::String?", nil],
                  ["account_note", nil, "it calls note on account, and sigfactory decides no type for ::Account#note, so sigfactory leaves its result untyped"]],
                 decided
  end

  def test_a_delegate_through_readers_that_change_nothing_is_pure
    delegations = [R::Delegation.new(owner: OWNER, name: "account_email", method: "email", to: "account", allow_nil: false),
                   R::Delegation.new(owner: OWNER, name: "box_label", method: "label", to: "@box", allow_nil: false),
                   R::Delegation.new(owner: OWNER, name: "owner_email", method: "account_email", to: "itself", allow_nil: false),
                   R::Delegation.new(owner: OWNER, name: "fresh_email", method: "email", to: "fresh_account", allow_nil: false)]
    written = { [OWNER, "account"] => "::Account", ["::Account", "email"] => "::String?", ["::Box", "label"] => "::String" }
    methods = [*delegations.map { method_of(_1.name) }, method_of("fresh_account"), method_of("itself")]
    results = [result("fresh_account", "::Account"), result("itself", "::Parcel")]
    variables = [R::Variable.new(owner: OWNER, name: "@box", type: "::Box", reason: nil)]
    decided = R.decide(methods, results, delegations:, written:, variables:).to_h { [_1.name, [_1.type, _1.pure]] }
    # A def of the app's own can change anything, so a delegate through
    # one is not pure, even with a type.
    assert_equal({ "account_email" => ["::String?", true], "box_label" => ["::String", true], "owner_email" => ["::String?", false],
                   "fresh_email" => ["::String?", false], "fresh_account" => ["::Account", false], "itself" => ["::Parcel", false] },
                 decided)
  end

  def test_an_override_of_a_library_method_stays_untyped
    assert_equal [["to_s", nil, "it overrides Object#to_s, whose result a signature or a shipped contract gives, so sigfactory leaves its result untyped"]],
                 decide([method_of("to_s", library: "Object")], [result("to_s", "::String")])
  end

  def test_an_override_takes_its_body_where_the_declared_result_holds_it
    decided = decide([method_of("to_s", library: "Object", bounds: [["::String"]]),
                      method_of("==", library: "BasicObject", bounds: [["bool"]]),
                      method_of("to_param", library: "ActiveModel::Conversion", bounds: [["::String", "nil"]]),
                      method_of("perform", library: "ActiveJob::Execution", bounds: [["untyped"]]),
                      method_of("as_json", library: "ActiveModel::Serializers::JSON", bounds: [["::Hash[::String, untyped]"]])],
                     [result("to_s", "\"parcel\""), result("==", "false"), result("to_param", "::String"),
                      result("perform", "::Parcel | nil"), result("as_json", "::Hash[::String, ::Integer]")])
    assert_equal [["to_s", "\"parcel\"", nil], ["==", "false", nil], ["to_param", "::String", nil], ["perform", "::Parcel | nil", nil],
                  ["as_json", "::Hash[::String, ::Integer]", nil]], decided
  end

  def test_an_override_stays_untyped_where_a_declared_result_does_not_hold_its_body
    left = "so sigfactory leaves its result untyped"
    decided = decide([method_of("to_s", library: "Object", bounds: [["::String"]]),
                      method_of("count", library: "Enumerable", bounds: [["::Integer"], ["::Float"]]),
                      method_of("hash", library: "Object", bounds: [["::Numeric"]]),
                      method_of("first", library: "Enumerable")],
                     [result("to_s", "::String | nil"), result("count", "::Integer"), result("hash", "::Integer"), result("first", "::Parcel")])
    assert_equal [["to_s", nil, "its result would be `::String | nil`, which the result of Object#to_s does not hold for every overload, #{left}"],
                  ["count", nil, "its result would be `::Integer`, which the result of Enumerable#count does not hold for every overload, #{left}"],
                  ["hash", nil, "its result would be `::Integer`, which the result of Object#hash does not hold for every overload, #{left}"],
                  ["first", nil, "it overrides Enumerable#first, whose result a signature or a shipped contract gives, #{left}"]], decided
  end

  def test_an_override_keeps_the_reason_its_body_gives
    decided = decide([method_of("to_s", library: "Object", bounds: [["::String"]])], [result("to_s", "untyped")])
    assert_equal [["to_s", nil, "the value its body ends with is untyped (the def at app/models/parcel.rb:3), so sigfactory leaves its result untyped"]], decided
  end

  def test_an_alias_returns_what_the_def_it_copies_returns
    methods = [method_of("weight"), method_of("mass"), method_of("label"), method_of("tag"), method_of("make", singleton: true), method_of("build", singleton: true)]
    results = [result("weight", "::Integer"), result("label", "untyped"), result("make", "::Parcel", singleton: true)]
    aliases = { [OWNER, "mass", false] => "weight", [OWNER, "tag", false] => "label", [OWNER, "build", true] => "make" }
    decided = decide(methods, results, aliases:)
    assert_equal ["mass", "::Integer", nil], decided[1]
    assert_equal ["tag", nil, "it is an alias of label, which stays untyped: the value its body ends with is untyped (the def at app/models/parcel.rb:3), so sigfactory leaves its result untyped"],
                 decided[3]
    assert_equal ["build", "::Parcel", nil], decided[5]
  end

  def test_an_alias_that_overrides_a_declared_method_keeps_its_reason
    decided = decide([method_of("name"), method_of("to_s", library: "Object")], [result("name", "::String | nil")], aliases: { [OWNER, "to_s", false] => "name" })
    assert_equal ["to_s", nil, "it overrides Object#to_s, whose result a signature or a shipped contract gives, so sigfactory leaves its result untyped"], decided[1]
  end

  def test_an_alias_answers_for_its_family
    methods = [method_of("weight"), method_of("mass", family: ["::Letter"]), method_of("mass", owner: "::Letter", family: [OWNER])]
    results = [result("weight", "::Integer"), result("mass", "::String", owner: "::Letter")]
    decided = decide(methods, results, aliases: { [OWNER, "mass", false] => "weight" })
    assert_nil decided[1][1]
    assert_includes decided[1][2], "do not all get one result type"
  end

  def test_a_family_of_the_apps_gets_one_type_or_none
    methods = [method_of("label", family: ["::Letter"]), method_of("label", owner: "::Letter", family: [OWNER])]
    agreed = [result("label", "::String"), result("label", "::String", owner: "::Letter")]
    assert_equal [["label", "::String", nil], ["label", "::String", nil]], decide(methods, agreed)
    split = "the methods of its family (::Letter, ::Parcel) do not all get one result type, so sigfactory leaves its result untyped"
    assert_equal [["label", nil, split], ["label", nil, split]], decide(methods, [result("label", "::String"), result("label", "::Symbol", owner: "::Letter")])
    assert_equal [["label", nil, split], ["label", nil, "the value its body ends with is untyped (the def at app/models/parcel.rb:3), so sigfactory leaves its result untyped"]],
                 decide(methods, [result("label", "::String"), result("label", "untyped", owner: "::Letter")])
  end

  def test_a_variable_another_class_of_its_lineage_writes_stays_untyped
    variables = R.variables([write("@weight", "::Integer"), write("@weight", "::Integer", owner: "::Letter")],
                            related: { OWNER => ["::Letter"], "::Letter" => [OWNER] })
    assert_equal [["::Letter", nil, "::Parcel, which shares the instances of ::Letter through inheritance, writes it too, so sigfactory leaves it untyped"],
                  [OWNER, nil, "::Letter, which shares the instances of ::Parcel through inheritance, writes it too, so sigfactory leaves it untyped"]],
                 variables.map { [_1.owner, _1.type, _1.reason] }
  end

  # With the ancestors named, the topmost class that writes the variable
  # holds one type for every write of its family, with nil, and a class
  # below gets no row of its own.
  def test_a_variable_a_class_and_its_ancestor_write_gets_one_type_on_the_ancestor
    lineage = { related: { OWNER => ["::Letter"], "::Letter" => [OWNER] }, ancestors: { OWNER => [], "::Letter" => [OWNER] } }
    same = R.variables([write("@weight", "::Integer", within: "initialize"), write("@weight", "::Integer", owner: "::Letter")],
                       settled: [[OWNER, "@weight"]], **lineage)
    assert_equal [[OWNER, "::Integer | nil", nil]], same.map { [_1.owner, _1.type, _1.reason] }
    split = R.variables([write("@weight", "::Integer"), write("@weight", "::Float", owner: "::Letter")], **lineage)
    assert_equal [[OWNER, "::Float | ::Integer | nil", nil]], split.map { [_1.owner, _1.type, _1.reason] }
    untyped = R.variables([write("@weight", "::Integer"), write("@weight", "untyped", owner: "::Letter")], **lineage).fetch(0)
    assert_equal [OWNER, nil], [untyped.owner, untyped.type]
    assert_includes untyped.reason, "untyped"
    # Two classes below one that does not write it are two variables.
    siblings = R.variables([write("@weight", "::Integer", owner: "::Letter"), write("@weight", "::Float", owner: "::Box")],
                           related: { "::Letter" => [OWNER], "::Box" => [OWNER] }, ancestors: { "::Letter" => [OWNER], "::Box" => [OWNER] })
    assert_equal [["::Box", "::Float | nil"], ["::Letter", "::Integer | nil"]], siblings.map { [_1.owner, _1.type] }
  end

  # A module's variable lives on its hosts' objects: with the hierarchy
  # (research switch), it takes the writes that can land there, with nil,
  # and a host takes the module's writes. A class the module cannot reach
  # keeps its own.
  def test_a_module_variable_takes_the_writes_on_its_hosts_with_the_switch
    hierarchy = Sigfactory::Receivers.hierarchy(parents: { "Parcel" => nil, "Crate" => nil }, modules: Set["Signed"], mixins: { "Parcel" => ["Signed"], "Crate" => [] },
                                                closed: Set["Parcel", "Crate"])
    writes = [write("@seal", "::String", owner: "::Signed"), write("@seal", "::Symbol"), write("@seal", "::Integer", owner: "::Crate")]
    assert_equal [["::Crate", "::Integer"], [OWNER, "::Symbol"], ["::Signed", nil]],
                 R.variables(writes, modules: ["::Signed"], settled: [[OWNER, "@seal"], ["::Crate", "@seal"]]).map { [_1.owner, _1.type] }
    assert_equal [["::Crate", "::Integer"], [OWNER, "::String | ::Symbol"], ["::Signed", "::String | ::Symbol | nil"]],
                 R.variables(writes, modules: ["::Signed"], settled: [[OWNER, "@seal"], ["::Crate", "@seal"]], hosted: hierarchy).map { [_1.owner, _1.type] }
    # Two paths from Parcel to Signed, which RBS refuses for a variable
    # Signed declares.
    twice = Sigfactory::Receivers.hierarchy(parents: { "Parcel" => nil }, modules: Set["Signed", "Stamped"],
                                            mixins: { "Parcel" => ["Signed", "Stamped"], "Stamped" => ["Signed"] }, closed: Set["Parcel"])
    row = R.variables([write("@seal", "::String", owner: "::Signed")], modules: ["::Signed"], hosted: twice).fetch(0)
    assert_equal [nil, true], [row.type, row.reason.include?("more than one path")]
  end

# A callback a concern adds runs on each class that includes it and on
# each subclass. With the ancestors named, only the topmost of those
# declares the variable.
def test_a_concern_callback_declares_its_variable_on_the_topmost_class
  hierarchy = Sigfactory::Receivers::Hierarchy.new(parents: { "Parcel" => nil, "Letter" => "Parcel" }, modules: Set["Signed"], mixins: { "Parcel" => ["Signed"] },
                                                   closed: Set.new, open: Set.new, hosts: { "Signed" => ["Parcel"] }, views: Set.new)
  concerns = [OWNER, "::Letter"].map do |owner|
    Sigfactory::Assigned::Concern.new(owner:, name: "@signer", source: "::Signed", method_name: "sign", path: "app/models/parcel.rb", line: 5, reason: nil)
  end
  writes = [write("@signer", "::String", within: "sign", owner: "::Signed")]
  rows = R.with_concerns([], writes, concerns, hierarchy, [], ancestors: { OWNER => [], "::Letter" => [OWNER] })
  assert_equal [[OWNER, "::String"]], rows.map { [_1.owner, _1.type] }
  rows = R.with_concerns([], writes, concerns, hierarchy, [])
  assert_equal [OWNER, "::Letter"].sort, rows.map(&:owner).sort
end

  def test_a_callback_explains_only_its_own_receivers_write
    wrong = write("@signer", "untyped", owner: "::Box").with(path: "app/models/box.rb", input: "@label")
    actual = write("@signer", "untyped", owner: "::Signed", within: "sign").with(input: "current_customer")
    callback = Sigfactory::Assigned::Concern.new(owner: OWNER, name: "@signer", source: "::Signed",
                                                 method_name: "sign", path: actual.path, line: actual.line, reason: nil)
    hierarchy = Sigfactory::Receivers.hierarchy(parents: { "Parcel" => "Controller", "Box" => "Controller" },
                                               modules: Set["Signed"], mixins: { "Parcel" => ["Signed"] })
    writes = [wrong, actual]
    rows = R.with_concerns([], writes, [callback], hierarchy, [])
    assert_nil rows.first.type
    assert_includes rows.first.reason, "box.rb"
    result = R.explain_concerns(rows, writes, [callback])
    assert_equal [rows.first.with(reason: R.write_reason(actual))], result

    # Even a matching line in another method does not identify self.
    other = actual.with(within: "stamp")
    unknown = R.explain_concerns(rows, [wrong, other], [callback]).first
    assert_nil unknown.type
    assert_includes unknown.reason, "cannot tell"
    refute_includes unknown.reason, "@label"
    assert_equal rows, R.explain_concerns(rows, writes, [])
  end

# A helper that only the views mix in writes on a view, not on the
# controller whose concern's callback writes the variable, so an untyped
# write of the helper does not leave the controller's variable untyped.
def test_a_helper_of_the_views_does_not_write_on_the_controller
  hierarchy = Sigfactory::Receivers.hierarchy(parents: { "Parcel" => "ActionController::Base" }, modules: Set["Signed", "SignHelper"],
                                              mixins: { "Parcel" => ["Signed"], "Views::Parcel" => ["SignHelper"] }, views: Set["Views::Parcel"])
  concerns = [Sigfactory::Assigned::Concern.new(owner: OWNER, name: "@signer", source: "::Signed", method_name: "sign", path: "app/models/parcel.rb", line: 5, reason: nil)]
  writes = [write("@signer", "::String", within: "sign", owner: "::Signed"), write("@signer", "untyped", within: "as_signer", owner: "::SignHelper")]
  assert_equal [[OWNER, "::String"]], R.with_concerns([], writes, concerns, hierarchy, []).map { [_1.owner, _1.type] }
  mixed = Sigfactory::Receivers.hierarchy(parents: { "Parcel" => "ActionController::Base" }, modules: Set["Signed", "SignHelper"],
                                          mixins: { "Parcel" => %w[Signed SignHelper] }, views: Set["Views::Parcel"])
  assert_equal [[OWNER, nil]], R.with_concerns([], writes, concerns, mixed, []).map { [_1.owner, _1.type] }
end

  def test_a_writer_can_change_even_a_variable_set_in_initialize
    writes = [write("@label", "nil", within: "initialize")]
    [OWNER, "::Box"].each do |owner|
      label = R.variables(writes, related: { OWNER => ["::Box"] }, attributes: [[owner, "@label"]]).fetch(0)
      assert_nil label.type
      assert_includes label.reason, "an attribute writer on #{owner}"
    end
  end

  def test_a_variable_gets_the_union_of_its_writes_and_nil_unless_settled
    variables = R.variables([write("@weight", "::Integer"), write("@weight", "::Float", line: 8),
                             write("@label", "::String", within: "initialize"), write("@label", "::Symbol", within: "rename")], settled: [[OWNER, "@label"]])
    assert_equal [["@label", "::String | ::Symbol", nil], ["@weight", "::Float | ::Integer | nil", nil]], variables.map { [_1.name, _1.type, _1.reason] }
  end

  # A controller writes a variable in a before callback, never in
  # initialize: once Assigned says every read comes after a write, the
  # read gets no nil. A write of nil still gives nil.
  def test_a_variable_whose_reads_are_settled_gets_no_nil
    writes = [write("@parcel", "::Parcel", within: "set_parcel"), write("@note", "::String | nil", within: "set_note")]
    settled = [[OWNER, "@parcel"], [OWNER, "@note"]]
    assert_equal [["@note", "::String | nil"], ["@parcel", "::Parcel"]], R.variables(writes, settled: settled).map { [_1.name, _1.type] }
    assert_equal [["@note", "::String | nil"], ["@parcel", "::Parcel | nil"]], R.variables(writes, settled: [[OWNER, "@note"]]).map { [_1.name, _1.type] }
  end

  def test_the_first_unknown_belongs_to_the_write_that_prevents_a_type
    known = write("@label", "::String")
    unknown = write("@label", "untyped", line: 7).with(input: "@item")
    variable = R.variables([known, unknown]).fetch(0)
    assert_nil variable.type
    assert_includes variable.reason, "app/models/parcel.rb:7 is untyped (first unknown: `@item`)"
  end

  def test_a_variable_stays_untyped_with_the_first_reason
    left = "so sigfactory leaves it untyped"
    variables = R.variables([write("@cache", "untyped", line: 4), write("@cache", "::Hash[::String, ::Integer]"),
                             write("@count", "::Integer", within: nil, line: 2), write("@total", "::Integer", singleton: true),
                             write("@stamp", "::String", owner: "::Stamped"), write("@known", "::String")],
                            declared: [[OWNER, "@known"]], modules: ["::Stamped"])
    assert_equal [[OWNER, "@cache", "the value written at app/models/parcel.rb:4 is untyped, #{left}"],
                  [OWNER, "@count", "it is written outside an instance method at app/models/parcel.rb:2, #{left}"],
                  [OWNER, "@total", "it is written outside an instance method at app/models/parcel.rb:5, #{left}"],
                  ["::Stamped", "@stamp", "a module writes it, and each class that includes the module holds its own, #{left}"]],
                 variables.reject(&:type).map { [_1.owner, _1.name, _1.reason] }
  end

  # `@rows = @rows.where(...)`: the first round leaves the write that
  # reads the variable out, and the next counts it as any other write.
  def test_a_write_that_reads_the_variable_waits_for_its_first_decision
    writes = [write("@rows", "::Parcel::_Query", line: 4), write("@rows", "untyped", line: 6)]
    itself = [["app/models/parcel.rb", 6, "@rows", "@rows"]]
    first = R.variables(writes, reads: itself)
    assert_equal [["@rows", "::Parcel::_Query | nil", nil]], first.map { [_1.name, _1.type, _1.reason] }
    assert_equal [nil], R.variables(writes, reads: itself, before: first).map(&:type)
    typed = [writes.fetch(0), write("@rows", "::Parcel::_Query", line: 6)]
    assert_equal first, R.variables(typed, reads: itself, before: first)
    assert_equal [nil], R.variables([writes.fetch(1)], reads: itself).map(&:type)
  end

  # Two variables whose writes read each other start from what their
  # other writes give, and the rounds reach the least fixpoint: the union
  # of what comes in from outside the cycle.
  def test_a_cycle_of_variables_settles_at_what_comes_in_from_outside
    reads = [["app/models/parcel.rb", 6, "@copy", "@user"], ["app/models/parcel.rb", 7, "@user", "@copy"]]
    untyped = [write("@user", "::User", line: 5), write("@copy", "untyped", line: 6), write("@user", "untyped", line: 7)]
    first = R.variables(untyped, reads: reads)
    assert_equal [["@copy", nil, R::NO_WRITE_TYPED], ["@user", "::User | nil", nil]], first.map { [_1.name, _1.type, _1.reason] }
    # With @user declared, the checker types the copy; @copy still had no type.
    second_writes = [untyped.fetch(0), write("@copy", "::User", line: 6), untyped.fetch(2)]
    second = R.variables(second_writes, reads: reads, before: first)
    assert_equal [["@copy", "::User | nil"], ["@user", "::User | nil"]], second.map { [_1.name, _1.type] }
    settled = [untyped.fetch(0), write("@copy", "::User", line: 6), write("@user", "::User", line: 7)]
    assert_equal second, R.variables(settled, reads: reads, before: second)

    # An untyped write in the cycle, once what it reads has a type, keeps
    # the cycle untyped, and that reaches the other variable next.
    broken = [untyped.fetch(0), write("@copy", "untyped", line: 6), write("@user", "::User", line: 7)]
    third = R.variables(broken, reads: reads, before: second)
    assert_equal [["@copy", nil], ["@user", "::User | nil"]], third.map { [_1.name, _1.type] }
    assert_includes third.fetch(0).reason, "app/models/parcel.rb:6"
    fourth_writes = [untyped.fetch(0), write("@copy", "untyped", line: 6), untyped.fetch(2)]
    fourth = R.variables(fourth_writes, reads: reads, before: third)
    assert_equal [nil, nil], fourth.map(&:type)

    # A self-loop with no other write has nothing to start from.
    loop = R.variables([write("@x", "untyped", line: 9)], reads: [["app/models/parcel.rb", 9, "@x", "@x"]])
    assert_equal [[nil, R::NO_WRITE_TYPED]], loop.map { [_1.type, _1.reason] }
    assert_equal loop, R.variables([write("@x", "untyped", line: 9)], reads: [["app/models/parcel.rb", 9, "@x", "@x"]], before: loop)
  end

  def test_a_round_that_changes_nothing_is_settled
    one = R::Decision.new(owner: OWNER, name: "weight", singleton: false, type: "::Integer", reason: nil, pure: false)
    two = R::Decision.new(owner: OWNER, name: "label", singleton: false, type: nil, reason: "why", pure: false)
    variable = R::Variable.new(owner: OWNER, name: "@weight", type: "::Integer | nil", reason: nil)
    assert R.settled?(R::Decisions.new(methods: [one, two], variables: [variable], parameters: []), R::Decisions.new(methods: [two, one], variables: [variable], parameters: []))
    refute R.settled?(R::Decisions.new(methods: [one], variables: [variable], parameters: []), R::Decisions.new(methods: [one.with(type: "::Float")], variables: [variable], parameters: []))
    refute R.settled?(R::Decisions.new(methods: [one], variables: [], parameters: []), R::Decisions.new(methods: [one], variables: [variable], parameters: []))
  end

  def test_signatures_write_the_decisions_and_list_what_stays_untyped
    decisions = R::Decisions.new(
      methods: [R::Decision.new(owner: "::OrderListing", name: "heading", singleton: false, type: "::String & ::Comparable", reason: nil, pure: false),
                R::Decision.new(owner: "::OrderChannel", name: "subscribed", singleton: false, type: nil, reason: "the checker read no def of it", pure: false)],
      variables: [R::Variable.new(owner: "::OrderChannel", name: "@customer", type: "::Customer | nil", reason: nil),
                  R::Variable.new(owner: "::OrderListing", name: "@rows", type: "::Array[::Order]", reason: nil),
                  R::Variable.new(owner: "::OrderChannel", name: "@stream", type: nil, reason: "a module writes it")],
      parameters: []
    )
    writer = Sigfactory::Signatures::Writer.new(Shop.facts, Shop.declarations, Shop.outlines, [], decisions)
    assert_equal <<~RBS, writer.files.fetch("order_channel.rbs")
      # Generated by sigfactory from .sigfactory/facts.json. Do not edit: run `sigfactory rbs`.
      class ::OrderChannel < ::ApplicationCable::Channel
        @customer: ::Customer | nil
        def subscribed: () ?{ (?) -> untyped } -> untyped
        def current_customer: () ?{ (?) -> untyped } -> untyped
      end
    RBS
    # A module holds no variable of its own: the class that includes it does.
    # An intersection is one result only in parentheses.
    assert_equal <<~RBS, writer.files.fetch("order_listing.rbs")
      # Generated by sigfactory from .sigfactory/facts.json. Do not edit: run `sigfactory rbs`.
      module ::OrderListing
        def heading: () ?{ (?) -> untyped } -> (::String & ::Comparable)
      end
    RBS
    entries = writer.untyped.select { |owner, _| owner == "OrderChannel" }.map { [_2.subject, _2.reason] }
    assert_equal [["method subscribed", "the checker read no def of it"], ["instance variable @stream", "a module writes it"]], entries
  end

  def test_a_variable_a_file_the_checker_gave_no_answer_for_names_stays_untyped
    unchecked = Sigfactory::Parameters.words({ "app/helpers/parcel_helper.rb" => "def weigh = @weight = 1.5\n" })
    variables = R.variables([write("@weight", "::Integer"), write("@label", "::String")], unchecked: unchecked)
    assert_equal [[nil, "app/helpers/parcel_helper.rb names it, and the checker gave no answer for that file, so sigfactory leaves it untyped"]],
                 variables.select { _1.name == "@weight" }.map { [_1.type, _1.reason] }
    refute_nil variables.find { _1.name == "@label" }&.type
  end
end
