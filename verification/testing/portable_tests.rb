# frozen_string_literal: true

# Static test contracts depend on the locked assertion bodies and on
# normal Rails test setup. Never execute an application's test helper.
require_relative "../dependencies/inventory"
require_relative "../models/portable_schema"
require_relative "../../lib/sigfactory/outline"

module PortableTests
  FILES = {
    "minitest" => %w[lib/minitest/test.rb lib/minitest/assertions.rb],
    "activesupport" => %w[lib/active_support/test_case.rb lib/active_support/testing/assertions.rb
                          lib/active_support/testing/declarative.rb lib/active_support/testing/setup_and_teardown.rb],
    "actionpack" => %w[lib/action_dispatch/testing/integration.rb]
  }.freeze
  CALL_CONTRACTS = %i[assert_match assert_empty assert_includes assert_no_match].freeze
  # Rails test cases that add helpers on top of ActiveSupport::TestCase.
  # A test class on one of them gets the same assertions and test blocks;
  # the helpers each adds stay out until a contract covers them.
  BASES = {
    "ActionController::TestCase" => ["actionpack", "lib/action_controller/test_case.rb"],
    "ActiveJob::TestCase" => ["activejob", "lib/active_job/test_case.rb"],
    "ActionMailer::TestCase" => ["actionmailer", "lib/action_mailer/test_case.rb"],
    "ActionView::TestCase" => ["actionview", "lib/action_view/test_case.rb"],
    "ActionDispatch::SystemTestCase" => ["actionpack", "lib/action_dispatch/system_test_case.rb"],
    "ActionCable::Connection::TestCase" => ["actioncable", "lib/action_cable/connection/test_case.rb"]
  }.freeze

  # The base test cases the app's test classes use, each checked in its
  # locked archive to descend from ActiveSupport::TestCase.
  def self.bases(names, lock, cache)
    packages = Inventory.packages(lock, cache)
    BASES.slice(*names).to_h do |name, (gem_name, file)|
      gem = packages.find { _1[:name] == gem_name }
      raise "Missing verified archive for #{gem_name}" unless gem && gem[:sha256]
      source = nil
      Inventory.sources(File.join(cache, "#{gem.fetch(:id)}.gem")) { |path, entry| source = entry.read if path == file }
      module_name = name.split("::").first
      raise "Changed #{name}" unless source&.include?("module #{module_name}") && source.include?("  class #{name.split('::').last} < ActiveSupport::TestCase")
      [name, { gem: gem.fetch(:id), path: file, sha256: Digest::SHA256.hexdigest(source) }]
    end
  end

  def self.sources(lock, cache)
    packages = Inventory.packages(lock, cache)
    result = {}
    FILES.each do |name, paths|
      gem = packages.find { _1[:name] == name }
      raise "Missing verified archive for #{name}" unless gem && gem[:sha256]
      Inventory.sources(File.join(cache, "#{gem.fetch(:id)}.gem")) do |path, entry|
        result[path] = entry.read if paths.include?(path)
      end
    end
    raise unless result.keys.sort == FILES.values.flatten.sort
    result
  end

  def self.assertions(source, known = {})
    parsed = Prism.parse(source)
    raise unless parsed.success?
    definitions = []
    parsed.value.breadth_first_search do |node|
      definitions << node if node.is_a?(Prism::DefNode) && !node.receiver
      false
    end
    results = {}
    pending = definitions.group_by(&:name).values.select(&:one?).map(&:first)
    loop do
      size = results.size
      pending.each do |node|
        next if results.key?(node.name) || !node.name.match?(/\A(?:assert|refute)(?:_[a-z_]+)?\z/)
        next unless node.body.is_a?(Prism::StatementsNode)
        params = node.parameters
        next unless params && params.requireds.all? { _1.is_a?(Prism::RequiredParameterNode) } &&
                    params.optionals.one? && params.optionals.first.value.is_a?(Prism::NilNode) &&
                    params.compact_child_nodes.size == params.requireds.size + 1
        next if node.breadth_first_search { _1.is_a?(Prism::ReturnNode) }
        last = node.body.body.last
        if last.is_a?(Prism::TrueNode)
          via = "true"
        elsif last.is_a?(Prism::CallNode) && !last.receiver && !last.block &&
              (known.key?(last.name) || results.key?(last.name))
          via = last.name.to_s
        else
          next
        end
        results[node.name] = { line: node.location.start_line, arity: params.requireds.size, via: }
      end
      break if results.size == size
    end
    results
  end

# Plain aliases of known assertions, such as assert_not_nil for
# refute_nil in ActiveSupport::TestCase: the alias runs the same body, so
# it is one more tail call to it.
def self.aliases(source, known)
  parsed = Prism.parse(source)
  raise unless parsed.success?
  rows = {}
  parsed.value.breadth_first_search do |node|
    next false unless node.is_a?(Prism::AliasMethodNode) && node.new_name.is_a?(Prism::SymbolNode) && node.old_name.is_a?(Prism::SymbolNode)
    target = known[node.old_name.unescaped.to_sym]
    rows[node.new_name.unescaped.to_sym] = { line: node.location.start_line, arity: target[:arity], via: node.old_name.unescaped } if target
    false
  end
  rows
end

  def self.members(rows)
    rows.map do |name, row|
      args = Array.new(row[:arity], "top") + ["?::String?"]
      "  def #{name}: (#{args.join(', ')}) -> true"
    end.join("\n")
  end

# The top-level modules the app's own files open and never as a class:
# a test class such as GithubFetcher::RepoTest can be declared in one.
def self.namespaces(app_files)
  kinds = Hash.new { _1[_2] = [] }
  app_files.each_value do |text|
    result = Prism.parse(text)
    next unless result.success?
    result.value.statements.body.each do |node|
      kinds[node.constant_path.slice] << node.class if node.is_a?(Prism::ModuleNode) || node.is_a?(Prism::ClassNode)
    end
  end
  # A directory under an autoload root that no file opens is a module the
  # autoloader makes, such as Users for app/controllers/users/, unless Ruby
  # already defines the name.
  app_files.each_key do |path|
    parts = path.split("/")
    next unless parts.first == "app" && parts.size > 3 && !%w[assets javascript views].include?(parts[1])
    dir = parts[2] == "concerns" ? parts[3] : parts[2]
    next if dir.nil? || dir.end_with?(".rb")
    name = dir.split("_").map(&:capitalize).join
    kinds[name] << Prism::ModuleNode unless kinds.key?(name) || Object.const_defined?(name, false)
  end
  kinds.select { |_, seen| seen.uniq == [Prism::ModuleNode] }.keys
end

def self.generate(files, lock, cache, app_files = {})
    sources = sources(lock, cache)
    mt = assertions(sources.fetch("lib/minitest/assertions.rb"))
    rails = assertions(sources.fetch("lib/active_support/testing/assertions.rb"), mt)
    rails.merge!(aliases(sources.fetch("lib/active_support/test_case.rb"), mt.merge(rails)))
    raise unless mt.key?(:assert_equal) && rails.key?(:assert_not)
    # The collection assertions have their own, narrower signatures in
    # contracts/gems/minitest/assertion_calls; a second definition here would clash.
    [mt, rails].each { |rows| CALL_CONTRACTS.each { rows.delete(_1) } }
    raise "Tail through a call contract" if (mt.values + rails.values).any? { CALL_CONTRACTS.include?(_1[:via].to_sym) }
    test_case = sources.fetch("lib/active_support/test_case.rb")
    raise unless test_case.include?("class TestCase < ::Minitest::Test") &&
                 test_case.include?("extend ActiveSupport::Testing::Declarative") &&
                 test_case.include?("include ActiveSupport::Testing::Assertions")
    raise unless sources.fetch("lib/minitest/test.rb").include?("include Minitest::Assertions")
    raise unless sources.fetch("lib/action_dispatch/testing/integration.rb").include?("class IntegrationTest < ActiveSupport::TestCase")
    raise unless sources.fetch("lib/active_support/testing/declarative.rb").include?("define_method(test_name, &block)")
    raise unless sources.fetch("lib/active_support/testing/setup_and_teardown.rb").include?("set_callback(:setup, :before, *args, &block)")
    parents = %w[ActiveSupport::TestCase ActionDispatch::IntegrationTest] + BASES.keys
modules = namespaces(app_files)
# The app's Active Record models, which the model contracts declare.
models = PortableSchema.model_nodes(app_files, true).select { |_, defs| defs.any? { _2.superclass&.slice == "ApplicationRecord" } }
# The modules the autoloader makes for nested directories, such as
# Accounts::OutsideApps for app/controllers/accounts/outside_apps/, where no
# file defines the name.
defined = app_files.values.flat_map { |text| Sigfactory::Outline.of(text).map(&:name) }
directories = app_files.keys.flat_map do |path|
  parts = path.split("/")
  next [] unless parts.first == "app" && parts.size > 4 && !%w[assets javascript views].include?(parts[1])
  dirs = parts[2...-1].reject { _1 == "concerns" }.map { |dir| dir.split("_").map(&:capitalize).join }
  (2..dirs.size).map { dirs.first(_1).join("::") }
end.uniq - defined - models.keys
nodes = PortableSchema.model_nodes(files)
# A top-level class written in one of the app's modules, such as
# class GithubFetcher::RepoTest.
files.each do |path, text|
  PortableSchema.parse(text).grep(Prism::ClassNode).each do |node|
    name = node.constant_path.slice
    parts = name.split("::")
    next unless name.match?(/\A[A-Z]\w*(?:::[A-Z]\w*)+\z/) && modules.include?(parts.first)
    # A deeper one, such as Oauth::Client::MetadataDocumentTest, needs each
    # middle name to be a model or a directory the autoloader makes a module.
    middle = (2...parts.size).map { parts.first(_1).join("::") }
    nodes[name] << [path, node] if middle.all? { models.key?(_1) || directories.include?(_1) }
  end
  # The same class written inside the module, such as
  # module ApplicationCable; class ConnectionTest.
  PortableSchema.parse(text).grep(Prism::ModuleNode).each do |outer|
    next unless outer.constant_path.is_a?(Prism::ConstantReadNode) && modules.include?(outer.constant_path.slice)
    (outer.body&.body || []).grep(Prism::ClassNode).each do |node|
      next unless node.constant_path.is_a?(Prism::ConstantReadNode)
      nodes["#{outer.constant_path.slice}::#{node.constant_path.slice}"] << [path, node]
    end
  end
end
candidates = nodes.filter_map do |name, defs|
      # A class written in several files is one class when every file
      # names the same superclass; Ruby refuses a reopening with another.
      written = defs.map { _2.superclass&.slice }.uniq
      next unless written.one?
      path, node = defs.first
      { name:, parent: written.first, path:, line: node.location.start_line }
    end
    # A test may inherit an app test case, such as ApplicationSystemTestCase,
    # which is kept when it reaches a Rails base the same way.
    classes = []
    loop do
      more = candidates.select { |row| !classes.include?(row) && (parents.include?(row[:parent]) || classes.any? { _1[:name] == row[:parent] }) }
      break if more.empty?
      classes.concat(more)
    end
    bases = bases(classes.map { _1[:parent] }.uniq, lock, cache)
    text = <<~RBS
      module ::Minitest
      end
      module ::Minitest::Assertions
      #{members(mt)}
      end
      class ::Minitest::Runnable
      end
      class ::Minitest::Test < ::Minitest::Runnable
        include ::Minitest::Assertions
      end
      module ::ActiveSupport
      end
      class ::ActiveSupport::TestCase < ::Minitest::Test
        def self.setup: () { () [self: instance] -> void } -> void
        def self.test: (::String) { () [self: instance] -> void } -> void
      #{members(rails)}
      end
      module ::ActionDispatch
      end
      class ::ActionDispatch::IntegrationTest < ::ActiveSupport::TestCase
      end
    RBS
    bases.each_key do |base|
      parts = base.split("::")
      (1...parts.size).each { text << "module ::#{parts.first(_1).join('::')}\nend\n" }
      text << "class ::#{base} < ::ActiveSupport::TestCase\nend\n"
    end
classes.filter_map { _1[:name].split("::").first if _1[:name].include?("::") }.uniq.each { text << "module ::#{_1}\nend\n" }
classes.flat_map { |row| parts = row[:name].split("::"); (2...parts.size).map { parts.first(_1).join("::") } }.uniq
  .each do |outer|
    # A model is reopened without its superclass, which the model contracts
    # give, so this file stands alone in a probe.
    text << "module ::#{outer}\nend\n" if directories.include?(outer)
    text << "class ::#{outer}\nend\n" if models.key?(outer)
  end
classes.each { text << "class ::#{_1[:name]} < ::#{_1[:parent]}\nend\n" }
    evidence = { files: sources.transform_values { Digest::SHA256.hexdigest(_1) }, minitest: mt, rails:, classes:, bases:,
                 assumptions: ["Standard Rails testing mixins and callbacks", "Spec guard permits test registration",
                               "No assertion overrides or nonlocal exits", "Only normal return values"] }
    [text, evidence]
  end
end
