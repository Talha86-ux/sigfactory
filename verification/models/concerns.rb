# frozen_string_literal: true

# Derive the shared record interface from all observed model hosts. Only
# the two exercised class-method and scope patterns are supported here.
require_relative "../dependencies/inventory"
require "json"

module Concerns
  def self.source!(report, source, cache)
    methods = report.fetch("methods")
    expected = { "ActiveSupport::Concern" => %w[append_features class_methods included],
      "ActiveModel::Name" => ["human"], "I18n::Backend::Base" => ["translate"] }
    raise "Incomplete source evidence" unless methods.group_by { _1.fetch("owner") }
      .transform_values { _1.map { |row| row.fetch("name") }.sort } == expected
    methods.group_by { _1.fetch("gem") }.each do |id, rows|
      gem = source.fetch("gems").find { _1["id"] == id }
      file = File.join(cache, "#{gem.fetch('id')}.gem")
      raise unless Digest::SHA256.file(file).hexdigest == gem.fetch("sha256")
      paths = rows.map { _1.fetch("path") }
      hashes = {}
      Inventory.sources(file) do |path, entry|
        hashes[path] = Digest::SHA256.hexdigest(entry.read) if paths.include?(path)
      end
      rows.each do |method|
        raise unless hashes.fetch(method["path"]) == method["digest"]
        shape = method.slice("owner", "name", "path", "parameters")
        raise unless gem.fetch("methods").one? { !_1["singleton"] && _1.slice(*shape.keys) == shape }
      end
    end
  end

  def self.read(type)
    case type.fetch("type")
    when "TypedId::Type" then "::#{type.fetch('key')}[::Integer]"
    when "ActiveRecord::ConnectionAdapters::SQLite3Adapter::SQLite3Integer" then "::Integer"
    when "ActiveRecord::Type::Text", "ActiveRecord::Enum::EnumType" then "::String"
    else raise "Unknown reader"
    end
  end

  def self.shared(hosts, names)
    raise "No hosts" if hosts.empty?
    names.sort.to_h do |name|
      types = hosts.map { read(_1.fetch("attributes").fetch(name)) }.uniq
      [name, types.one? ? "#{types.first}?" : "(#{(types + ['nil']).join(' | ')})"]
    end
  end

  def self.record(mod, row)
    methods = mod.body.body.grep(Prism::DefNode)
    raise unless methods.map { _1.name.to_s }.sort == row.fetch("instance")
    readers = []
    signatures = methods.map do |m|
      raise unless !m.receiver && !m.parameters && m.body.body.one?
      expr = m.body.body.first
      expr = expr.receiver if expr.is_a?(Prism::CallNode) && expr.name == :strip && !expr.arguments && !expr.block
      raise unless expr.is_a?(Prism::InterpolatedStringNode)
      expr.breadth_first_search do |n|
        if n.is_a?(Prism::CallNode) && !n.receiver
          raise if n.arguments || n.block
          readers << n.name.to_s unless row["instance"].include?(n.name.to_s)
        end
        false
      end
      "  def #{m.name}: () -> ::String"
    end
    [shared(row.fetch("hosts"), readers.uniq), signatures]
  end

  def self.render(row)
    file = File.expand_path("../../test/fixture/shop/#{row.fetch('path')}", __dir__)
    raise unless Digest::SHA256.file(file).hexdigest == row["digest"]
    mod = Prism.parse_file(file).value.statements.body.fetch(0)
    name = row.fetch("name")
    raise unless mod.is_a?(Prism::ModuleNode) && mod.constant_path.slice == name
    fields, instance = record(mod, row)
    row["shared"] = fields
    scope = mod.body.body.find { _1.is_a?(Prism::CallNode) && _1.name == :included }.block.body.body.fetch(0)
    block = mod.body.body.find { _1.is_a?(Prism::CallNode) && _1.name == :class_methods }.block
    method = block.body.body.fetch(0)
    raise unless block.body.body.one? && !method.parameters && row["singleton"] == [method.name.to_s]
    if name == "Labelled"
      raise unless scope.slice == "scope :newest_first, -> { order(id: :desc) }" && method.body.slice == "model_name.human"
      raise unless row["direct"] == %w[Coupon Customer] && row["hosts"].map { _1["name"] } == %w[Coupon Customer GiftCoupon]
      raise unless row["hosts"].all? { _1["attributes"].key?("id") }
      row["annotation"] = block.opening_loc.start_line
      record_class = "::Labelled::_Class"
      install = "::Labelled::_Install"
      class_self = " : ::Labelled::_Class"
      result = "top"
      extra = <<~RBS
        interface ::Labelled::_Class
          def label_prefix: () -> top
          def model_name: () -> ::Labelled::_Name
        end

        interface ::Labelled::_Name
          def human: () -> top
        end

        interface ::Labelled::_Scope
          def order: (id: :desc) -> ::Labelled::_Scope
        end

        interface ::Labelled::_Install
          def scope: (:newest_first, ^() [self: ::Labelled::_Scope] -> ::Labelled::_Scope) -> void
        end

        class ::GiftCoupon < ::Coupon
        end

        class ::Coupon
          def id: () -> ::Integer?
        end
      RBS
      host_api = "  def self.model_name: () -> ::Labelled::_Name\n  def self.newest_first: () -> ::Labelled::_Scope"
    else
      raise unless name == "Order::Printable" && row["direct"] == ["Order"]
      raise unless scope.slice == 'scope :printable, -> { where(note: [nil, "a".."m"]) }' && method.body.slice == "printable.count"
      install = "::Order::Printable::_Install"
      record_class = "singleton(::Order)"
      result = "::Integer"
      extra = <<~RBS
        interface ::Order::Printable::_Install
          def scope: (:printable, ^() [self: ::Order::Printable::_Notes] -> ::Order::Printable::_Notes) -> void
        end

        interface ::Order::Printable::_Notes
          def where: (note: ::Array[::Range[::String] | nil]) -> ::Order::Printable::_Notes
          def count: () -> ::Integer
        end
      RBS
      host_api = <<~RBS.lines.map { "  #{_1}" }.join.chomp
        def note: () -> ::String?
        def self.printable: () -> ::Order::Printable::_Notes
      RBS
    end
    lines = ["interface ::#{name}::_Record"]
    fields.each { |key, type| lines << "  def #{key}: () -> #{type}" }
    lines << "  def class: () -> #{record_class}" << "end" << extra
    lines << "module ::#{name} : ::#{name}::_Record" << "  extend ::ActiveSupport::Concern"
    lines << "  def self.included: () { () [self: #{install}] -> void } -> void"
    lines << "  def self.class_methods: () { () [self: singleton(::#{name}::ClassMethods)] -> void } -> void"
    lines.concat(instance) << "end" << "module ::#{name}::ClassMethods#{class_self}"
    lines << "  def #{method.name}: () -> #{result}" << "end"
    row["direct"].each do |host|
      lines << "class ::#{host}" << "  include ::#{name}" << "  extend ::#{name}::ClassMethods" << host_api << "end"
    end
    lines.join("\n") + "\n"
  end

  # Endless methods have no separate line for a self annotation. The
  # module has its own host interface, so the block annotation suffices.
  def self.annotate(text, row)
    return text unless row["annotation"]
    lines = text.lines
    index = row["annotation"] - 1
    raise unless lines.fetch(index).strip == "class_methods do"
    lines[index] = "#{lines[index].chomp} # @implements ::#{row.fetch('name')}::ClassMethods\n"
    lines.join
  end

  def self.configure(project)
    targets = { "Order::Printable::ClassMethods" => "singleton(::Order)",
                "Coupon::OrdersAssociationExtension" => "::Coupon::_Orders" }
    project.implementing(->(name) { targets.key?(name) }, ->(name) { targets[name] })
  end
end

if $PROGRAM_NAME == __FILE__
  root, cache = ARGV
  report = JSON.parse(File.read("#{root}/concern_trace.json"))
  Concerns.source!(report, JSON.parse(File.read("#{root}/source.json")), cache)
  text = "module ::ActiveSupport::Concern\nend\n" + report.fetch("concerns").map { Concerns.render(_1) }.join("\n")
  raise if text.include?("untyped")
  report["assumptions"] = ["Loaded shop host set", "Standard model_name dispatch",
                           "Ordinary string interpolation and strip", "No later overrides"]
  report["rbs_digest"] = Digest::SHA256.hexdigest(text)
  File.write("#{root}/concerns.rbs", text)
  File.write("#{root}/concerns.json", JSON.pretty_generate(report))
end
