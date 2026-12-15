# frozen_string_literal: true

# The contract of SecureRandom.hex, and of the signed cookies that a
# controller fills with it: hex gives a String, and an audit of the
# application's files finds each controller method that reads a signed
# cookie and fills it with hex on a blank value. The audit goes into the
# report; the RBS says only what hex gives. README.md beside this file says
# what it stands on.
#
# Boundary: this file reads the locked source of securerandom, Ruby's own
# formatter, the application's files, and what the conformance saw, and
# writes signatures. It loads no gem of the application;
# cookie_writers_conformance.rb does.

require "rbconfig"
require_relative "../../../contract"

module Contracts
  class CookieWriters < Contract
    about "SecureRandom.hex gives a String, and the signed cookies a controller fills with it."
    after "cookies"

    at_run_time "Random::Formatter on SecureRandom", guarded: "The contract stops if the conformance cannot observe hex from the expected formatter file."
    at_run_time "SecureRandom.gen_random", free: "The random bytes change the characters. Packing them as hexadecimal still gives a string."

    # Ruby's own file is in no gem archive, so its evidence rides on the
    # evidence of securerandom's file, which hands hex over to it.
    FORMATTER = "random/formatter.rb"
    stands_on "securerandom", "lib/securerandom.rb" => ["SecureRandom.extend(Random::Formatter)", "public :gen_random"] do |_source|
      file = File.join(RbConfig::CONFIG.fetch("rubylibdir"), FORMATTER)
      if File.file?(file)
        formatter = LockedFiles.file_evidence(FORMATTER, File.binread(file), ["def hex(n=nil)", 'random_bytes(n).unpack1("H*")'],
          "ruby-#{RUBY_VERSION}")
        { formatter: } if formatter
      end
    end
    # It runs hex on the bundle's Ruby, and a signed cookie through the booted application.
    observed_by "cookie_writers_conformance"

    # The return type the written RBS gives `SecureRandom.hex`. The report
    # does not copy it: `hex` there is what the conformance saw, the class
    # of a fresh value, and Lean compares the two.
    HEX_RETURN = "::String"

    def self.write(page)
      seen = page.observed
      # The conformance saw no hex when Ruby's formatter was another file than the planned one.
      page.stop("missing formatter conformance") unless seen["hex"]
      root = page.run.root
      controllers = page.wrote("strong_parameters")&.fetch(:controllers) || []
      config = Dir.glob("config/**/*.rb", base: root).sort.to_h do |name|
        path = File.realpath(File.join(root, name))
        raise "Source outside root" unless path.start_with?(root + "/")
        [name, File.binread(path)]
      end
      page.add(<<~RBS)
        module ::SecureRandom
          def self.hex: (?::Integer?) -> #{HEX_RETURN}
        end
      RBS
      page.note(**audit(page.files.merge(config), controllers), hex: seen.fetch("hex"))
    end

    def self.call?(node, name)
      node.is_a?(Prism::CallNode) && node.name == name && !node.block && !node.safe_navigation?
    end

    def self.chain(node)
      return unless node.is_a?(Prism::CallNode) && !node.arguments
      return [[], node.location.start_offset] if call?(node, :cookies) && !node.receiver
      return unless %i[permanent signed encrypted].any? { call?(node, _1) }
      base, offset = chain(node.receiver)
      [base + [node.name], offset] if base
    end

    def self.access(node)
      return unless %i[[] []=].any? { call?(node, _1) }
      wrappers, offset = chain(node.receiver)
      return unless wrappers
      args = node.arguments&.arguments || []
      return unless args.size == (node.name == :[] ? 1 : 2)
      key = args.first
      return unless key.is_a?(Prism::SymbolNode) || key.is_a?(Prism::StringNode)
      { key: key.unescaped, signed: [[:signed], [:permanent, :signed]].include?(wrappers), offset:,
        line: node.location.start_line, write: node.name == :[]= }
    end

    def self.byte_count(node)
      return unless call?(node, :hex) && %w[SecureRandom ::SecureRandom].include?(node.receiver&.slice)
      args = node.arguments&.arguments
      count = args.first if args&.one?
      count.value if count.is_a?(Prism::IntegerNode) && count.value.positive?
    end

    def self.writer(method)
      return unless method.is_a?(Prism::DefNode) && !method.parameters && !method.receiver
      statements = method.body&.body if method.body.is_a?(Prism::StatementsNode)
      return unless statements&.size == 3
      read, branch, result = statements
      return unless read.is_a?(Prism::LocalVariableWriteNode) && result.is_a?(Prism::LocalVariableReadNode) && result.name == read.name
      input = access(read.value)
      return unless input && input[:signed] && !input[:write]
      return unless branch.is_a?(Prism::IfNode) && !branch.subsequent && call?(branch.predicate, :blank?) && !branch.predicate.arguments
      predicate = branch.predicate.receiver
      return unless predicate.is_a?(Prism::LocalVariableReadNode) && predicate.name == read.name
      choices = branch.statements&.body
      return unless choices&.size == 2
      assign, store = choices
      output = access(store)
      return unless output && output[:signed] && output[:write] && output[:key] == input[:key]
      value = store.arguments.arguments.last
      return unless value.is_a?(Prism::LocalVariableReadNode) && value.name == read.name
      return unless assign.is_a?(Prism::LocalVariableWriteNode) && assign.name == read.name
      bytes = byte_count(assign.value) or return
      { method: method.name, line: method.location.start_line, key: input[:key], write_offset: output[:offset],
        read_line: input[:line], write_line: output[:line], bytes: }
    end

    def self.audit(files, controllers)
      checked = files.reject { |path, _| path.start_with?("test/") }
      accesses = []
      escapes = []
      checked.each do |path, source|
        roots = []
        allowed = []
        parsed = Prism.parse(source)
        unless parsed.success?
          escapes << path
          next
        end
        parsed.value.breadth_first_search do |node|
          if call?(node, :cookies) || call?(node, :cookie_jar)
            roots << node.location.start_offset
          elsif (row = access(node))
            accesses << row.merge(path:)
            allowed << row.fetch(:offset)
          end
          false
        end
        escapes << path unless (roots - allowed).empty?
      end
      groups = PortableSchema.model_nodes(checked.select { |path, _| path.start_with?("app/controllers/") }, true)
      candidates = controllers.flat_map do |controller|
        name = controller.fetch(:owner)
        path, klass = groups.fetch(name).first
        (klass.body&.body || []).filter_map do |method|
          row = writer(method) or next
          writes = accesses.select { _1[:write] && _1[:key] == row.fetch(:key) }
          unique = writes.one? && writes.first.values_at(:path, :offset) == [path, row.fetch(:write_offset)]
          { **row, owner: name, path:, sha256: Digest::SHA256.hexdigest(checked.fetch(path)),
            observed_writers: writes.size, single_audited_writer: unique && escapes.empty?,
            return_type_under_assumptions: ("::String" if unique && escapes.empty?) }
        end
      end
      { candidates:, escaped_access_files: escapes, assumptions: ["standard cookie signing and blank? dispatch",
        "only the audited issuer has written this key under the active signer", "no authenticated non-string legacy cookie",
        "no indirect writers through reflection, external code or custom middleware"] }
    end

    def self.examples(probe, _report)
      probe.accepts "SecureRandom.hex(16)", as: "::String"
      probe.accepts "SecureRandom.hex", as: "::String"
      probe.refuses 'SecureRandom.hex("16")', as: "::String", because: "Ruby::ArgumentTypeMismatch"
      probe.refuses "SecureRandom.hex(16)", as: "::Integer"
    end

    def self.certify(lean, report, signatures)
      methods = signatures.methods("SecureRandom", :hex, kind: :singleton)
      method = methods.first
      # The shape around the return type, which no theorem speaks of: one
      # singleton method, and an optional integer argument. A change here is
      # a change of the contract, not of an application.
      raise "Changed formatter declaration" unless methods.one? && method.overloads.one? &&
        method.overloads.first.method_type.type.optional_positionals.map { _1.type.to_s } == ["::Integer?"]
      hex = report.fetch("hex")
      # The class a legacy signed value kept. The model uses it to refuse an
      # unconditional string for the cookie, and the written RBS does not
      # state that class.
      raise "Changed observed legacy cookie type" unless hex["legacy_class"] == "Integer"
      lengths = hex.fetch("lengths").map do |row|
        bytes, length = row.values_at("bytes", "length")
        raise "Unexpected hex lengths" unless [bytes, length].all? { _1.is_a?(Integer) && _1 >= 0 }
        lean.tuple(bytes, length)
      end
      lean.decide "checkLengths", lean.list(lengths), about: "The length of hex for each count of bytes, as the conformance measured it."
      lean.decide "accepts", lean.word(hex.fetch("fresh_class")), lean.word(signatures.returns("SecureRandom", :hex, kind: :singleton)),
        about: "The class of a fresh value against the return type the RBS writes."
    end
  end
end
