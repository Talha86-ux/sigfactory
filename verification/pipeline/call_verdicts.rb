# frozen_string_literal: true

# Calls on the shop and the verdict each one should get from the signatures
# the pipeline writes for the shop: accepted, or refused by the type checker.
# The early shop chain held these verdicts against signatures of its own;
# this file holds them against the pipeline's, so a change that loses a
# verdict fails here. A verdict the pipeline does not give yet is a known
# hole, named in call_holes.txt. That list may only shrink: a hole that
# closes fails the run until its line goes too.
#
# The shop is the subject, not a contract: nothing here is written for
# other apps, and no signature a gem user gets stands on it. The calls on
# the app's own methods (its services, its test helpers) stay out, because
# the pipeline writes untyped skeletons for them on purpose.
require "fileutils"
require "tmpdir"
require_relative "../../lib/sigfactory/scarp_project"

module Pipeline
  module CallVerdicts
    SHOP = File.expand_path("../../test/fixture/shop", __dir__)
    HOLES = File.join(__dir__, "call_holes.txt")
    # The count of known holes, which may only go down: a lost verdict is a
    # failure to fix, not a hole to add.
    HOLE_LIMIT = 83

    # A call is one method of a probe class: its body is the code, and the
    # signature gives it the argument and the result the verdict is about.
    Call = Data.define(:group, :name, :code, :given, :returns, :refused)
    # A file is a checked file of the pipeline, kept or changed by subs, and
    # the verdict is about one of its lines.
    Line = Data.define(:group, :name, :path, :subs, :line, :refused)

    class Group
      attr_reader :cases, :superclass

      def initialize(name, superclass)
        @name = name
        @superclass = superclass
        @cases = []
      end

      def accepts(name, code, given: nil, returns: "untyped") = add(name, code, given, returns, false)
      def refuses(name, code, given: nil, returns: "untyped") = add(name, code, given, returns, true)

      # The line of a checked file, as the pipeline wrote it or with each
      # [from, to] of subs made once.
      def line_accepted(name, path, line, subs: []) = @cases << Line.new(@name, name, path, subs, line, false)
      def line_refused(name, path, line, subs:) = @cases << Line.new(@name, name, path, subs, line, true)

      private

      def add(name, code, given, returns, refused)
        @cases << Call.new(@name, name, code, given, returns, refused)
      end
    end

    def self.groups = @groups ||= {}

    def self.group(name, superclass: nil, &block)
      group = Group.new(name, superclass)
      group.instance_eval(&block)
      groups[name] = group
    end

    def self.key(item) = "#{item.group}: #{item.name}"

    def self.probe_name(index) = "ShopCalls#{index}"

    # Writes the probes into a copy of the checked folder, checks only them,
    # and gives each case's key with whether the checker refused it.
    def self.verdicts(checked)
      Dir.mktmpdir do |dir|
        FileUtils.cp_r("#{checked}/sig", dir)
        steepfile = File.read("#{checked}/Steepfile")
        raise "The checked Steepfile changed shape" unless steepfile.include?('check "app", "test", "lib"')
        File.write("#{dir}/Steepfile", steepfile.sub('check "app", "test", "lib"', 'check "calls"'))
        places = {}
        rbs = []
        groups.values.each_with_index do |group, index|
          klass = probe_name(index)
          head = group.superclass ? "#{klass} < #{group.superclass}" : klass
          ruby = ["class #{head}"]
          rbs << "class #{head}"
          group.cases.grep(Call).each_with_index do |call, number|
            parameter = call.given ? "(x)" : ""
            ruby << "  def call#{number}#{parameter} = #{call.code}"
            rbs << "  def call#{number}: (#{call.given}) -> #{call.returns}"
            places[["calls/#{klass}.rb", ruby.size]] = call
          end
          ruby << "end"
          rbs << "end"
          FileUtils.mkdir_p("#{dir}/calls")
          File.write("#{dir}/calls/#{klass}.rb", ruby.join("\n") + "\n")
          group.cases.grep(Line).each_with_index do |line, number|
            text = File.read("#{checked}/#{line.path}")
            line.subs.each do |from, to|
              raise "#{key(line)}: #{from.inspect} is not in #{line.path}" unless text.include?(from)
              text = text.sub(from, to)
            end
            path = "calls/#{klass}_#{number}/#{line.path}"
            FileUtils.mkdir_p(File.dirname("#{dir}/#{path}"))
            File.write("#{dir}/#{path}", text)
            places[[path, line.line]] = line
          end
        end
        File.write("#{dir}/sig/zz_shop_calls.rbs", rbs.join("\n") + "\n")
        project = Sigfactory::Project.open(dir)
        refused = Hash.new(false)
        project.diagnostics(untyped: true).each do |diagnostic, _|
          id = diagnostic.id
          raise "Steep did not check #{diagnostic.path}: #{diagnostic.message}" if id == "Sigfactory::NotChecked"
          raise "The probe signatures do not load: #{diagnostic.message}" if diagnostic.path.start_with?("sig/")
          next if id.start_with?("Sigfactory::")
          refused[[diagnostic.path, diagnostic.line]] = true
        end
        places.to_h { |place, item| [key(item), refused[place] == item.refused] }
      end
    end

    def self.check(checked)
      holes = File.readlines(HOLES, chomp: true).reject { _1.empty? || _1.start_with?("#") }
      results = verdicts(checked)
      unknown = holes - results.keys
      raise "Holes that name no case: #{unknown}" unless unknown.empty?
      lost = results.filter_map { |name, held| name if !held && !holes.include?(name) }
      closed = holes.select { results.fetch(_1) }
      raise "Verdicts the pipeline no longer gives:\n#{lost.join("\n")}" unless lost.empty?
      raise "Holes that closed; take them out of #{File.basename(HOLES)}:\n#{closed.join("\n")}" unless closed.empty?
      raise "#{holes.size} known holes; the limit is #{HOLE_LIMIT}" if holes.size > HOLE_LIMIT
      raise "#{holes.size} known holes; lower HOLE_LIMIT to it" if holes.size < HOLE_LIMIT
      puts "The pipeline's shop signatures gave #{results.size - holes.size} of #{results.size} verdicts; #{holes.size} are known holes."
    end
  end
end

# Queries a model answers from its columns, enums and associations.
Pipeline::CallVerdicts.group("model queries") do
  accepts "count by customer", 'Order.placed.where(customer_id: Customer.find_by!(email: "a@b").id).count', returns: "Integer"
  accepts "association pluck", 'Order.where(status: "pending").first!.line_items.pluck(:sku)', returns: "Array[String?]"
  accepts "enum reader", "Order.where(status: :paid).first!.status", returns: "String?"
  accepts "optional association", "Order.where(status: :paid).first!.customer&.name", returns: "String?"
  accepts "enum pluck", "Order.pluck(:status)", returns: "Array[String?]"
  accepts "chained count", 'Order.where(customer: x, status: %w[paid shipped]).order(placed_at: :desc).includes(:line_items).count',
          given: "Customer", returns: "Integer"
  accepts "pluck of a not null column by ids", "LineItem.where(order_id: x.order_ids).pluck(:sku)", given: "Customer", returns: "Array[String]"
  accepts "pluck of a not null column", "LineItem.where(quantity: 0).pluck(:sku)", returns: "Array[String]"
  refuses "enum reader is not a plain string", "Order.where(status: :paid).first!.status", returns: "String"
  refuses "count is not a string", "Order.where(status: :paid).count", returns: "String"
  refuses "unknown column", "Order.where(statuz: :paid)"
  refuses "optional association read without a guard", "Order.where(status: :paid).first!.customer.name"
  refuses "id of another table", "Order.placed.where(customer_id: Order.where(status: :paid).first!.id)"
  refuses "unknown pluck column", "Order.where(status: :paid).first!.line_items.pluck(:skuu)"
  refuses "string for an integer column", 'LineItem.where(quantity: "zero")'
  refuses "unknown pluck column on a query", "LineItem.where(quantity: 0).pluck(:unknown)"
end

# The declarations in the model bodies, and changed ones.
Pipeline::CallVerdicts.group("model declarations") do
  accepts "abstract class", "ApplicationRecord.primary_abstract_class"
  accepts "polymorphic belongs_to", "Comment.belongs_to :commentable, polymorphic: true"
  accepts "typed id attribute", "Customer.attribute :id, Customer::Id.type"
  accepts "has_many through", "Customer.has_many :line_items, through: :orders"
  accepts "polymorphic has_many", "Customer.has_many :comments, as: :commentable"
  accepts "foreign key attribute", "Order.attribute :customer_id, Customer::Id.type"
  accepts "value type attribute", "Order.attribute :total, Money::Type.new"
  accepts "symbol attribute", "Order.attribute :gift_wrap, :boolean"
  accepts "alias", "Order.alias_attribute :remark, :note"
  accepts "belongs_to", "Order.belongs_to :customer"
  accepts "optional belongs_to", "Order.belongs_to :coupon, optional: true"
  accepts "has_many", "Order.has_many :line_items, dependent: :destroy"
  accepts "line item key", "LineItem.attribute :order_id, Order::Id.type"
  refuses "attribute with another table's id", "Order.attribute :customer_id, Order::Id.type"
  refuses "id attribute with another table's id", "Order.attribute :id, Customer::Id.type"
  refuses "attribute with another column's type", "Order.attribute :total, :boolean"
  refuses "attribute with a value type for a boolean", "Order.attribute :gift_wrap, Money::Type.new"
  refuses "line item key with another table's id", "LineItem.attribute :order_id, Customer::Id.type"
  refuses "belongs_to that is optional in the schema", "Order.belongs_to :customer, optional: true"
  refuses "belongs_to that is required nowhere", "Order.belongs_to :coupon"
  refuses "optional false on a nullable key", "Order.belongs_to :coupon, optional: false"
  refuses "unknown dependent", "Order.has_many :line_items, dependent: :unknown"
  refuses "alias of another column", "Order.alias_attribute :remark, :total"
  refuses "through an association with no source", "Customer.has_many :comments, through: :orders"
  refuses "as on a plain association", "Customer.has_many :line_items, as: :commentable"
  refuses "polymorphic false", "Comment.belongs_to :commentable, polymorphic: false"
  refuses "abstract class with an argument", "ApplicationRecord.primary_abstract_class(:bad)"
end

# Ids of one table are not ids of another, through their types too.
Pipeline::CallVerdicts.group("typed ids") do
  accepts "value of an id", "Customer::Id[x].value", given: "Integer", returns: "Integer"
  accepts "where by the right id", "Order.placed.where(customer_id: Customer::Id[x]).count", given: "Integer", returns: "Integer"
  refuses "value of an id is not a string", "Customer::Id[x].value", given: "String", returns: "Integer"
  refuses "an order id is not a customer id", "Order::Id[x]", given: "Integer", returns: "Customer::Id"
  refuses "a cast id may be nil", "Order::Id.type.cast(x).value", given: "String", returns: "Integer"
  refuses "where by another table's id", "Order.placed.where(customer_id: Order::Id[1])"
  refuses "where by a string id", 'Order.placed.where(customer_id: Customer::Id["17"])'
  refuses "cast of another table's id", "Customer::Id.type.cast(Order::Id[1])"
  refuses "serialize of another table's id", "Order::Id.type.serialize(Customer::Id[1])"
end

# What a concern adds to the models that include it, and its bodies.
Pipeline::CallVerdicts.group("concerns") do
  accepts "label on a customer", "x.label", given: "Customer", returns: "String"
  accepts "label on a coupon", "x.label", given: "Coupon", returns: "String"
  accepts "label on a subclass", "x.label", given: "GiftCoupon", returns: "String"
  accepts "tally", "x.tally", given: "Order", returns: "String"
  accepts "class method of a concern", "Order.printable_count", returns: "Integer"
  accepts "prefix", "GiftCoupon.label_prefix", returns: "top"
  refuses "tally on a model without the concern", "x.tally", given: "Customer", returns: "String"
  refuses "class method of a concern is not a string", "Order.printable_count", returns: "String"
  refuses "prefix is not a string", "GiftCoupon.label_prefix", returns: "String"
  refuses "class method on a model without the concern", "Customer.printable_count"
  refuses "scope on a model without the concern", "Order.newest_first"
  path = "app/models/order/printable.rb"
  line_accepted "scope in the included block", path, 11
  line_accepted "class method that calls the scope", path, 16
  line_accepted "record method that reads the host's columns", path, 20
  line_refused "unknown column in the included block", path, 11, subs: [["where(note:", "where(missing:"]]
  line_refused "unknown method on the scope", path, 16, subs: [["printable.count", "printable.unknown"]]
  labelled = "app/models/concerns/labelled.rb"
  line_accepted "class method of a shared concern", labelled, 12
  line_accepted "record method of a shared concern", labelled, 15
  line_refused "unknown method on the model name", labelled, 12, subs: [["model_name.human", "model_name.typo"]]
  line_refused "column one host lacks", labelled, 15, subs: [['#{id}', '#{email}']]
end

# Association scopes and the blocks that extend an association.
Pipeline::CallVerdicts.group("association scopes") do
  accepts "extension method", "x.orders.paid_total", given: "Coupon"
  accepts "extend module", "x.orders.heading", given: "Customer", returns: "String"
  accepts "has_one scope", "x.last_order&.status", given: "Customer", returns: "String?"
  refuses "extension method on another association", "x.orders.paid_total", given: "Customer"
  refuses "extend module on another association", "x.orders.heading", given: "Coupon"
  refuses "has_one read without a guard", "x.last_order.status", given: "Customer"
  customer = "app/models/customer.rb"
  line_accepted "has_many scope", customer, 9
  line_accepted "has_one scope", customer, 10
  line_refused "has_many scope with an unknown column", customer, 9, subs: [["order(:placed_at)", "order(:missing)"]]
  line_refused "has_one scope with an unknown direction", customer, 10, subs: [["placed_at: :desc", "placed_at: :sideways"]]
  line_refused "has_one scope that gives a number", customer, 10, subs: [["-> { order(placed_at: :desc) }", "-> { 42 }"]]
  line_refused "has_one scope that gives nil", customer, 10, subs: [["-> { order(placed_at: :desc) }", "-> { nil }"]]
  line_refused "has_one scope that gives true", customer, 10, subs: [["-> { order(placed_at: :desc) }", "-> { true }"]]
  coupon = "app/models/coupon.rb"
  line_accepted "extension body", coupon, 15
  line_refused "extension body sums a string column", coupon, 15, subs: [["sum(:total)", "sum(:sku)"]]
end

# A value type's conversions, and a sum of its column.
Pipeline::CallVerdicts.group("value types") do
  accepts "cast", "Money::Type.new.cast(x)&.cents", given: "Money", returns: "Integer?"
  accepts "serialize", "Money::Type.new.serialize(x)", given: "Money", returns: "Integer?"
  accepts "deserialize", "Money::Type.new.deserialize(x)&.cents", given: "String", returns: "Integer?"
  accepts "constructor", "Money.new(x).cents", given: "Integer", returns: "Integer"
  refuses "constructor with a string", 'Money.new("text").cents'
  refuses "constructor with no argument", "Money.new"
  refuses "serialize is not a string", "Money::Type.new.serialize(x)", given: "Money", returns: "String"
  refuses "deserialize may be nil", "Money::Type.new.deserialize(x).cents", given: "String"
  refuses "an extension sum is not a count", "x.orders.paid_total", given: "Coupon", returns: "Integer"
  line_accepted "record method reads a value column", "app/models/order.rb", 24
end

# The arguments of the query methods, on a model and on an association.
Pipeline::CallVerdicts.group("query arguments") do
  { "Order" => nil, "x.orders" => "Customer" }.each do |receiver, given|
    where = given ? "on an association" : "on a model"
    %w[eager_load includes joins left_joins left_outer_joins preload].each do |method|
      accepts "#{method} of an association #{where}", "#{receiver}.#{method}(:customer)", given: given
      refuses "#{method} with no argument #{where}", "#{receiver}.#{method}()", given: given
      refuses "#{method} of an unknown association #{where}", "#{receiver}.#{method}(:missing_association)", given: given
    end
    %w[group regroup order reorder reselect].each do |method|
      accepts "#{method} by a column #{where}", "#{receiver}.#{method}(:status)", given: given
      refuses "#{method} with no argument #{where}", "#{receiver}.#{method}()", given: given
      refuses "#{method} by an unknown column #{where}", "#{receiver}.#{method}(:missing_column)", given: given
    end
  end
end

# The records a select loads have only the columns it named, and a later
# select adds to them while reselect replaces them.
Pipeline::CallVerdicts.group("selections") do
  {
    "select(:status)" => [true, false], "select(:total)" => [false, true],
    "reselect(:status)" => [true, false], "reselect(:total)" => [false, true],
    "joins(:customer)" => [true, true], "newest_first" => [true, true],
    "select(:status).select(:status)" => [true, false], "select(:status).select(:total)" => [true, true],
    "select(:status).reselect(:status)" => [true, false], "select(:status).reselect(:total)" => [false, true],
    "select(:status).joins(:customer)" => [true, false], "select(:status).newest_first" => [true, false],
    "select(:total).select(:status)" => [true, true], "select(:total).select(:total)" => [false, true],
    "select(:total).reselect(:status)" => [true, false], "select(:total).reselect(:total)" => [false, true],
    "select(:total).joins(:customer)" => [false, true], "select(:total).newest_first" => [false, true],
    "select(:status).select(:total).select(:status)" => [true, true],
    "select(:status).select(:total).select(:total)" => [true, true],
    "select(:status).select(:total).reselect(:status)" => [true, false],
    "select(:status).select(:total).reselect(:total)" => [false, true],
    "select(:status).select(:total).joins(:customer)" => [true, true],
    "select(:status).select(:total).newest_first" => [true, true]
  }.each do |chain, (status, total)|
    status ? accepts("status after #{chain}", "Order.placed.#{chain}.first!.status") : refuses("status after #{chain}", "Order.placed.#{chain}.first!.status")
    total ? accepts("total after #{chain}", "Order.placed.#{chain}.first!.total&.cents") : refuses("total after #{chain}", "Order.placed.#{chain}.first!.total")
  end
  refuses "scope method on a record", "Order.new.newest_first"
end

# Qualified columns after a join: an outer join makes each joined column
# nilable, and a later belongs_to read stays nilable after an inner join.
Pipeline::CallVerdicts.group("joins") do
  %w[joins left_joins left_outer_joins].each do |method|
    s = method == "joins" ? "" : "?"
    { "customer" => ["customers", "Customer::Id", "name", "String#{s}", "email", "String?"],
      "coupon" => ["coupons", "Integer", "code", "String#{s}", "percent", "Integer#{s}"] }.each do |association, (table, id, text, text_type, other, other_type)|
      base = "Order.#{method}(:#{association}).pluck"
      accepts "#{method} #{table}.id", %(#{base}("#{table}.id")), returns: "Array[#{id}#{s}]"
      accepts "#{method} #{table}.#{text}", %(#{base}("#{table}.#{text}")), returns: "Array[#{text_type}]"
      accepts "#{method} #{table}.#{other}", %(#{base}("#{table}.#{other}")), returns: "Array[#{other_type}]"
      accepts "#{method} orders.id and #{table}.id", %(#{base}("orders.id", "#{table}.id")), returns: "Array[[Order::Id, #{id}#{s}]]"
      accepts "#{method} #{table}.id and #{table}.#{text}", %(#{base}("#{table}.id", "#{table}.#{text}")), returns: "Array[[#{id}#{s}, #{text_type}]]"
      refuses "#{method} #{table}.id is not an order id", %(#{base}("#{table}.id")), returns: "Array[Order::Id]"
      refuses "#{method} #{table}.#{text} may be nil", %(#{base}("#{table}.#{text}")), returns: "Array[String]" unless s.empty?
    end
    refuses "#{method} customers.email may be nil", %(Order.#{method}(:customer).pluck("customers.email")), returns: "Array[String]"
    accepts "#{method} then the customer", "Order.#{method}(:customer).first!.customer", returns: "Customer?"
    refuses "#{method} then the customer may be nil", "Order.#{method}(:customer).first!.customer", returns: "Customer"
  end
end

# Tests and their assertions. A well-typed assertion can still fail when it
# runs; the type checker refuses only what cannot be called so.
Pipeline::CallVerdicts.group("tests", superclass: "ActiveSupport::TestCase") do
  accepts "assertion result", "assert_equal(1, 1.0)", returns: "true"
  accepts "two values", "assert_equal 1, 2"
  accepts "empty string", 'assert_empty ""'
  accepts "create through an association", "x.orders.create!(total: Money.new(12), placed_at: Time.current)", given: "Customer"
  refuses "assertion result is not false", "assert_empty([])", returns: "false"
  refuses "empty on a number", "assert_empty 1"
  refuses "one value", "assert_equal 1"
  refuses "a message that is not a string", "assert_equal 1, 2, 3"
  refuses "create with a string amount", 'x.orders.create!(total: Money.new("12"), placed_at: Time.current)', given: "Customer"
  refuses "where by another table's id", "Order.placed.where(customer_id: Order::Id[1]).count"
  refuses "test name that is not a string", "self.class.test(:wrong_name) {}"
  refuses "test with no block", 'self.class.test("no block")'
end

Pipeline::CallVerdicts.check(ARGV.fetch(0)) if $PROGRAM_NAME == __FILE__
