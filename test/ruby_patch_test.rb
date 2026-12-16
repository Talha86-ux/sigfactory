# frozen_string_literal: true

require "test_helper"

# Plain Steep on what a library mixes into a class or module of Ruby's
# own. RBS gives a module that names no self type Object for one, and
# counts a module's self type among its ancestors, so not every mixin can
# be written. Each one that is written leaves the signatures valid: a
# signature that is not stops the checker before it reads the app.
class RubyPatchTest < Minitest::Test
  Facts = Sigfactory::Facts

  def method_fact(name) = Facts::Method.new(name: name, singleton: false, visibility: "public", parameters: [])

  # A module no signature declares, as Reflect reports one: under
  # BasicObject when Object itself mixes it in.
  def outside(name, self_type, method)
    Facts::Namespace.new(name: name, kind: "module", superclass: nil, includes: [], extends: [], self_type: self_type, constants: [], record: nil, url_helpers: nil,
                         generated_methods: [], mailer_prefixes: [], mailer_actions: [], prepends: [], gem_methods: [], defined_methods: [method_fact(method)])
  end

  def patch(name, kind, includes, methods = [])
    Facts::Patch.new(name: name, kind: kind, library: nil, includes: includes, extends: [], prepends: [], defined_methods: [], library_methods: methods.map { method_fact(_1) },
                     ruby: true, ancestors: [name], superclasses: [name], extended: [])
  end

  def facts
    patches = [patch("Object", "class", %w[Greeting Comparable]), patch("String", "class", %w[Greeting Shouting]), patch("Enumerable", "module", %w[Shouting], %w[excluding])]
    Shop.facts.with(
      patches: (Shop.facts.patches.reject { |old| patches.any? { _1.name == old.name } } + patches).sort_by(&:name),
      namespaces: (Shop.facts.namespaces + [outside("Greeting", "BasicObject", "greet"), outside("Shouting", nil, "shout")]).sort_by(&:name)
    )
  end

  # Object takes a module that stands under BasicObject, as Kernel does,
  # and every object then answers it. A module that a signature declares
  # stands under Object, so Object does not take it: each would be the
  # other's ancestor.
  def test_object_takes_the_modules_that_stand_under_basic_object
    files = Sigfactory::Signatures.of(facts, Shop.declarations, []).to_h
    assert_equal "#{Sigfactory::Signatures::HEADER}class ::Object\n  include ::Greeting\nend\n", files.fetch("object.rbs")
    assert_equal "#{Sigfactory::Signatures::HEADER}module ::Greeting : ::BasicObject\n  def greet: () ?{ (?) -> untyped } -> untyped\nend\n", files.fetch("greeting.rbs")
  end

  # Another class takes an ordinary module, and leaves the one it has
  # through Object already. A module that names its self, as Enumerable
  # names what answers each, takes the methods and no module.
  def test_a_class_takes_an_ordinary_module_and_a_module_with_a_self_type_takes_none
    files = Sigfactory::Signatures.of(facts, Shop.declarations, []).to_h
    assert_equal "#{Sigfactory::Signatures::HEADER}class ::String\n  include ::Shouting\nend\n", files.fetch("string.rbs")
    assert_equal "#{Sigfactory::Signatures::HEADER}module ::Enumerable[unchecked out E]\n  def excluding: () ?{ (untyped) -> untyped } -> untyped\nend\n", files.fetch("enumerable.rbs")
  end

  def test_the_signatures_stay_valid_and_ruby_stays_closed_to_other_names
    found = Probe.check(<<~PROBE, rbs: "class Probe\n  def run: () -> untyped\nend\n", facts: facts).map(&:to_s)
      class Probe
        def run
          Object.new.greet
          "a".greet
          "a".shout
          [1].excluding
          Object.new.gret
          "a".shot
          [1].excludng
        end
      end
    PROBE
    assert_equal ["app/probe.rb:7:15: [error] Type `::Object` does not have method `gret`",
                  "app/probe.rb:8:8: [error] Type `::String` does not have method `shot`",
                  "app/probe.rb:9:8: [error] Type `::Array[::Integer]` does not have method `excludng`"], found
  end
end
