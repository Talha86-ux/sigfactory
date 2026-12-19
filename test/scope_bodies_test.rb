# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "hegel"
require "sigfactory/scope_bodies"

# Rails returns what a named scope's body gives, and the relation only where
# that is nil or false, so `scope :seven, -> { 7 }` makes `Item.seven` give
# 7. A scope is written as the model's relation only where its body is
# shown to give one.
class ScopeBodiesTest < Minitest::Test
  include Hegel::Syntax::Methods

  def reading(body, name = "x") = Sigfactory::ScopeBodies.read("class Item\n  scope :#{name}, #{body}\nend\n", 2, name)

  def test_a_body_of_query_methods_nil_or_false_gives_the_relation
    ["-> { where(a: 1).order(:id) }", "-> { where.not(a: nil) }", "->(x) { limit(x) if x }", "-> { false }", "-> {}",
     "lambda { |x| x ? all : none }", "-> { self.where(a: 1) }"].each do |body|
      assert_equal Sigfactory::ScopeBodies::Reading.new(scopes: [], reason: nil), reading(body), body
    end
  end

  def test_a_body_that_ends_in_anything_else_is_refused
    { "-> { 7 }" => "its body ends with `7`", "-> { where(a: 1)[0] }" => "its body ends with `where(a: 1)[0]`",
      "-> { select { _1 } }" => "its body ends with `select { _1 }`", "-> { where }" => "its body ends with `where`",
      "-> { Other.where(a: 1) }" => "its body ends with `Other.where(a: 1)`", "-> { return 7 if a; all }" => "its body leaves with `return 7`",
      "-> { where(a: 1)&.order(:id) }" => "its body ends with `where(a: 1)&.order(:id)`",
      "-> { group(:state) }" => "its body ends with `group(:state)`", "-> { merge(Other.group(:a)) }" => "its body ends with `merge(Other.group(:a))`" }.each do |body, reason|
      assert reading(body).reason&.start_with?(reason), "#{body}: #{reading(body).reason}"
    end
  end

  # `where` with no argument gives a WhereChain, and a splat of an empty
  # array or a keyword splat of an empty hash passes none, so `where` gives
  # the relation only where an argument is written out.
  def test_a_where_that_may_pass_no_argument_is_refused
    chain = "may pass `where` no argument, and `where` with none gives a WhereChain, not a relation"
    ["-> { where(*[]) }", "-> { where(**{}) }", "->(c) { where(*c) }", "->(c) { order(:id).where(*c) }"].each do |body|
      assert reading(body).reason&.end_with?(chain), "#{body}: #{reading(body).reason}"
    end
    # A call on the WhereChain is refused too.
    refute_nil reading("->(h) { where(**h).order(:id) }").reason
    ["->(c) { where(*c, a: 1) }", "->(h) { where(**h, a: 1) }", "->(c) { where(c) }", "->(c) { order(:id).where(c, *c) }"].each do |body|
      assert_nil reading(body).reason, body
    end
  end

  # merge groups only where its argument does, so it is read as one of
  # the model itself or one written from another model's constant.
  def test_a_merge_leans_on_what_it_merges
    assert_equal ["User.active"], reading("-> { joins(:user).merge(User.active) }").scopes
    assert_equal ["fresh"], reading("-> { merge(where(a: 1).fresh) }").scopes
    assert_nil reading("-> { merge(User.where.not(a: nil)) }").reason
    ["-> { merge(User.group(:a)) }", "->(user) { merge(user) }", "-> { User.where(a: 1) }", "-> { merge(User) }"].each do |body|
      refute_nil reading(body).reason, body
    end
  end

  # A local written once outside any block or loop stands for its value,
  # and a next outside them ends the body with its value.
  def test_a_local_and_a_next_are_followed
    ["->(u) { q = where(a: 1).where.not(b: 2); u ? q.or(where(u: u)) : q }", "->(u) { next all unless u\n  where(a: u) }"].each do |body|
      assert_equal Sigfactory::ScopeBodies::Reading.new(scopes: [], reason: nil), reading(body), body
    end
    { "->(u) { next 7 unless u\n  all }" => "its body ends with `7`", "->(u) { q = where(a: 1); q = 7 if u; q }" => "its body ends with `q`, a local",
      "-> { q = q.where(a: 1); q }" => "its body ends with `q`, a local", "-> { q = group(:a); q.where(a: 1) }" => "its body ends with `q.where(a: 1)`",
      "-> { [1].each { next 7 }; all }" => "its body leaves with `next 7`", "-> { [1].each { q = 7 }; q = all; q }" => "its body ends with `q`, a local" }.each do |body, reason|
      assert reading(body).reason&.start_with?(reason), "#{body}: #{reading(body).reason}"
    end
  end

  def test_a_call_on_self_outside_the_query_methods_leans_on_a_scope
    assert_equal ["fresh"], reading("-> { fresh.where(a: 1) }").scopes
    assert_equal ["newest"], reading("-> { newest }").scopes
    assert_equal %w[first fresh], reading("-> { where(a: 1).fresh.first }").scopes
  end

  def test_the_block_must_be_the_scopes_body_and_alone_on_its_line
    text = "class Item\n  body = -> { all }\n  scope :x, body\n  scope :y, -> { all }; scope :z, -> { 7 }\nend\n"
    assert_match(/not written as the body of `scope :x`/, Sigfactory::ScopeBodies.read(text, 2, "x").reason)
    assert_match(/2 blocks start on line 4/, Sigfactory::ScopeBodies.read(text, 4, "z").reason)
  end

  # A library's macro builds the name; the line Ruby gives settles which
  # block is the body.
  def test_a_scope_whose_name_the_text_builds_is_read_from_its_line
    text = "module Macro\n  def has(name)\n    scope :\"with_\#{name}\", -> { includes(name) }\n  end\nend\n"
    assert_equal Sigfactory::ScopeBodies::Reading.new(scopes: [], reason: nil), Sigfactory::ScopeBodies.read(text, 3, "with_body")
    assert_empty Sigfactory::ScopeBodies.places("class Item\n  scope :\"with_\#{1}\", -> { all }\nend\n", "Item", "with_1")
  end

  def test_the_places_of_a_scope_are_found_in_the_class_named
    text = "module Shop\n  class Item\n    scope :x, -> { all }\n    scope :y, lambda { all }\n  end\nend\nclass Other\n  scope :x, -> { all }\nend\nclass Shop::Item\n  scope :x, -> { none }\nend\n"
    assert_equal [3, 11], Sigfactory::ScopeBodies.places(text, "Shop::Item", "x").sort
    assert_equal [4], Sigfactory::ScopeBodies.places(text, "Shop::Item", "y")
    assert_equal [8], Sigfactory::ScopeBodies.places(text, "Other", "x")
    assert_empty Sigfactory::ScopeBodies.places(text, "Item", "x")
  end

  # Whatever branches the body ends in, it is shown exactly when every one
  # of them gives nil, false, or a query method's relation.
  def test_a_branching_body_is_shown_when_every_branch_is
    leaves = ["where(a: 1)", "order(:id)", "nil", "false", "all", "7", "where(a: 1).first", "\"s\""]
    shown = ["where(a: 1)", "order(:id)", "nil", "false", "all"]
    Hegel.test(test_cases: 60, seed: 23) do |tc|
      picked = tc.draw(arrays(sampled_from(leaves), min_size: 1, max_size: 4))
      body = picked.drop(1).each_with_index.reduce(picked.first) { |text, (leaf, i)| "(c#{i} ? #{leaf} : #{text})" }
      result = reading("->(c0, c1, c2) { #{body} }")
      assert_equal picked.all? { shown.include?(_1) }, result.reason.nil? && result.scopes.empty?, body
    end
  end

  # The booted shop: a scope whose body gives a number is untyped, and one
  # that leans on it is too, while the shop's other scopes keep the relation.
  def test_the_booted_app_types_only_the_scopes_it_shows
    Shop.require!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      coupon = File.read(File.join(dir, "app/models/coupon.rb"))
      Probe.write(dir, "app/models/coupon.rb", coupon.sub("  attribute :code", "  scope :seven, -> { 7 }\n  scope :after_seven, -> { seven.where(code: \"A\") }\n  scope :coded, -> { where.not(code: nil) }\n  scope :paid, -> { joins(:orders).merge(Order.where(status: \"paid\")) }\n  scope :by_status, -> { joins(:orders).merge(Order.group(:status)) }\n  scope :probe, -> { where(*[]) }\n\n  attribute :code"))
      status, _, err = Shop.sigfactory(dir, "rbs")
      assert_equal 0, status, err
      signature = File.read(File.join(dir, "sig/sigfactory/coupon.rbs"))
      assert_includes signature, "def self.seven: (*untyped, **untyped) -> untyped"
      assert_includes signature, "def self.after_seven: (*untyped, **untyped) -> untyped"
      assert_includes signature, "def self.coded: (*untyped, **untyped) -> (::Coupon::ActiveRecord_Relation | ::Coupon::ActiveRecord_AssociationRelation)"
      assert_includes signature, "def self.paid: (*untyped, **untyped) -> (::Coupon::ActiveRecord_Relation | ::Coupon::ActiveRecord_AssociationRelation)"
      assert_includes signature, "def self.by_status: (*untyped, **untyped) -> untyped"
      # Rails answers this one with a WhereChain.
      assert_includes signature, "def self.probe: (*untyped, **untyped) -> untyped"

      status, out, err = Shop.sigfactory(dir, "untyped")
      assert_equal 0, status, err
      assert_includes out, "its body ends with `7`, which sigfactory does not know to give a relation, so sigfactory leaves it untyped"
      assert_includes out, "its body calls seven, which is not shown to be a scope that gives the relation, so sigfactory leaves it untyped"
    end
  end
  def test_an_association_or_a_default_scope_is_read_from_its_own_call
    text = "class Item\n  has_many :parts, -> { where(a: 1) }\n  has_many :rows, -> { group(:a) }\n  default_scope { order(:id) }\n  default_scope -> { 7 }\n  has_many :other, -> { all }\nend\n"
    assert_nil Sigfactory::ScopeBodies.read(text, 2, "parts", :association).reason
    assert_match(/ends with `group\(:a\)`/, Sigfactory::ScopeBodies.read(text, 3, "rows", :association).reason)
    assert_nil Sigfactory::ScopeBodies.read(text, 4, "", :default_scope).reason
    assert_match(/ends with `7`/, Sigfactory::ScopeBodies.read(text, 5, "", :default_scope).reason)
    assert_match(/not written as the body of `an association :parts`/, Sigfactory::ScopeBodies.read(text, 6, "parts", :association).reason)
    assert_match(/not written as the body of `scope :parts`/, Sigfactory::ScopeBodies.read(text, 2, "parts").reason)
  end

  # The booted shop: a default scope that groups leaves the reads a group
  # changes untyped on the model, its relation, its association relation,
  # and its proxy, and an association's scope that groups leaves them
  # untyped on the proxy and the association relation of the
  # association's model alone.
  def test_the_booted_app_leaves_a_grouped_read_untyped
    Shop.require!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      coupon = File.read(File.join(dir, "app/models/coupon.rb"))
      Probe.write(dir, "app/models/coupon.rb", coupon.sub("  attribute :code", "  default_scope { group(:code) }\n\n  attribute :code"))
      customer = File.read(File.join(dir, "app/models/customer.rb"))
      Probe.write(dir, "app/models/customer.rb", customer.sub("  has_many :orders,", "  has_many :grouped_orders, -> { group(:status) }, class_name: \"Order\"\n  has_many :orders,"))
      status, _, err = Shop.sigfactory(dir, "rbs")
      assert_equal 0, status, err
      untyped = "minimum: (*untyped, **untyped) ?{ (untyped) -> untyped } -> untyped"
      coupon = File.read(File.join(dir, "sig/sigfactory/coupon.rbs"))
      assert_equal 4, coupon.scan(untyped).size, coupon
      order = File.read(File.join(dir, "sig/sigfactory/order.rbs"))
      assert_equal 2, order.scan(untyped).size
      assert_includes order, "def self.minimum: [T1, T2] (:id column) -> ::Order::Id?"

      status, out, err = Shop.sigfactory(dir, "untyped")
      assert_equal 0, status, err
      assert_includes out, "its default scope is not shown to give a relation that nothing groups (its body ends with `group(:code)`"
      assert_includes out, "the scope of Customer#grouped_orders is not shown to give a relation that nothing groups (its body ends with `group(:status)`"
    end
  end
  # A has_many :through whose through association the model does not
  # have raises on every read, and Active Record cannot say its class:
  # the booted app still gives its facts, and it groups no model's reads.
  def test_a_through_association_with_no_through_leaves_the_reads_typed
    Shop.require!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      customer = File.read(File.join(dir, "app/models/customer.rb"))
      Probe.write(dir, "app/models/customer.rb", customer.sub("  has_many :orders,", "  has_many :lost_orders, -> { group(:status) }, through: :nowhere\n  has_many :orders,"))
      status, _, err = Shop.sigfactory(dir, "rbs")
      assert_equal 0, status, err
      assert_includes File.read(File.join(dir, "sig/sigfactory/order.rbs")), "def self.minimum: [T1, T2] (:id column) -> ::Order::Id?"
    end
  end
end
