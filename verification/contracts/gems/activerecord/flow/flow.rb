# frozen_string_literal: true

# The contract of single-key finders and literal fixture access in tests.
# A model's `find_by` and `find_by!` with one typed column give the model,
# or the model or nil; `reload` gives the record; an accessor of a fixture
# set that `fixtures :all` loads gives the record of one label, every
# record with none, and a list with two or more; and an instance variable
# that one successful `setup` assigns once from such a call has that type
# in the test class. README.md beside this file says what it stands on.
#
# Boundary: this file reads the checked files, the fixture files of the
# application (by `asks`), and the models and test classes of the report,
# and writes signatures. It evaluates no YAML tag, ERB, helper, or
# callback, and loads no gem.

require "digest"
require "prism"
require "psych"
require_relative "../../../contract"
require_relative "../../../../models/portable_schema"
require_relative "../../../../application/portable_returns"
# The lookup of one call, which the effect, action, and scalar stages read too.
require_relative "../../../../application/portable_flow"

module Contracts
  class Flow < Contract
    about "Single-key finders and literal fixture access in tests: find_by gives the model or nil, find_by! and a fixture label the model, and a setup that assigns one of them once types its instance variable."
    after "testing"

    at_run_time "scope_attributes?, attribute_aliases and columns_hash", assumed: "The normal finder and its fallback use the model whose columns and aliases the query describes."
    at_run_time "aggregation and association reflections", free: "Reflections and join keys change how the lookup is made. A hit still belongs to the queried model."
    at_run_time "StatementCache.unsupported_value?", free: "The cache can turn a lookup over to the relation finder without changing the record class."
    at_run_time "connection_pool, current scope and stored rows", free: "They affect which row is found. A successful reload still returns the receiver."
    at_run_time "@loaded_fixtures and @fixture_cache", assumed: "The loaded fixture sets and cached records match the fixture names and models read from the files."

    stands_on "activerecord",
      "lib/active_record/test_fixtures.rb" => [
        "return_single_record = fixture_names.size == 1",
        "fixture_names = @loaded_fixtures[fs_name].fixtures.keys if fixture_names.empty?",
        "return_single_record ? instances.first : instances"
      ],
      "lib/active_record/persistence.rb" => [
        "def reload(options = nil)",
        "@attributes = fresh_object.instance_variable_get(:@attributes)"
      ],
      "lib/active_record/core.rb" => [
        "cached_find_by(hash.keys, hash.values)",
        "find_by(*args) || where(*args).raise_record_not_found_exception!"
      ],
      "lib/active_record/relation/finder_methods.rb" => [
        "where(arg, *args).take",
        "where(arg, *args).take!"
      ]
    observed_by "flow_conformance"
    assumes "Standard Rails finders and fixture naming", "Inline ERB values preserve YAML structure",
      "Test body follows successful setup with no intervening writes"

    FIXTURES = "test/fixtures/**/*.yml"
    # Each fixture file's labels and digest, by its path. The labels are
    # read from the YAML's syntax alone.
    asks(FIXTURES) { |texts| texts.transform_values { { labels: labels(_1), digest: Digest::SHA256.hexdigest(_1) } } }

    def self.labels(bytes)
      # Ordinary inline ERB values remain opaque. Assume they do not emit
      # YAML structure. Skip dynamic keys, conditionals and custom mappings.
      return [] if bytes.lines.any? { _1.include?("<%") && !_1.match?(/\A +\w+: +<%=[^%]+%>\s*\z/) }
      docs = Psych.parse_stream(bytes).children
      return [] unless docs.one? && docs.first.root.is_a?(Psych::Nodes::Mapping)
      pairs = docs.first.root.children.each_slice(2).to_a
      return [] unless pairs.all? do |k, v|
        k.is_a?(Psych::Nodes::Scalar) && k.value.match?(PortableSchema::IDENT) &&
          !%w[_fixture DEFAULTS].include?(k.value) && v.is_a?(Psych::Nodes::Mapping)
      end
      keys = pairs.map { |k, _| k.value }
      keys.uniq == keys ? keys : []
    rescue Psych::SyntaxError
      []
    end

    # Either spelling of the test case class: nested in `module ActiveSupport`,
    # or `class ActiveSupport::TestCase` at the top.
    def self.all_fixtures?(text)
      declares = lambda do |klass, name|
        klass.is_a?(Prism::ClassNode) && klass.constant_path.slice == name &&
          klass.body&.body&.any? { _1.is_a?(Prism::CallNode) && _1.slice == "fixtures :all" }
      end
      PortableSchema.parse(text).any? do |node|
        next true if declares.(node, "ActiveSupport::TestCase")
        next false unless node.is_a?(Prism::ModuleNode) && node.constant_path.slice == "ActiveSupport"
        node.body&.body&.any? { declares.(_1, "TestCase") }
      end
    end

    # The fixture set of each model whose file names labels, by table.
    # `asked` holds the answer for each fixture file, by its path.
    def self.fixtures(asked, models)
      models.filter_map do |model|
        name = model.fetch(:table)
        path = "test/fixtures/#{name}.yml"
        file = asked[path] or next
        names = file.fetch("labels")
        next if names.empty?
        [name, { labels: names, owner: model.fetch(:owner), path:, digest: file.fetch("digest") }]
      end.to_h
    end

    # The other fixture sets `fixtures :all` loads, each file under
    # test/fixtures by its accessor: the path with `/` as `_`. Their model
    # is not settled, so their records stay untyped.
    def self.loose_fixtures(asked, known)
      asked.sort.filter_map do |path, file|
        name = path.delete_prefix("test/fixtures/").delete_suffix(".yml").tr("/", "_")
        next if known.key?(name) || !name.match?(/\A[a-z_][a-z0-9_]*\z/)
        [name, file.fetch("labels")]
      end.to_h
    end

    def self.setup(klass, fixtures, models)
      return {} unless klass.body.is_a?(Prism::StatementsNode)
      writes = Hash.new(0)
      klass.breadth_first_search do |n|
        if n.type.to_s.start_with?("instance_variable_") && !n.is_a?(Prism::InstanceVariableReadNode)
          writes[n.name] += 1
        end
        false
      end
      calls = klass.body.body.select { _1.is_a?(Prism::CallNode) && !_1.receiver && _1.name == :setup }
      return {} unless calls.one? && !calls.first.arguments && calls.first.block.is_a?(Prism::BlockNode)
      body = calls.first.block.body
      return {} unless body.is_a?(Prism::StatementsNode)
      return {} if body.breadth_first_search { |n| %i[next_node break_node return_node].include?(n.type) }
      bindings = {}
      body.body.each do |node|
        next unless node.is_a?(Prism::InstanceVariableWriteNode) && writes[node.name] == 1
        next unless node.name.match?(/\A@[a-z_]\w*\z/)
        value = PortableFlow.result(node.value, fixtures, bindings, models) or next
        bindings[node.name] = value.merge(line: node.location.start_line)
      end
      bindings
    end

    def self.finders(model, singleton)
      fields = model[:columns].select { _1[:type] }
      return "" if fields.empty?
      %w[find_by find_by!].map do |name|
        arms = fields.map { "(#{_1[:name]}: #{_1.fetch(:input_type, _1[:type])}) -> ::#{model[:owner]}#{'?' if name == 'find_by'}" }
        "  def #{'self.' if singleton}#{name}: #{arms.join("\n    | ")}\n"
      end.join
    end

    def self.write(page)
      page.observed
      files = page.files
      models = page.report.fetch(:models).to_h { [_1[:owner], _1] }
      asked = all_fixtures?(files.fetch("test/test_helper.rb", "")) ? page.asked.fetch(FIXTURES) : {}
      fixtures = fixtures(asked, models.values)
      loose = loose_fixtures(asked, fixtures)
      returns = {}
      groups = PortableSchema.model_nodes(files.select { |path, _| path.start_with?("app/") }, true)
      targets = models.values.flat_map do |model|
        model[:associations].filter_map { _1[:target] if PortableSchema.direct_collection?(_1) }
      end
      text = page.text
      models.each_value do |model|
        node = groups.fetch(model[:owner]).first.last
        methods = (node.body&.body || []).grep(Prism::DefNode)
        raise "Overridden finder" if methods.any? { _1.receiver && %i[find_by find_by!].include?(_1.name) }
        rows = PortableReturns.scan(node, model, models)
        returns[model[:owner]] = rows
        members = rows.map { "  def #{_1[:name]}: () -> #{_1[:type]}\n" }.join
        members << "  def reload: () -> self\n" unless model[:blocked].include?("reload")
        head = PortableSchema.header(text, "::#{model[:owner]}") + "\n"
        text = text.sub(head, head + members + finders(model, true))
        head = "interface ::#{model[:owner]}::_Rows\n"
        if targets.include?(model[:owner])
          # select is the selected_columns contract's, with its block: a
          # relation's select is a query method before it is Enumerable's.
          filters = "  def reject: () { (::#{model[:owner]}) -> boolish } -> ::Array[::#{model[:owner]}]\n"
          text = text.sub(head, head + filters + finders(model, false))
        end
      end
      # Members go inside the classes and interfaces the stages before
      # declared; what follows opens classes again.
      page.rewrite { text }
      unless fixtures.empty? && loose.empty?
        added = +"class ::ActiveSupport::TestCase\n"
        loose.each do |name, labels|
          label = labels.empty? ? "(::Symbol | ::String)" : "(#{labels.map { ":#{_1}" }.join(' | ')} | ::String)"
          added << "  def #{name}: (#{label}) -> untyped\n    | () -> ::Array[untyped]\n" \
                   "    | (#{label}, #{label}, *#{label}) -> ::Array[untyped]\n"
        end
        fixtures.each do |name, set|
          label = "(#{set[:labels].map { ":#{_1}" }.join(' | ')} | ::String)"
          # A label is one of the set's or any String: Rails reads a String
          # label the same way, and raises on any label the set lacks.
          # One label gives its record; none gives every record of the set,
          # and two or more give theirs in order.
          added << "  def #{name}: (#{label}) -> ::#{set[:owner]}\n" \
                   "    | () -> ::Array[::#{set[:owner]}]\n" \
                   "    | (#{label}, #{label}, *#{label}) -> ::Array[::#{set[:owner]}]\n"
        end
        page.add(added << "end\n")
      end
      bindings = {}
      (page.report.dig(:contracts, :assertions, :classes) || []).each do |row|
        klass = PortableSchema.class_at(files.fetch(row[:path]), row[:line])
        vars = setup(klass, fixtures, models)
        next if vars.empty?
        bindings[row[:name]] = vars
        page.add("class ::#{row[:name]}\n" + vars.map { |var, type| "  #{var}: ::#{type[:owner]}#{'?' if type[:optional]}\n" }.join + "end\n")
      end
      # The first typed column of each model, for the uses of its finders.
      keys = models.values.filter_map { |model| (field = model[:columns].find { _1[:type] }) && [model[:owner], field[:name]] }.to_h
      # Every typed column of each model that got finders, and whether its
      # _Rows got them too, for the certificate.
      finders = models.values.filter_map do |model|
        columns = model[:columns].select { _1[:type] }.map { _1[:name] }
        { owner: model[:owner], keys: columns, rows: targets.include?(model[:owner]) } unless columns.empty?
      end
      page.note(fixtures:, loose_fixtures: loose.keys, bindings:, returns:, keys:, finders:)
    end

    def self.examples(probe, report)
      # Each variable a setup typed is read in a class of its own that
      # inherits the test class, so the variable is the test class's.
      report.fetch("bindings").each_with_index do |(owner, vars), index|
        reader = "FlowReader#{index}"
        ruby = "class #{reader} < #{owner}\n" + vars.keys.each_with_index.map { |var, i| "  def read_#{i} = #{var}\n" }.join + "end\n"
        rbs = "class ::#{reader} < ::#{owner}\n" + vars.values.each_with_index.map { |info, i| "  def read_#{i}: () -> #{type(info)}\n" }.join + "end\n"
        probe.with(ruby:, rbs:)
        vars.each_value.with_index do |info, i|
          probe.accepts "#{reader}.new.read_#{i}", as: type(info)
          probe.refuses "#{reader}.new.read_#{i}.__probe_missing", because: "Ruby::NoMethod"
        end
      end
      report.fetch("keys").each do |owner, key|
        probe.accepts "#{owner}.find_by!(#{key}: nil)", as: "::#{owner}"
        probe.refuses "#{owner}.find_by(#{key}: nil)", as: "::#{owner}"
      end
    end

    def self.type(info) = "::#{info.fetch('owner')}#{'?' if info.fetch('optional')}"

    # Each written `find_by` and `find_by!` of a model, and of its _Rows
    # where it has them, against the typed columns of the report; and
    # each fixture accessor of a model's set against the set's labels.
    def self.certify(lean, report, signatures)
      report.fetch("finders").each do |row|
        target = "::#{row.fetch('owner')}"
        owners = [[target, :singleton]]
        owners << ["#{target}::_Rows", :instance] if row.fetch("rows")
        owners.each do |owner, kind|
          [["find_by", false], ["find_by!", true]].each do |name, bang|
            written = signatures.methods(owner, name, kind:).flat_map(&:overloads).map { finder(lean, _1.method_type) }
            lean.decide "findersWritten", bang, lean.word(target), lean.words(row.fetch("keys")), lean.list(written),
              about: "#{owner}.#{name}: one overload a typed column, each giving the model#{' or nil' unless bang}"
          end
        end
      end
      report.fetch("fixtures").each do |name, set|
        owner = "::#{set.fetch('owner')}"
        labels = set.fetch("labels").map { ":#{_1}" } + ["::String"]
        written = signatures.methods("::ActiveSupport::TestCase", name, kind: :instance).flat_map(&:overloads).map { accessor(lean, _1.method_type) }
        lean.decide "accessorWritten", lean.words(labels), lean.word(owner), lean.list(written),
          about: "#{name}: one label gives the record, none every record, and two or more theirs"
      end
    end

    class << self
      private

      # One finder overload in the words of the model, `none` for any
      # shape other than one required keyword.
      def finder(lean, type)
        function = type.type
        keyword, = function.required_keywords.to_a
        return "none" unless keyword && function.required_keywords.size == 1 && function.required_positionals.empty? &&
          function.optional_positionals.empty? && !function.rest_positionals && function.optional_keywords.empty? &&
          !function.rest_keywords && type.type_params.empty? && !type.block
        result = function.return_type
        optional = result.is_a?(RBS::Types::Optional)
        "(some #{lean.record(key: lean.word(keyword.first.to_s), gives: lean.string((optional ? result.type : result).to_s), optional:)})"
      end

      # One fixture accessor overload in the words of the model.
      def accessor(lean, type)
        function = type.type
        result = function.return_type
        array = result.is_a?(RBS::Types::ClassInstance) && result.name.to_s == "::Array" && result.args.one?
        owner = lean.string((array ? result.args.first : result).to_s)
        plain = function.optional_positionals.empty? && function.trailing_positionals.empty? && function.required_keywords.empty? &&
          function.optional_keywords.empty? && !function.rest_keywords && type.type_params.empty? && !type.block
        return ".other" unless plain
        first, second, *more = function.required_positionals.map(&:type)
        rest = function.rest_positionals&.type
        if !first && !rest && array
          ".every #{owner}"
        elsif first && !second && !rest && !array
          (labels = label_union(lean, first)) ? ".one #{labels} #{owner}" : ".other"
        elsif first && second && rest && more.empty? && array && first == second && first == rest
          (labels = label_union(lean, first)) ? ".several #{labels} #{owner}" : ".other"
        else
          ".other"
        end
      end

      # The members of a label union in order: `:name` for a Symbol, the
      # class name for any other.
      def label_union(lean, type)
        return unless type.is_a?(RBS::Types::Union)
        lean.list(type.types.map { lean.string(_1.to_s) })
      end
    end
  end
end
