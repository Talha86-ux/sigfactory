# frozen_string_literal: true

require "test_helper"

# Plain Steep on the constructors of a belongs_to. Rails defines build_ and
# create_ for one only unless it is polymorphic, which names no model to
# build, so a call of one on a polymorphic association is refused; a def of
# the same name that the model writes itself, as delegated_type's build_
# does, is the model's own method.
class PolymorphicConstructorsTest < Minitest::Test
  def test_a_polymorphic_belongs_to_has_no_constructors
    ruby = <<~RUBY
      comment = Comment.new
      comment.reload_commentable
      comment.build_commentable
      comment.create_commentable!
      LineItem.new.build_order
    RUBY
    assert_equal ["app/probe.rb:3:8: [error] Type `(::Comment & ::Comment::_Unsaved)` does not have method `build_commentable`",
                  "app/probe.rb:4:8: [error] Type `(::Comment & ::Comment::_Unsaved)` does not have method `create_commentable!`"], Probe.check(ruby).map(&:to_s)
  end

  def test_the_models_own_build_def_stands
    comment = Shop.facts.namespace("Comment") or flunk
    build = Sigfactory::Facts::Method.new(name: "build_commentable", singleton: false, visibility: "public",
                                          parameters: [Sigfactory::Facts::Parameter.new(kind: "rest", name: "params")])
    facts = Shop.facts.with(namespaces: Shop.facts.namespaces.map { _1 == comment ? comment.with(defined_methods: comment.defined_methods + [build]) : _1 })
    ruby = <<~RUBY
      comment = Comment.new
      comment.build_commentable(1, 2)
      comment.create_commentable
    RUBY
    assert_equal ["app/probe.rb:3:8: [error] Type `(::Comment & ::Comment::_Unsaved)` does not have method `create_commentable`"], Probe.check(ruby, facts: facts).map(&:to_s)
  end
end
