# frozen_string_literal: true

require "test_helper"

# Plain Steep on a module the app mixes into a library class, as an
# initializer does with `ActiveSupport.on_load(:active_record) { include M }`:
# its methods run on that class, so a call in one is checked on it. The
# facts are those of the shop with an RBS collection, where a signature
# declares the library class and the facts hold what was mixed in as a
# patch.
class PatchedModuleTest < Minitest::Test
  PATCH = Sigfactory::Facts::Patch.new(name: "ActiveRecord::Base", kind: "class", library: "activerecord", includes: ["Archivable"], extends: ["Archivable::ClassMethods"], prepends: [], defined_methods: [],
                                     library_methods: [], ruby: false, ancestors: [], superclasses: [], extended: [])

  def test_the_methods_of_a_module_mixed_into_a_library_class_run_on_it
    # Reflect names the module class_methods makes, which the source alone
    # does not declare.
    class_methods = Sigfactory::Facts::Namespace.new(
      name: "Archivable::ClassMethods", kind: "module", superclass: nil, includes: [], extends: [], self_type: nil,
      constants: [], record: nil, url_helpers: nil, generated_methods: [], mailer_prefixes: [], mailer_actions: [], prepends: [], gem_methods: [],
      defined_methods: [
        Sigfactory::Facts::Method.new(name: "archived_by", singleton: false, visibility: "public", parameters: [Sigfactory::Facts::Parameter.new(kind: "req", name: "name")])
      ]
    )
    facts = Shop::Collection.facts.with(patches: [*Shop::Collection.facts.patches, PATCH], namespaces: [*Shop::Collection.facts.namespaces, class_methods].sort_by(&:name))
    ruby = <<~RUBY
      module Archivable
        extend ActiveSupport::Concern

        class_methods do
          def archived_by(name)
            has_many(name)
            has_mny(name)
          end
        end

        def archive_note
          archive_label
        end

        private

        def archive_label = "archived"
      end
    RUBY
    assert_equal ["app/probe.rb:7:6: [error] Type `singleton(::ActiveRecord::Base)` does not have method `has_mny`"],
                 Probe.check(ruby, facts: facts, outlined: true, collection: true).map(&:to_s)
  end

  # Its included block runs on that class too.
  def test_the_included_block_of_a_module_mixed_into_a_library_class_runs_on_it
    facts = Shop::Collection.facts.with(patches: [*Shop::Collection.facts.patches, PATCH.with(extends: [])])
    ruby = <<~RUBY
      module Archivable
        extend ActiveSupport::Concern

        included do
          has_many :archives
          has_mny :archives
        end
      end
    RUBY
    assert_equal ["app/probe.rb:6:4: [error] Type `singleton(::ActiveRecord::Base)` does not have method `has_mny`"],
                 Probe.check(ruby, facts: facts, outlined: true, collection: true).map(&:to_s)
  end
end

# Plain Steep on the class methods of a concern that several classes
# include: they run on the class, which the concern's self type stands
# for, and which each of those classes extends with the concern's module.
# The first concern stands on a controller class that the Rails signatures
# declare, so its facts are those of the shop with an RBS collection.
class ConcernClassMethodsTest < Minitest::Test
  def namespace(name, **fields)
    Sigfactory::Facts::Namespace.new(
      name: name, kind: "module", superclass: nil, includes: [], extends: [], self_type: nil, constants: [], defined_methods: [],
      record: nil, url_helpers: nil, generated_methods: [], mailer_prefixes: [], mailer_actions: [], prepends: [], gem_methods: [], **fields
    )
  end

  def test_one_model_gives_a_concern_its_scope_and_sibling_method
    shop = Shop.facts
    methods = shop.namespace("Order::Printable::ClassMethods")
    sibling = methods.defined_methods.fetch(0).with(name: "print_labels")
    updated = methods.with(defined_methods: methods.defined_methods + [sibling])
    facts = shop.with(namespaces: shop.namespaces.map { _1 == methods ? updated : _1 })
    ruby = <<~RUBY
      module Order::Printable
        extend ActiveSupport::Concern
        class_methods do
          def printable_count
            printable.count
          end

          def print_labels
            printable_count
            printble_count
          end
        end
      end
    RUBY
    assert_equal ["app/probe.rb:10:6: [error] Type `singleton(::Order)` does not have method `printble_count`"],
                 Probe.check(ruby, facts: facts, outlined: true).map(&:to_s)
  end

  def test_the_class_methods_of_a_concern_answer_each_other_and_the_self_type
    methods = %w[open_gate close_gate].map { Sigfactory::Facts::Method.new(name: _1, singleton: false, visibility: "public", parameters: []) }
    added = [
      namespace("Gate", extends: ["ActiveSupport::Concern"], self_type: "ActionController::Base"),
      namespace("Gate::ClassMethods", defined_methods: methods)
    ]
    facts = Shop::Collection.facts.with(namespaces: [*Shop::Collection.facts.namespaces, *added].sort_by(&:name))
    ruby = <<~RUBY
      module Gate
        extend ActiveSupport::Concern

        class_methods do
          def open_gate
            close_gate
            rate_limit(to: 1, within: 1)
            clos_gate
          end

          def close_gate
          end
        end
      end
    RUBY
    assert_equal ["app/probe.rb:8:6: [error] Type `(singleton(::ActionController::Base) & ::Gate::ClassMethods)` does not have method `clos_gate`"],
                 Probe.check(ruby, facts: facts, outlined: true, collection: true).map(&:to_s)
  end
end

# Plain Steep on a concern that several models include: it can call what
# those models all have, written alike, such as a shared association's ids.
class SharedRecordTest < Minitest::Test
  def test_a_concern_of_several_models_calls_what_they_share
    ruby = <<~RUBY
      module Labelled
        def order_count
          order_ids.map(&:value)
          ordr_ids
        end
      end
    RUBY
    assert_equal ["app/probe.rb:2:6: [warning] Method `::Labelled#order_count` is not declared in RBS",
                  "app/probe.rb:4:4: [error] Type `(::Object & ::ApplicationRecord & ::Labelled::_Shared & ::Labelled)` does not have method `ordr_ids`"],
                 Probe.check(ruby).map(&:to_s)
  end

  # Its defs run on one of the models, so with the notes the command adds
  # self is the union of them: a call reaches each model's own method,
  # which a refactoring tool can follow, where the shared interface is
  # structural.
  def test_the_defs_of_a_concern_of_several_models_run_on_one_of_them
    ruby = <<~RUBY
      module Labelled
        def order_count
          order_ids.map(&:value)
          self.class.label_prefix
          ordr_ids
        end
      end
    RUBY
    assert_equal ["app/probe.rb:5:4: [error] Type `(::Coupon | ::Customer)` does not have method `ordr_ids`"],
                 Probe.check(ruby, outlined: true).map(&:to_s)
  end

  # Its class methods run on each class that extends their module, so
  # self is the union of those classes: a call reaches each one's own
  # scope, where the concern's self type holds only what they share.
  def test_the_class_methods_of_a_concern_of_several_models_run_on_each
    ruby = <<~RUBY
      module Labelled
        extend ActiveSupport::Concern

        class_methods do
          def label_prefix
            newest_first.first
            newest_frst
            model_name.human
          end
        end
      end
    RUBY
    assert_equal ["app/probe.rb:7:6: [error] Type `(singleton(::Coupon) | singleton(::Customer))` does not have method `newest_frst`"],
                 Probe.check(ruby, outlined: true).map(&:to_s)
  end

  # A library class that extends the module runs it too, so self stays
  # the concern's self type.
  def test_class_methods_a_library_class_also_takes_keep_the_self_type
    patch = Shop.facts.patches.first.with(extends: [*Shop.facts.patches.first.extends, "Labelled::ClassMethods"])
    facts = Shop.facts.with(patches: [patch, *Shop.facts.patches.drop(1)])
    _, self_of, = Sigfactory::Signatures.known(facts, Shop.declarations, Shop.outlines)
    assert_equal "singleton(::ApplicationRecord) & ::Labelled::ClassMethods", self_of.call("Labelled::ClassMethods")
    _, self_of, = Sigfactory::Signatures.known(Shop.facts, Shop.declarations, Shop.outlines)
    assert_equal "singleton(::Coupon) | singleton(::Customer)", self_of.call("Labelled::ClassMethods")
  end

  # A library class the app mixes the concern into runs it too, and the
  # facts list none of its objects, so self stays the shared interface and
  # the interface names no classes.
  def test_a_concern_a_library_class_also_takes_keeps_the_shared_self
    patch = Shop.facts.patches.first.with(includes: [*Shop.facts.patches.first.includes, "Labelled"])
    facts = Shop.facts.with(patches: [patch, *Shop.facts.patches.drop(1)])
    _, self_of, = Sigfactory::Signatures.known(facts, Shop.declarations, Shop.outlines)
    assert_equal "::Coupon | ::Customer", Sigfactory::Signatures.known(Shop.facts, Shop.declarations, Shop.outlines)[1].call("Labelled")
    assert_nil self_of.call("Labelled")
    refute_includes Sigfactory::Signatures.of(facts, Shop.declarations, Shop.outlines).fetch("labelled.rbs"), "implemented_by"
  end

  # self.class there answers the concern's class methods, and a model's
  # own class still answers what that model alone has.
  def test_the_class_of_a_concern_of_several_models_has_its_class_methods
    ruby = <<~RUBY
      module Labelled
        def heading
          self.class.label_prefix
          self.class.lable_prefix
        end
      end

      class Probe
        def run(customer)
          customer.class.has_one(:last_order, -> { all })
        end
      end
    RUBY
    rbs = "module Labelled\n  def heading: () -> untyped\nend\n\nclass Probe\n  def run: (::Customer) -> untyped\nend\n"
    assert_equal ["app/probe.rb:4:15: [error] Type `(singleton(::ApplicationRecord) & ::Labelled::ClassMethods)` does not have method `lable_prefix`"],
                 Probe.check(ruby, rbs: rbs).map(&:to_s)
  end
end

# Plain Steep on a callback block in a concern's included block: Ruby runs
# it on each record, so it reaches the concern's own private methods.
class CallbackBlockTest < Minitest::Test
  def test_a_callback_block_of_a_concern_runs_on_the_record
    ruby = <<~RUBY
      module Labelled
        extend ActiveSupport::Concern

        included do
          before_save do
            tidy_label
            tidy_lable
          end
        end

        private

        def tidy_label = nil
      end
    RUBY
    rbs = "module Labelled\n  private def tidy_label: () -> nil\nend\n"
    assert_equal ["app/probe.rb:7:6: [error] Type `(::ApplicationRecord & ::Labelled)` does not have method `tidy_lable`"],
                 Probe.check(ruby, rbs: rbs, outlined: true).map(&:to_s)
  end
end
