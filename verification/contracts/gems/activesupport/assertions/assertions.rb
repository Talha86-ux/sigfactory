# frozen_string_literal: true

# The contract of the test helpers: each assertion of Minitest and Active
# Support whose body ends in `true` or in a tail call to one that does
# returns true, ActiveSupport::TestCase takes `setup` and `test` blocks
# run on the test, and each test class of the application, on a Rails
# base test case, is declared with its superclass. README.md beside this
# file says what it stands on.
#
# Boundary: this file reads the locked sources and the application's test
# and code files, and writes signatures. It never executes an
# application's test helper.

require "prism"
require_relative "../../../contract"
require_relative "../../../class_body"
require_relative "../../../../models/portable_schema"
require_relative "../../../../../lib/sigfactory/outline"
require_relative "tails"

module Contracts
  class Assertions < Contract
    about "The assertions of Minitest and Active Support that return true, the setup and test blocks of ActiveSupport::TestCase, and the application's test classes on the Rails base test cases."
    # The place holds no signature before it: the test helpers come first.
    after "tests"

    # Every assertion whose body ends in `true` or in a tail call to such
    # an assertion, read from the locked bodies. The block gives the
    # candidates in the order of the file; `write` follows the tail calls.
    stands_on "minitest", { "lib/minitest/assertions.rb" => [] } do |source|
      found = candidates(source)
      { candidates: found } if found
    end
    # The class bodies below hold no method, so their lines are read from
    # the tree: a line of text says only that it is somewhere in the file.
    stands_on "minitest", { "lib/minitest/test.rb" => [] } do |source|
      {} if ClassBody.says?(source, "Minitest::Test", :include, "Minitest::Assertions")
    end
    stands_on "activesupport", { "lib/active_support/testing/assertions.rb" => [] } do |source|
      found = candidates(source)
      { candidates: found } if found
    end
    stands_on "activesupport", { "lib/active_support/test_case.rb" => [] } do |source|
      found = aliases(source)
      { aliases: found } if found && test_case?(source)
    end
    # These two lines run in methods, whose bodies are on the reviewed list.
    stands_on "activesupport",
      "lib/active_support/testing/declarative.rb" => ["ActiveSupport::Testing::Declarative#test: define_method(test_name, &block)"],
      "lib/active_support/testing/setup_and_teardown.rb" => [
        "ActiveSupport::Testing::SetupAndTeardown::ClassMethods#setup: set_callback(:setup, :before, *args, &block)"
      ]
    at_run_time "the instance methods the test class already defines",
      free: "test raises on a name the class already defines, so a block it keeps always becomes a new method"
    at_run_time "the setup callback chain of the test class and the options given to setup",
      free: "the chain and its options decide when and whether the block runs, never the test it runs on"
    stands_on "actionpack", { "lib/action_dispatch/testing/integration.rb" => [] } do |source|
      {} if ClassBody.superclass(source, "ActionDispatch::IntegrationTest") == "ActiveSupport::TestCase"
    end
    # A Rails base test case adds helpers on top of ActiveSupport::TestCase.
    # A test class on one gets the same assertions and test blocks, once
    # the locked file shows that base descending from
    # ActiveSupport::TestCase. A base of a gem the lock does not hold is
    # left out, and a test class on it stops the contract.
    BASES = {
      "ActionController::TestCase" => ["actionpack", "lib/action_controller/test_case.rb", :action_controller],
      "ActiveJob::TestCase" => ["activejob", "lib/active_job/test_case.rb", :active_job],
      "ActionMailer::TestCase" => ["actionmailer", "lib/action_mailer/test_case.rb", :action_mailer],
      "ActionView::TestCase" => ["actionview", "lib/action_view/test_case.rb", :action_view],
      "ActionDispatch::SystemTestCase" => ["actionpack", "lib/action_dispatch/system_test_case.rb", :system_test],
      "ActionCable::Connection::TestCase" => ["actioncable", "lib/action_cable/connection/test_case.rb", :action_cable]
    }.freeze
    BASES.each do |name, (gem, file, part)|
      stands_on gem, { file => [] }, part: do |source|
        {} if ClassBody.superclass(source, name) == "ActiveSupport::TestCase"
      end
    end
    derives "the assertions of Minitest whose body ends in true or in a tail call to one that does, read from the locked bodies",
      "the assertions of Active Support that end the same way, and its plain aliases of them, read from the locked bodies",
      "that ActiveSupport::TestCase is a Minitest::Test that extends Declarative, includes Testing::Assertions, and prepends SetupAndTeardown, read from the locked class body",
      "that Minitest::Test includes Minitest::Assertions, read from the locked class body",
      "that ActionDispatch::IntegrationTest and each Rails base test case the application uses descend from ActiveSupport::TestCase, read from the locked class declarations"
    assumes "Standard Rails testing mixins and callbacks", "Spec guard permits test registration",
      "No assertion overrides or nonlocal exits", "Only normal return values"
    # It calls each assertion that this contract would type on the locked
    # gems, with an argument that passes, and reads the structure facts
    # from the loaded classes.
    observed_by "assertions_conformance", on: :archives

    # What ActiveSupport::TestCase says at the top of its body: the test and
    # setup blocks come from Declarative and SetupAndTeardown, and the
    # assertions from Testing::Assertions.
    TEST_CASE = [[:extend, "ActiveSupport::Testing::Declarative"], [:include, "ActiveSupport::Testing::Assertions"],
      [:prepend, "ActiveSupport::Testing::SetupAndTeardown"]].freeze
    PARENTS = %w[ActiveSupport::TestCase ActionDispatch::IntegrationTest].freeze

    def self.write(page)
      # The conformance stops the run where a fact of the test and setup
      # blocks is not so, so each is written for true.
      seen = page.observed(test_method: true, passed: true, runs_on_test: true, setup_first: true, duplicate_refused: true)
      sources = page.sources
      mt, rails = AssertionTails.typed(sources.fetch("lib/minitest/assertions.rb").fetch(:candidates),
        sources.fetch("lib/active_support/testing/assertions.rb").fetch(:candidates), sources.fetch("lib/active_support/test_case.rb").fetch(:aliases))
      page.stop("no assert_equal in Minitest or no assert_not in Active Support") unless mt.key?(:assert_equal) && rails.key?(:assert_not)
      page.stop("an assertion ends in a call contract") if (mt.values + rails.values).any? { AssertionTails::CALL_CONTRACTS.include?(_1[:via].to_sym) }
      # An assertion is typed only where the conformance saw it give true.
      # It runs each one the list above holds, so one it did not see is a
      # conformance of another version, and is left out with the reason.
      # One whose tail calls a left-out assertion goes too: the certificate
      # follows the tail calls.
      returned = seen.fetch("returned")
      unobserved = (mt.keys + rails.keys).reject { returned[_1.to_s] == "true" }.to_h { [_1, "the conformance did not see it give true"] }
      loop do
        [mt, rails].each { |rows| unobserved.each_key { rows.delete(_1) } }
        known = mt.merge(rails)
        broken = known.select { |_, row| row[:via] != "true" && !known.key?(row[:via].to_sym) }
        break if broken.empty?
        broken.each { |name, row| unobserved[name] = "it ends in #{row[:via]}, which is left out" }
      end
      page.stop("the conformance saw no assert_equal or assert_not give true") unless mt.key?(:assert_equal) && rails.key?(:assert_not)
      files = page.files
      classes, text = test_classes(files.select { |path, _| path.start_with?("test/") }, files.select { |path, _| path.start_with?("app/", "lib/") })
      bases = classes.map { _1[:parent] }.uniq & BASES.keys
      bases.each { page.stop("#{_1} stands on no locked file") unless page.part?(BASES.fetch(_1).last) }
      evidence = bases.to_h do |name|
        _, file, = BASES.fetch(name)
        found = sources.fetch(file)
        [name, { gem: found.fetch(:gem), path: file, sha256: found.fetch(:sha256) }]
      end
      page.add(signatures(mt, rails, bases) + text)
      # Later contracts read the test classes; certify reads the rows.
      page.note(minitest: mt, rails:, classes:, bases: evidence, unobserved:)
    end

    # Each definition of an assertion with the shape of the rule, in the
    # order of the file, and what its body ends in: true, a call, or nil.
    def self.candidates(source)
      parsed = Prism.parse(source)
      return unless parsed.success?
      definitions = []
      parsed.value.breadth_first_search do |node|
        definitions << node if node.is_a?(Prism::DefNode) && !node.receiver
        false
      end
      definitions.group_by(&:name).values.select(&:one?).map(&:first).filter_map do |node|
        next unless node.name.match?(/\A(?:assert|refute)(?:_[a-z_]+)?\z/) && node.body.is_a?(Prism::StatementsNode)
        params = node.parameters
        next unless params && params.requireds.all? { _1.is_a?(Prism::RequiredParameterNode) } &&
                    params.optionals.one? && params.optionals.first.value.is_a?(Prism::NilNode) &&
                    params.compact_child_nodes.size == params.requireds.size + 1
        next if node.breadth_first_search { _1.is_a?(Prism::ReturnNode) }
        last = node.body.body.last
        ends = if last.is_a?(Prism::TrueNode) then "true"
               elsif last.is_a?(Prism::CallNode) && !last.receiver && !last.block then last.name.to_s
               end
        { name: node.name, line: node.location.start_line, arity: params.requireds.size, ends: } if ends
      end
    end

    # Whether ActiveSupport::TestCase is a Minitest::Test whose body says
    # each mixin of TEST_CASE as a statement of its own.
    def self.test_case?(source)
      ClassBody.superclass(source, "ActiveSupport::TestCase") == "Minitest::Test" &&
        TEST_CASE.all? { |verb, mixin| ClassBody.says?(source, "ActiveSupport::TestCase", verb, mixin) }
    end

    # Plain aliases, such as assert_not_nil for refute_nil in
    # ActiveSupport::TestCase, in the order of the file.
    def self.aliases(source)
      parsed = Prism.parse(source)
      return unless parsed.success?
      rows = []
      parsed.value.breadth_first_search do |node|
        if node.is_a?(Prism::AliasMethodNode) && node.new_name.is_a?(Prism::SymbolNode) && node.old_name.is_a?(Prism::SymbolNode)
          rows << { name: node.new_name.unescaped, old: node.old_name.unescaped, line: node.location.start_line }
        end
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

    def self.signatures(mt, rails, bases)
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
      bases.each do |base|
        parts = base.split("::")
        (1...parts.size).each { text << "module ::#{parts.first(_1).join('::')}\nend\n" }
        text << "class ::#{base} < ::ActiveSupport::TestCase\nend\n"
      end
      text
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

    # The application's test classes on a Rails base, and the declarations
    # of them and of the modules and classes they are written in.
    def self.test_classes(files, app_files)
      parents = PARENTS + BASES.keys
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
      files.each do |path, text|
        # A top-level class written in one of the app's modules, such as
        # class GithubFetcher::RepoTest.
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
      [classes, declarations(classes, models, directories)]
    end

    def self.declarations(classes, models, directories)
      text = +""
      classes.filter_map { _1[:name].split("::").first if _1[:name].include?("::") }.uniq.each { text << "module ::#{_1}\nend\n" }
      classes.flat_map { |row| parts = row[:name].split("::"); (2...parts.size).map { parts.first(_1).join("::") } }.uniq
        .each do |outer|
          # A model is reopened without its superclass, which the model contracts
          # give, so this file stands alone in a probe.
          text << "module ::#{outer}\nend\n" if directories.include?(outer)
          text << "class ::#{outer}\nend\n" if models.key?(outer)
        end
      classes.each { text << "class ::#{_1[:name]} < ::#{_1[:parent]}\nend\n" }
      text
    end

    # Lean decides, for each assertion written to return true, that a
    # normal return of its chain of tail calls gives true.
    def self.certify(lean, report, signatures)
      methods = report.fetch("minitest").merge(report.fetch("rails"))
      methods.each_key do |key|
        owner = report.fetch("minitest").key?(key) ? "Minitest::Assertions" : "ActiveSupport::TestCase"
        written = signatures.methods(owner, key, kind: :instance)
        raise "Unexpected declarations of #{key}" unless written.one? && written.first.overloads.one?
        fn = written.first.overloads.first.method_type.type
        raise "Changed arity of #{key}" unless fn.required_positionals.size == methods.fetch(key).fetch("arity")
        value = fn.return_type.to_s
        raise "#{key} returns #{value}" unless %w[true false].include?(value)
        lean.state "∀ (v : Bool), Execution #{chain(key, methods)} (some v) → v = #{value}", by: "fun _ h => normal h",
          about: "A normal return of #{key} gives #{value}."
      end
    end

    def self.chain(key, methods, seen = [])
      raise "Cyclic tail" if seen.include?(key)
      via = methods.fetch(key).fetch("via")
      return "(.literal true)" if via == "true"
      "(.call #{chain(via, methods, seen + [key])})"
    end
  end
end
