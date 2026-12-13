# frozen_string_literal: true

require "test_helper"
require "sigfactory/false_signatures"
require "hegel"

# Whatever the parameters of a method and whatever the parameters of an
# overload, the shapes alone say what Ruby does: the method takes every
# call the overload allows exactly when FalseSignatures refuses none. A
# def is built from the drawn parameters and called with each call the
# overload allows, so Ruby itself is the oracle. A signature whose overload
# allows exactly what the method takes yields no finding, and each change
# that lets through a call the method cannot take yields one.
class FalseSignaturesPropertyTest < Minitest::Test
  include Hegel::Syntax::Methods

  SETTINGS = { test_cases: 300, seed: 11 }.freeze

  AT = Sigfactory::FalseSignatures::Place.new(path: "sig/x.rbs", line: 1, column: 2)

  # A keyword no drawn method takes, for an overload with a keyword rest.
  OTHER = "other"

  # A parameter list Ruby takes, as counts and keyword names.
  Drawn = Data.define(:required, :optional, :rest, :trailing, :keyreq, :key, :keyrest, :nokey, :block)

  def drawn(tc)
    names = tc.draw(subsequences(%w[size color at]))
    keyreq = tc.draw(subsequences(names))
    keywords = !names.empty?
    tail = tc.draw(sampled_from(keywords ? %i[none keyrest] : %i[none keyrest nokey]))
    Drawn.new(required: tc.draw(integers(min_value: 0, max_value: 2)), optional: tc.draw(integers(min_value: 0, max_value: 2)),
              rest: tc.draw(booleans), trailing: tc.draw(integers(min_value: 0, max_value: 2)), keyreq: keyreq, key: names - keyreq,
              keyrest: tail == :keyrest, nokey: tail == :nokey, block: tc.draw(booleans))
  end

  # The def's parameter list, in the order Ruby requires.
  def source(drawn)
    [*Array.new(drawn.required) { "r#{_1}" }, *Array.new(drawn.optional) { "o#{_1} = nil" }, *("*rest" if drawn.rest),
     *Array.new(drawn.trailing) { "t#{_1}" }, *drawn.keyreq.map { "#{_1}:" }, *drawn.key.map { "#{_1}: nil" },
     *("**more" if drawn.keyrest), *("**nil" if drawn.nokey), *("&block" if drawn.block)].join(", ")
  end

  def method_of(drawn)
    text = "def m(#{source(drawn)}) = nil"
    Class.new { class_eval(text, __FILE__, __LINE__) }
  end

  def parameters(klass)
    klass.instance_method(:m).parameters.map { |kind, name| Sigfactory::Facts::Parameter.new(kind: kind.to_s, name: name&.to_s) }
  end

  def shape(required:, optional:, rest:, trailing:, required_keywords:, optional_keywords:, keyword_rest:)
    Sigfactory::FalseSignatures::Shape.new(required: required, optional: optional, rest: rest, trailing: trailing,
                                         required_keywords: required_keywords, optional_keywords: optional_keywords,
                                         keyword_rest: keyword_rest, text: "()", at: AT)
  end

  # The overload that allows exactly what the method takes.
  def exact(drawn)
    shape(required: drawn.required, optional: drawn.optional, rest: drawn.rest, trailing: drawn.trailing,
          required_keywords: drawn.keyreq, optional_keywords: drawn.key, keyword_rest: drawn.keyrest)
  end

  def drawn_shape(tc)
    names = tc.draw(subsequences(%w[size color at]))
    required_keywords = tc.draw(subsequences(names))
    shape(required: tc.draw(integers(min_value: 0, max_value: 3)), optional: tc.draw(integers(min_value: 0, max_value: 2)),
          rest: tc.draw(booleans), trailing: tc.draw(integers(min_value: 0, max_value: 2)),
          required_keywords: required_keywords, optional_keywords: names - required_keywords, keyword_rest: tc.draw(booleans))
  end

  # Every call the overload allows, as a count of positional arguments and
  # the keywords passed: each count from the least to the most, a few past
  # any method's most for a rest, with the required keywords and each set
  # of the optional ones, and one keyword of no method's for a keyword rest.
  def calls(shape)
    least = shape.required + shape.trailing
    most = least + shape.optional + (shape.rest ? 8 : 0)
    sets = optional_sets(shape.optional_keywords).map { shape.required_keywords + _1 }
    sets += sets.map { _1 + [OTHER] } if shape.keyword_rest
    (least..most).flat_map { |count| sets.map { [count, _1] } }
  end

  def optional_sets(names) = (0..names.size).flat_map { names.combination(_1).to_a }

  # Whether Ruby takes the call. Any refusal is an ArgumentError.
  def takes?(klass, count, keywords)
    klass.new.m(*Array.new(count, 0), **keywords.to_h { [_1.to_sym, 0] })
    true
  rescue ArgumentError
    false
  end

  # The findings for a signature that declares the method with the one
  # overload, against the app's method.
  def findings(drawn, shape)
    claim = Sigfactory::FalseSignatures::Claims::Method.new(owner: "Crate", name: "m", singleton: false, visibility: "public", shapes: [shape], at: AT)
    claims = Sigfactory::FalseSignatures::Claims.new(namespaces: [], relations: [], constants: [], methods: [claim])
    method = Sigfactory::Facts::Method.new(name: "m", singleton: false, visibility: "public", parameters: parameters(method_of(drawn)))
    answer = Sigfactory::Facts::Answer.new(name: "Crate", kind: "class", superclass: "Object", ancestors: nil, singleton_ancestors: nil,
                                         method_missing: false, singleton_method_missing: false, descendants: false,
                                         instance_methods: { "m" => method }, singleton_methods: {}, constants: {})
    Sigfactory::FalseSignatures.of(claims, [answer], [])
  end

  def assert_oracle(drawn, shape)
    klass = method_of(drawn)
    refusals = Sigfactory::FalseSignatures.refusals(shape, parameters(klass))
    refused = calls(shape).reject { |count, keywords| takes?(klass, count, keywords) }
    assert_equal refused.empty?, refusals.empty?, "def m(#{source(drawn)}) and #{shape.to_h.except(:text, :at)}: refusals #{refusals}, calls Ruby refuses #{refused.first(3)}"
  end

  def test_the_shapes_say_what_ruby_does
    Hegel.test(**SETTINGS) do |tc|
      assert_oracle(drawn(tc), drawn_shape(tc))
    end
  end

  def test_an_overload_that_allows_exactly_what_the_method_takes_yields_no_finding
    Hegel.test(**SETTINGS) do |tc|
      drawn = drawn(tc)
      assert_equal [], findings(drawn, exact(drawn))
      assert_oracle(drawn, exact(drawn))
    end
  end

  # Each change lets through a call the method cannot take, so each yields
  # one finding. A keyword the method lacks reaches a method that takes no
  # keywords as one more positional argument, which a rest takes.
  def test_each_change_that_widens_an_exact_overload_yields_one_finding
    Hegel.test(**SETTINGS) do |tc|
      drawn = drawn(tc)
      exact = exact(drawn)
      keywords = drawn.keyrest || !(drawn.keyreq + drawn.key).empty?
      changes = {
        "drop a required positional" => (exact.with(required: exact.required - 1) if exact.required.positive?),
        "add an optional beyond the method's" => (exact.with(optional: exact.optional + 1) unless drawn.rest),
        "add a keyword the method lacks" => (exact.with(optional_keywords: [*exact.optional_keywords, OTHER]) unless drawn.keyrest || (drawn.rest && !keywords && !drawn.nokey)),
        "add a rest" => (exact.with(rest: true) unless drawn.rest)
      }.compact
      tc.assume(!changes.empty?)
      name = tc.draw(sampled_from(changes.keys))
      changed = changes.fetch(name)
      assert_equal 1, findings(drawn, changed).size, "#{name} on def m(#{source(drawn)})"
      assert_oracle(drawn, changed)
    end
  end
end
