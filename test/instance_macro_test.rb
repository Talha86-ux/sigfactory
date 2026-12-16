# frozen_string_literal: true

require "test_helper"

# Plain Steep on the callback macros of a class of Rails that no signature
# declares: the booted app reports each on the module that defines it, and
# Rails runs its block, its lambdas, and the lambdas of `if:` and `unless:`
# on an instance, so a call in one is checked on the instance.
class InstanceMacroTest < Minitest::Test
  Facts = Sigfactory::Facts

  def parameter(kind, name = nil) = Facts::Parameter.new(kind: kind, name: name)

  def method_fact(name, parameters, visibility: "public")
    Facts::Method.new(name: name, singleton: false, visibility: visibility, parameters: parameters)
  end

  def namespace(name, kind, superclass: nil, extends: [], methods: [], constants: [])
    Facts::Namespace.new(name: name, kind: kind, superclass: superclass, includes: [], extends: extends, self_type: nil, constants: constants, record: nil,
                         url_helpers: nil, generated_methods: [], mailer_prefixes: [], mailer_actions: [], prepends: [], gem_methods: [], defined_methods: methods)
  end

  # Active Job as Reflect reports it where no signature declares it, and a
  # job of the app's with a private method.
  def facts(callbacks: [parameter("rest", "filters")])
    macros = %w[before_perform around_perform after_perform after_enqueue].map { method_fact(_1, callbacks) }
    rescues = [method_fact("rescue_from", [parameter("rest", "klasses"), parameter("key", "with")])]
    outside = [
      namespace("ActiveJob", "module"),
      namespace("ActiveJob::Base", "class", extends: %w[ActiveJob::Callbacks::ClassMethods ActiveSupport::Rescuable::ClassMethods]),
      namespace("ActiveJob::Callbacks", "module"),
      namespace("ActiveJob::Callbacks::ClassMethods", "module", methods: macros),
      namespace("ActiveSupport::Rescuable", "module"),
      namespace("ActiveSupport::Rescuable::ClassMethods", "module", methods: rescues)
    ].map { Facts::Outside.new(library: "activejob", namespace: _1) }
    job = namespace("SweepJob", "class", superclass: "ActiveJob::Base", methods: [method_fact("note", [], visibility: "private")], constants: ["FILTERS"])
    Shop.facts.with(namespaces: (Shop.facts.namespaces + [job]).sort_by(&:name), outside: Shop.facts.outside + outside)
  end

  JOB = <<~RUBY
    class SweepJob < ActiveJob::Base
      FILTERS = [:note].freeze
      before_perform { note }
      before_perform { nte }
      before_perform :note, if: -> { note }, unless: :busy?
      before_perform :note, if: -> { nte }
      before_perform -> { note }, ->(job) { job.class && note }
      before_perform -> { nte }, unless: nil
      around_perform ->(job, block) { block.call if note }
      after_perform(*FILTERS, if: -> { note })
      after_enqueue :note, if: [:busy?, false]
      rescue_from(StandardError) { note }
      rescue_from(StandardError) { |error| nte }
      rescue_from StandardError, with: :note

      private

      def note = nil
    end
  RUBY

  def test_a_block_and_a_lambda_of_a_callback_macro_run_on_the_instance
    assert_equal ["app/probe.rb:4:19: [error] Type `::SweepJob` does not have method `nte`",
                  "app/probe.rb:6:33: [error] Type `::SweepJob` does not have method `nte`",
                  "app/probe.rb:8:22: [error] Type `::SweepJob` does not have method `nte`",
                  "app/probe.rb:13:39: [error] Type `::SweepJob` does not have method `nte`"],
                 Probe.check(JOB, facts: facts).map(&:to_s)
  end

  # A macro whose shape has no place for the options keeps the shape the
  # booted app reported, and its lambdas stay the class's.
  def test_a_macro_of_another_shape_stays_untyped
    written = Sigfactory::Signatures.of(facts(callbacks: [parameter("req", "filter")]), Shop.declarations, Shop.outlines)
    assert_includes written.fetch("active_job/callbacks/class_methods.rbs"), "  def before_perform: (untyped filter) ?{ (untyped) -> untyped } -> untyped\n"
  end

  def test_the_signature_of_a_callback_macro
    written = Sigfactory::Signatures.of(facts, Shop.declarations, Shop.outlines)
    callback = "^(instance, ?untyped) [self: instance] -> untyped"
    options = "?if: (#{callback}) | T, ?unless: (#{callback}) | T, **untyped"
    block = "?{ (?) [self: instance] -> untyped } -> untyped"
    assert_includes written.fetch("active_job/callbacks/class_methods.rbs"), <<~RBS.gsub(/^(?=.)/, "  ")
      def before_perform: [T] (*#{callback} filters, #{options}) #{block}
                        | [T] (*untyped filters, #{options}) #{block}
    RBS
    assert_includes written.fetch("active_support/rescuable/class_methods.rbs"), "  def rescue_from: (*untyped klasses, ?with: untyped) #{block}\n"
  end

  # The options of a method that names them itself take the type in place,
  # and the ones it takes as a hash are added with any other keyword.
  def test_parameters_with_typed_options
    named = [parameter("keyreq", "to"), parameter("key", "with"), parameter("keyrest", "options")]
    assert_equal "(to: untyped, ?with: Proc, **untyped options)", Sigfactory::Signatures.parameters(named, options: { "with" => "Proc" })
    assert_equal "(*Proc names, ?with: Proc, **untyped)", Sigfactory::Signatures.parameters([parameter("rest", "names")], rest: "Proc", options: { "with" => "Proc" })
    assert_equal "(?untyped options, ?with: Proc, **untyped)", Sigfactory::Signatures.parameters([parameter("opt", "options")], options: { "with" => "Proc" })
  end
end
