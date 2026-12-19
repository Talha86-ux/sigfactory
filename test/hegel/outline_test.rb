# frozen_string_literal: true

require "test_helper"
require "hegel"

# A class or module body drawn from the forms Outline reads, loaded into
# Ruby: whatever the body, what Outline reads from its text is what Ruby
# reports once it is loaded. Its methods, by the files Reflect would count
# them from, with their visibility and Method#parameters; its mixins, in
# the order Ruby mixed them in; its constants; and a Struct or Data class's
# members.
class OutlinePropertyTest < Minitest::Test
  include Hegel::Syntax::Methods

  SETTINGS = { test_cases: 300, seed: 11 }.freeze
  FILE = "(outline property)"
  NAMES = %w[alpha beta gamma valid? reset! initialize respond_to_missing? to_s].freeze
  MIXINS = %w[Mixin0 Mixin1 Mixin2].freeze
  CONSTANTS = %w[LIMIT RATES].freeze
  VISIBILITIES = %w[public private protected].freeze

  # A body drawn one statement at a time. Ruby refuses a visibility call,
  # an alias, or a removal that names a method the class does not have, so
  # each side's names so far are kept.
  class Body
    attr_reader :lines

    def initialize(tc, kind)
      @tc = tc
      @kind = kind
      @lines = []
      @sides = { false => [], true => [] }
      @constants = []
      @parameter = 0
    end

    def draw(test, count)
      count.times { statement(test) }
      self
    end

    private

    def draw_value(generator) = @tc.draw(generator)

    def name(test) = draw_value(test.sampled_from(NAMES))

    def defined(singleton) = @sides[singleton]

    def add(singleton, name) = (@sides[singleton] |= [name])

    # Ruby warns when initialize is removed.
    def removable(singleton) = defined(singleton) - ["initialize"]

    def statement(test, singleton: false)
      forms = %i[def bare_visibility attr include]
      forms += %i[defs singleton_block extend constant] unless singleton
      forms += %i[module_function] if @kind == "module" && !singleton
      forms += %i[visibility alias alias_method] unless defined(singleton).empty?
      forms += %i[remove] unless removable(singleton).empty?
      forms += %i[class_visibility] unless singleton || defined(true).empty?
      forms += %i[module_function_of] if @kind == "module" && !singleton && !defined(false).empty?
      forms += %i[private_constant] unless singleton || @constants.empty?
      send(:"form_#{draw_value(test.sampled_from(forms))}", test, singleton)
    end

    def form_def(test, singleton)
      method = name(test)
      prefix = draw_value(test.booleans) ? "#{draw_value(test.sampled_from(VISIBILITIES))} " : ""
      @lines << "#{prefix}def #{method}#{parameters(test)}; end"
      add(singleton, method)
      # A module function's copy is a class method too.
      add(true, method) if @module_function && !singleton
    end

    def form_defs(test, _singleton)
      method = name(test)
      @lines << "def self.#{method}#{parameters(test)}; end"
      add(true, method)
    end

    def form_bare_visibility(test, singleton)
      @lines << draw_value(test.sampled_from(VISIBILITIES))
      @module_function = false unless singleton
    end

    def form_visibility(test, singleton)
      names = draw_value(test.arrays(test.sampled_from(defined(singleton)), min_size: 1, max_size: 2, unique: true))
      written = draw_value(test.booleans) ? "[#{names.map { ":#{_1}" }.join(", ")}]" : names.map { %("#{_1}") }.join(", ")
      @lines << "#{draw_value(test.sampled_from(VISIBILITIES))} #{written}"
    end

    def form_class_visibility(test, _singleton)
      method = draw_value(test.sampled_from(defined(true)))
      @lines << "#{draw_value(test.sampled_from(%w[private_class_method public_class_method]))} :#{method}"
    end

    def form_attr(test, singleton)
      macro = draw_value(test.sampled_from(%w[attr_reader attr_writer attr_accessor attr]))
      names = draw_value(test.arrays(test.sampled_from(%w[size label]), min_size: 1, max_size: 2, unique: true))
      prefix = draw_value(test.booleans) ? "#{draw_value(test.sampled_from(VISIBILITIES))} " : ""
      @lines << "#{prefix}#{macro} #{names.map { ":#{_1}" }.join(", ")}"
      names.each do |attribute|
        add(singleton, attribute) unless macro == "attr_writer"
        add(singleton, "#{attribute}=") if %w[attr_writer attr_accessor].include?(macro)
      end
    end

    def form_alias(test, singleton)
      old = draw_value(test.sampled_from(defined(singleton)))
      added = draw_value(test.sampled_from(%w[copy other]))
      @lines << "alias #{added} #{old}"
      add(singleton, added)
    end

    def form_alias_method(test, singleton)
      old = draw_value(test.sampled_from(defined(singleton)))
      added = draw_value(test.sampled_from(%w[copy other]))
      @lines << "#{draw_value(test.booleans) ? "private " : ""}alias_method :#{added}, :#{old}"
      add(singleton, added)
    end

    def form_remove(test, singleton)
      method = draw_value(test.sampled_from(removable(singleton)))
      @lines << "#{draw_value(test.sampled_from(%w[remove_method undef_method]))} :#{method}"
      @sides[singleton] -= [method]
    end

    def form_singleton_block(test, _singleton)
      @lines << "class << self"
      draw_value(test.integers(min_value: 0, max_value: 4)).times { statement(test, singleton: true) }
      @lines << "end"
    end

    def form_include(test, _singleton) = mix(test, "include")

    def form_extend(test, _singleton) = mix(test, "extend")

    def mix(test, macro)
      @lines << "#{macro} #{draw_value(test.arrays(test.sampled_from(MIXINS), min_size: 1, max_size: 3, unique: true)).join(", ")}"
    end

    def form_constant(test, _singleton)
      constant = draw_value(test.sampled_from(CONSTANTS))
      # A second plain assignment would warn.
      @lines << (@constants.include?(constant) ? "#{constant} ||= 2" : "#{constant} = 1")
      @constants |= [constant]
    end

    def form_private_constant(test, _singleton)
      @lines << "private_constant :#{draw_value(test.sampled_from(@constants))}"
    end

    def form_module_function(_test, _singleton)
      @lines << "module_function"
      @module_function = true
    end

    def form_module_function_of(test, _singleton)
      method = draw_value(test.sampled_from(defined(false)))
      @lines << "module_function :#{method}"
      add(true, method)
    end

    def next_parameter = "p#{@parameter += 1}"

    # A parameter list Ruby accepts: required ones, some destructured,
    # optional ones, a rest, required ones after it, keywords, a keyword
    # rest or **nil, and a block, each named or anonymous; or `...` after
    # required ones.
    def parameters(test)
      if draw_value(test.integers(min_value: 0, max_value: 6)).zero?
        leading = Array.new(draw_value(test.integers(min_value: 0, max_value: 1))) { next_parameter }
        return "(#{[*leading, "..."].join(", ")})"
      end
      list = []
      draw_value(test.integers(min_value: 0, max_value: 2)).times do
        list << (draw_value(test.booleans) ? next_parameter : "(#{next_parameter}, #{next_parameter})")
      end
      draw_value(test.integers(min_value: 0, max_value: 2)).times { list << "#{next_parameter} = nil" }
      list << { named: "*#{next_parameter}", anonymous: "*", none: nil }.fetch(draw_value(test.sampled_from(%i[named anonymous none])))
      list << next_parameter if draw_value(test.booleans)
      keywords = draw_value(test.integers(min_value: 0, max_value: 2))
      keywords.times { list << (draw_value(test.booleans) ? "#{next_parameter}:" : "#{next_parameter}: nil") }
      rests = keywords.zero? ? %i[named anonymous nokey none] : %i[named anonymous none]
      list << { named: "**#{next_parameter}", anonymous: "**", nokey: "**nil", none: nil }.fetch(draw_value(test.sampled_from(rests)))
      list << { named: "&#{next_parameter}", anonymous: "&", none: nil }.fetch(draw_value(test.sampled_from(%i[named anonymous none])))
      "(#{list.compact.join(", ")})"
    end
  end

  def record(tc)
    case tc.draw(sampled_from(%i[none struct data]))
    when :struct
      option = tc.draw(sampled_from(["", ", keyword_init: true", ", keyword_init: false"]))
      "  Pair = Struct.new(:left, :right#{option}) do\n    def sum(scale = 1) = left\n  end\n"
    when :data then "  Pair = Data.define(:left, :right)\n"
    else ""
    end
  end

  def draw_text(tc, wrapper)
    kind = tc.draw(sampled_from(%w[class module]))
    superclass = kind == "class" && tc.draw(booleans) ? " < Base" : ""
    body = Body.new(tc, kind).draw(self, tc.draw(integers(min_value: 0, max_value: 10)))
    <<~RUBY
      module #{wrapper}
        #{MIXINS.map { "module #{_1}; end" }.join("\n  ")}
        class Base; end
      #{record(tc)}  #{kind} Subject#{superclass}
          #{body.lines.join("\n    ")}
        end
      end
    RUBY
  end

  # What Ruby reports of a loaded class or module: every method of its
  # own, except the ones Struct and Data define in C for the members.
  # Reflect counts a method by its place in a file, which Ruby does not give
  # a module's alias of an attribute, so the text counts here instead.
  def methods_in_ruby(mod)
    record = mod.is_a?(Class) && (mod < Struct || mod < Data)
    found = [[mod, false], [mod.singleton_class, true]].flat_map do |holder, singleton|
      VISIBILITIES.flat_map do |visibility|
        holder.public_send(:"#{visibility}_instance_methods", false).filter_map do |name|
          method = holder.instance_method(name)
          next if record && method.source_location.nil?

          parameters = method.parameters.map { |kind, parameter| Sigfactory::Facts::Parameter.new(kind: kind.to_s, name: parameter&.to_s) }
          # Ruby names every parameter of a method written in Ruby; only attr_writer
          # (and attr_accessor) makes a writer whose one parameter has no name.
          # The outline marks a writer of the instance side only, as Outline#put does,
          # and an alias of one, whose own source location Ruby leaves nil.
          writer = !singleton && method.parameters == [[:req]] && !holder.instance_method(method.original_name).source_location.nil?
          Sigfactory::Facts::Method.new(name: name.to_s, singleton: singleton, visibility: visibility, parameters: parameters, attribute_writer: writer)
        end
      end
    end
    found.sort_by { [_1.singleton ? 1 : 0, _1.name] }
  end

  # Minitest refuses assert_equal with nil expected.
  def same(expected, actual, message) = expected.nil? ? assert_nil(actual, message) : assert_equal(expected, actual, message)

  def mixins_in_ruby(ancestors) = ancestors.reject { _1.is_a?(Class) }.reverse.map(&:name)

  def test_what_outline_reads_is_what_ruby_reports
    count = 0
    Hegel.test(**SETTINGS) do |tc|
      wrapper = "OutlineProbe#{count += 1}"
      text = draw_text(tc, wrapper)
      outlines = Sigfactory::Outline.of(text)
      known = outlines.map(&:name)
      read = outlines.to_h { [_1.name, Sigfactory::Signatures.resolved(_1, ->(name) { known.include?(name) })] }
      begin
        TOPLEVEL_BINDING.eval(text, FILE)
        read.each_value do |namespace|
          mod = Object.const_get(namespace.name)
          message = "#{namespace.name} in\n#{text}"
          assert_equal methods_in_ruby(mod), namespace.defined_methods, message
          own = mod.is_a?(Class) ? mod.superclass : nil
          assert_equal mixins_in_ruby(mod.ancestors.drop(1) - (own&.ancestors || [])), namespace.includes, message
          assert_equal mixins_in_ruby(mod.singleton_class.ancestors.drop(1) - (own ? own.singleton_class : Module).ancestors), namespace.extends, message
          constants = mod.constants(false).reject { (value = mod.const_get(_1)).is_a?(Module) && value.name == "#{mod.name}::#{_1}" }
          # Ruby lists no private constant, so those are held to const_defined?.
          hidden = namespace.constants - constants.map(&:to_s)
          assert_equal constants.map(&:to_s).sort, namespace.constants - hidden, message
          hidden.each { assert mod.const_defined?(_1, false), "#{_1} is not defined: #{message}" }
          next unless mod.is_a?(Class)

          same own.equal?(Object) ? nil : own.name, namespace.superclass, message
          members = mod < Struct || mod < Data ? mod.members.map(&:to_s) : nil
          same members, namespace.record&.fields, message
          same((mod.keyword_init? if mod < Struct), namespace.record&.keyword_init, message) if members
        end
      ensure
        Object.send(:remove_const, wrapper) if Object.const_defined?(wrapper, false)
      end
    end
  end
end
