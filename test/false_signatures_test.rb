# frozen_string_literal: true

require "test_helper"
require "sigfactory/false_signatures"

# What a method of the app's does not take of the calls a signature allows,
# read from the two shapes: the signature's parameters as RBS writes them,
# and the method's as Ruby reports them.
class FalseSignaturesTest < Minitest::Test
  AT = Sigfactory::FalseSignatures::Place.new(path: "sig/x.rbs", line: 1, column: 2)

  # The parameters Ruby reports for a method with this parameter list.
  def parameters(list)
    klass = Class.new { class_eval("def m(#{list}) = nil", __FILE__, __LINE__) }
    klass.instance_method(:m).parameters.map { |kind, name| Sigfactory::Facts::Parameter.new(kind: kind.to_s, name: name&.to_s) }
  end

  def shape(required: 0, optional: 0, rest: false, trailing: 0, required_keywords: [], optional_keywords: [], keyword_rest: false)
    Sigfactory::FalseSignatures::Shape.new(required: required, optional: optional, rest: rest, trailing: trailing,
                                         required_keywords: required_keywords, optional_keywords: optional_keywords,
                                         keyword_rest: keyword_rest, text: "()", at: AT)
  end

  def refusals(list, **shape) = Sigfactory::FalseSignatures.refusals(shape(**shape), parameters(list))

  def test_a_signature_that_allows_what_the_method_takes_is_refused_nothing
    assert_equal [], refusals("a, b = nil, *rest, c, size:, color: nil, **more, &block",
                              required: 1, optional: 1, rest: true, trailing: 1, required_keywords: ["size"], optional_keywords: ["color"], keyword_rest: true)
  end

  def test_fewer_positionals_than_the_method_needs
    assert_equal ["needs 2 positional arguments"], refusals("a, b", required: 1)
    assert_equal ["needs 1 positional argument"], refusals("a = nil, b", optional: 1)
  end

  def test_more_positionals_than_the_method_takes
    assert_equal ["takes at most 1 positional argument"], refusals("a", required: 1, optional: 1)
    assert_equal ["takes no positional arguments"], refusals("", required: 1)
  end

  def test_a_rest_where_the_method_has_none
    assert_equal ["takes at most 2 positional arguments"], refusals("a, b = nil", required: 1, rest: true)
    assert_equal [], refusals("a, *rest", required: 1, rest: true)
  end

  def test_a_keyword_the_method_does_not_take
    assert_equal ["takes no keyword color"], refusals("size:", required_keywords: ["size"], optional_keywords: ["color"])
    assert_equal [], refusals("size:, **more", required_keywords: ["size"], optional_keywords: ["color"])
  end

  def test_a_required_keyword_the_signature_does_not_require
    assert_equal ["requires the keyword size"], refusals("size:", optional_keywords: ["size"])
    assert_equal ["requires the keyword size"], refusals("size:, **more", keyword_rest: true)
  end

  def test_a_keyword_rest_where_the_method_has_none
    assert_equal ["takes no other keywords"], refusals("size: 1", keyword_rest: true)
    assert_equal ["takes no keywords"], refusals("**nil", optional_keywords: ["size"])
  end

  # Ruby hands keywords to a method that takes none as one more positional
  # argument: one more of those, not a keyword the method lacks.
  def test_keywords_to_a_method_that_takes_none_count_as_one_more_positional
    assert_equal [], refusals("a, options = {}", required: 1, optional_keywords: ["size"])
    assert_equal [], refusals("a, options", required: 1, required_keywords: ["size"])
    assert_equal ["needs 2 positional arguments"], refusals("a, options", required: 1, optional_keywords: ["size"])
    assert_equal ["takes at most 1 positional argument"], refusals("a", required: 1, keyword_rest: true)
  end

  # A C method of arity -1 and a method that forwards with `...` take
  # whatever they are given.
  def test_a_method_that_takes_anything_refuses_nothing
    everything = { required: 3, optional: 1, rest: true, required_keywords: ["size"], keyword_rest: true }
    assert_equal [], Sigfactory::FalseSignatures.refusals(shape(**everything), [Sigfactory::Facts::Parameter.new(kind: "rest", name: nil)])
    assert_equal [], refusals("...", **everything)
  end

  def test_each_refusal_is_said
    assert_equal ["needs 1 positional argument", "takes no keyword color", "takes no other keywords", "requires the keyword size"],
                 refusals("a, size:", optional_keywords: %w[size color], keyword_rest: true)
  end
end

# Where what the app's own signatures claim and what the booted app answers
# disagree. The claims are read from RBS as Declarations reads them, and the
# answers are written here as Reflect writes them.
class FalseSignaturesComparisonTest < Minitest::Test
  # The findings, each as "path:line:column: message".
  def findings(files, answers, outlined: [])
    claims = Dir.mktmpdir do |dir|
      files.each { Probe.write(dir, _1, _2) }
      known = answers.map(&:name)
      Sigfactory::Declarations.read(dir, []).claims(->(name) { known.include?(name) })
    end
    Sigfactory::FalseSignatures.of(claims, answers, outlined).map { "#{_1.at.path}:#{_1.at.line}:#{_1.at.column}: #{_1.message}" }
  end

  def answer(name, kind = "class", superclass: "Object", ancestors: nil, singleton_ancestors: nil, method_missing: false,
             singleton_method_missing: false, descendants: false, instance: {}, singleton: {}, constants: {})
    Sigfactory::Facts::Answer.new(
      name: name, kind: kind, superclass: kind == "class" ? superclass : nil, ancestors: ancestors, singleton_ancestors: singleton_ancestors,
      method_missing: method_missing, singleton_method_missing: singleton_method_missing, descendants: descendants,
      instance_methods: instance, singleton_methods: singleton, constants: constants
    )
  end

  # The method Ruby defines for a parameter list.
  def defined(visibility, list = "", singleton: false)
    klass = Class.new { class_eval("def m(#{list}) = nil", __FILE__, __LINE__) }
    parameters = klass.instance_method(:m).parameters.map { |kind, name| Sigfactory::Facts::Parameter.new(kind: kind.to_s, name: name&.to_s) }
    Sigfactory::Facts::Method.new(name: "m", singleton: singleton, visibility: visibility, parameters: parameters)
  end

  def object = answer("Object", constants: {})

  def test_a_signature_the_app_bears_out_says_nothing
    rbs = <<~RBS
      class Crate < Box
        include Stackable
        extend Ordering
        SIZES: Array[Integer]
        def fill: (Integer count, ?String note) -> void
        def self.stack: (size: Integer) -> Crate
        private def seal: () -> void
      end
      class Box end
      module Stackable end
      module Ordering end
    RBS
    crate = answer("Crate", superclass: "Box", ancestors: %w[Crate Stackable Box Object Kernel BasicObject],
                            singleton_ancestors: ["#<Class:Crate>", "Ordering"], constants: { "SIZES" => true },
                            instance: { "fill" => defined("public", "count, note = nil"), "seal" => defined("private") },
                            singleton: { "stack" => defined("public", "size:", singleton: true) })
    assert_equal [], findings({ "sig/crate.rbs" => rbs }, [crate, answer("Box"), answer("Stackable", "module"), answer("Ordering", "module")])
  end

  # Said once, where it is first declared, and not again for anything the
  # signatures say of it or of what is nested in it.
  def test_a_class_the_app_does_not_define_is_said_once
    files = {
      "sig/crate.rbs" => "class Crate\n  include Stackable\n  LIMIT: Integer\n  def fill: () -> void\n  class Lid\n  end\nend\nmodule Stackable end\n",
      "sig/more.rbs" => "class Crate\n  def self.stack: () -> void\nend\n"
    }
    answers = [answer("Crate", "missing", ancestors: []), answer("Crate::Lid", "missing"), answer("Stackable", "module")]
    assert_equal ["sig/crate.rbs:1:0: The signature declares class Crate, but the app defines no class or module Crate"], findings(files, answers)
  end

  def test_a_class_the_app_defines_as_a_module
    assert_equal ["sig/crate.rbs:1:0: The signature declares Crate as a class, but the app's Crate is a module"],
                 findings({ "sig/crate.rbs" => "class Crate\nend\n" }, [answer("Crate", "module")])
  end

  # The nearest named superclass, since a signature cannot name an
  # anonymous one.
  def test_a_superclass_that_is_not_the_apps
    files = { "sig/crate.rbs" => "class Crate < Box\nend\nclass Box end\n" }
    assert_equal ["sig/crate.rbs:1:14: The signature declares class Crate < Box, but the app's Crate inherits from Object"],
                 findings(files, [answer("Crate"), answer("Box")])
    assert_equal [], findings(files, [answer("Crate", superclass: "Box"), answer("Box")])
  end

  def test_a_module_mixed_in_that_the_app_does_not_mix_in
    rbs = "class Crate\n  include Stackable\n  extend Ordering\nend\nmodule Stackable end\nmodule Ordering end\n"
    modules = [answer("Stackable", "module"), answer("Ordering", "module")]
    crate = answer("Crate", ancestors: %w[Crate Ordering Object], singleton_ancestors: ["#<Class:Crate>", "Stackable"])
    assert_equal ["sig/crate.rbs:2:2: The signature says Crate includes Stackable, but the app's Crate does not include Stackable",
                  "sig/crate.rbs:3:2: The signature says Crate extends Ordering, but the app's Crate does not extend Ordering"],
                 findings({ "sig/crate.rbs" => rbs }, [crate, *modules])
  end

  def test_a_constant_the_app_does_not_define
    rbs = "class Crate\n  SIZES: Array[Integer]\nend\nLIMIT: Integer\nCrate::Lid::DEPTH: Integer\n"
    answers = [answer("Crate", constants: { "SIZES" => false }), answer("Object", constants: { "LIMIT" => false }), answer("Crate::Lid", "missing", constants: { "DEPTH" => false })]
    assert_equal ["sig/crate.rbs:2:2: The signature declares the constant Crate::SIZES, but the app does not define Crate::SIZES",
                  "sig/crate.rbs:4:0: The signature declares the constant LIMIT, but the app does not define LIMIT",
                  "sig/crate.rbs:5:0: The signature declares the constant Crate::Lid::DEPTH, but the app does not define Crate::Lid::DEPTH"],
                 findings({ "sig/crate.rbs" => rbs }, answers)
  end

  def test_a_method_the_app_does_not_have
    rbs = "class Crate\n  def fill: () -> void\n  def self.stack: () -> void\nend\n"
    assert_equal ["sig/crate.rbs:2:2: The signature declares Crate#fill, but the app's Crate has no instance method fill",
                  "sig/crate.rbs:3:2: The signature declares Crate.stack, but the app's Crate has no singleton method stack"],
                 findings({ "sig/crate.rbs" => rbs }, [answer("Crate", instance: { "fill" => nil }, singleton: { "stack" => nil })])
  end

  # method_missing answers on its own side only.
  def test_a_method_method_missing_could_answer_is_not_reported
    rbs = "class Crate\n  def fill: () -> void\n  def self.stack: () -> void\nend\n"
    assert_equal ["sig/crate.rbs:3:2: The signature declares Crate.stack, but the app's Crate has no singleton method stack"],
                 findings({ "sig/crate.rbs" => rbs }, [answer("Crate", method_missing: true, instance: { "fill" => nil }, singleton: { "stack" => nil })])
    assert_equal [], findings({ "sig/crate.rbs" => rbs }, [answer("Crate", method_missing: true, singleton_method_missing: true,
                                                                  instance: { "fill" => nil }, singleton: { "stack" => nil })])
  end

  # An abstract method: a class below defines it.
  def test_a_method_only_a_class_below_defines_is_not_reported
    assert_equal [], findings({ "sig/crate.rbs" => "class Crate\n  def fill: () -> void\nend\n" },
                              [answer("Crate", descendants: true, instance: { "fill" => "below" })])
  end

  # A module's instance method can come from whatever includes it. When
  # something in the app does and none of them defines it, the app says
  # no; when nothing does, the app cannot say.
  def test_a_modules_instance_method_is_held_to_what_includes_it
    rbs = "module Stackable\n  def stack: () -> void\nend\n"
    assert_equal ["sig/crate.rbs:2:2: The signature declares Stackable#stack, but the app's Stackable has no instance method stack"],
                 findings({ "sig/crate.rbs" => rbs }, [answer("Stackable", "module", descendants: true, instance: { "stack" => nil })])
    assert_equal [], findings({ "sig/crate.rbs" => rbs }, [answer("Stackable", "module", instance: { "stack" => nil })])
  end

  # RBS has no protected: private is the closest a signature can say.
  def test_a_method_the_signature_makes_more_or_less_visible_than_the_app
    rbs = "class Crate\n  def fill: () -> void\n  def seal: () -> void\n  private def open: () -> void\n  private def lock: () -> void\n  alias close open\nend\n"
    crate = answer("Crate", instance: { "fill" => defined("private"), "seal" => defined("protected"), "open" => defined("public"),
                                        "lock" => defined("protected"), "close" => defined("public") })
    assert_equal ["sig/crate.rbs:2:2: The signature declares Crate#fill public, but the app's Crate#fill is private",
                  "sig/crate.rbs:3:2: The signature declares Crate#seal public, but the app's Crate#seal is protected",
                  "sig/crate.rbs:4:2: The signature declares Crate#open private, but the app's Crate#open is public"],
                 findings({ "sig/crate.rbs" => rbs }, [crate])
  end

  # `def self?.x` is a public singleton method and a private instance
  # method, as module_function makes them.
  def test_self_question_claims_both_sides
    rbs = "module Ordering\n  def self?.rank: () -> Integer\nend\n"
    module_function = answer("Ordering", "module", instance: { "rank" => defined("private") }, singleton: { "rank" => defined("public", singleton: true) })
    assert_equal [], findings({ "sig/ordering.rbs" => rbs }, [module_function])
    assert_equal ["sig/ordering.rbs:2:2: The signature declares Ordering.rank public, but the app's Ordering.rank is private"],
                 findings({ "sig/ordering.rbs" => rbs }, [module_function.with(singleton_methods: { "rank" => defined("private", singleton: true) })])
  end

  # Each overload that allows a call the method does not take is one
  # finding, at the overload; `(?)` allows any call and claims nothing.
  def test_an_overload_that_allows_a_call_the_method_does_not_take
    rbs = "class Crate\n  def fill: (Integer count, ?color: String) -> void\n          | (Integer, Integer) -> void\n          | (?) -> void\nend\n"
    assert_equal ["sig/crate.rbs:2:12: The signature lets Crate#fill take (Integer count, ?color: String), but the app's Crate#fill needs 2 positional arguments and takes no keyword color"],
                 findings({ "sig/crate.rbs" => rbs }, [answer("Crate", instance: { "fill" => defined("public", "count, size, kind: nil") })])
  end

  # Code the autoloaders do not load, such as a test's, is not in the
  # booted app, which cannot answer about it.
  def test_what_an_outline_defines_is_not_reported
    rbs = "class Crate\n  include Stackable\n  def fill: () -> void\n  class Lid\n  end\nend\nmodule Stackable end\nclass Box\n  include Stackable\nend\n"
    answers = [answer("Crate", "missing", ancestors: []), answer("Crate::Lid", "missing"), answer("Stackable", "module"), answer("Box", ancestors: %w[Box Object])]
    assert_equal [], findings({ "sig/crate.rbs" => rbs }, answers, outlined: %w[Crate Stackable])
  end

  # A class that raised while it loaded tells nothing of itself.
  def test_a_class_the_app_cannot_load_is_not_reported
    rbs = "class Crate < Box\n  def fill: () -> void\nend\nclass Box end\n"
    assert_equal [], findings({ "sig/crate.rbs" => rbs }, [answer("Crate", "unloadable", instance: { "fill" => nil }), answer("Box")])
  end

  # A written name that resolves to nothing declared names nothing to hold
  # against the app, and a name the facts were not asked about has no
  # answer to hold it to.
  def test_what_cannot_be_compared_is_not_reported
    rbs = "class Crate < Shelf\n  include Unknown\n  def fill: () -> void\nend\n"
    assert_equal [], findings({ "sig/crate.rbs" => rbs }, [answer("Crate", ancestors: %w[Crate Object])])
  end
end
