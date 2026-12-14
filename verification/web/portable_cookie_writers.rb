# frozen_string_literal: true

require "rbconfig"
require_relative "portable_parameters"

module PortableCookieWriters
  # The return type the written RBS gives `SecureRandom.hex`. The report
  # does not copy it: `hex` there is the conformance, which saw the class
  # of a fresh value, and Lean compares the two.
  HEX_RETURN = "::String"
  SECURE_RANDOM = { "securerandom" => { "lib/securerandom.rb" => ["SecureRandom.extend(Random::Formatter)", "public :gen_random"] } }.freeze
  FORMATTER = "random/formatter.rb"

  def self.formatter_plan(lock, cache)
    sources = PortableParameters.sources(lock, cache, files: SECURE_RANDOM) or return
    file = File.join(RbConfig::CONFIG.fetch("rubylibdir"), FORMATTER)
    return unless File.file?(file)
    body = File.binread(file)
    signature = PortableParameters.source_evidence(FORMATTER, body, ["def hex(n=nil)", 'random_bytes(n).unpack1("H*")'], "ruby-#{RUBY_VERSION}")
    { sources:, formatter: signature } if signature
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

  def self.probe(signature, report)
    return { accepted: 0, rejected: 0 } unless report[:hex]
    ruby = <<~RUBY
      class SigfactoryFormatterProbe
        def token = SecureRandom.hex(16)
        def default_token = SecureRandom.hex
        def wrong_argument = SecureRandom.hex("16")
        def wrong_result = SecureRandom.hex(16)
      end
    RUBY
    rbs = <<~RBS
      class SigfactoryFormatterProbe
        def token: () -> ::String
        def default_token: () -> ::String
        def wrong_argument: () -> ::String
        def wrong_result: () -> ::Integer
      end
    RBS
    diagnostics = Portable.measure({ "app/formatter_probe.rb" => ruby }, signature + rbs)[:diagnostics]
    expected = [[4, "Ruby::ArgumentTypeMismatch"], [5, "Ruby::MethodBodyTypeMismatch"]]
    raise "Unexpected formatter probe diagnostics #{diagnostics}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: 2, rejected: expected.size }
  end

  def self.render(root, cache, files, report, output, signature)
    conformance = File.join(output, "cookie_observations.json")
    return [signature, { unresolved: "missing formatter conformance" }] unless File.file?(conformance)
    observation = JSON.parse(File.read(conformance))
    return [signature, { unresolved: "missing formatter conformance" }] unless observation["hex"]
    lock = File.binread(File.join(root, "Gemfile.lock"))
    raise "Different formatter lock" unless observation.fetch("lock") == Digest::SHA256.hexdigest(lock)
    expected = JSON.parse(JSON.generate(formatter_plan(lock, cache)))
    raise "Different formatter evidence" unless observation.fetch("hex_sources") == expected
    controllers = report[:contracts][:strong_parameters][:sources] ? report[:contracts][:strong_parameters].fetch(:controllers) : []
    config = Dir.glob("config/**/*.rb", base: root).sort.to_h do |name|
      path = File.realpath(File.join(root, name))
      raise "Source outside root" unless path.start_with?(root + "/")
      [name, File.binread(path)]
    end
    audit = audit(files.merge(config), controllers)
    audit.merge!(hex: observation.fetch("hex"), sources: expected)
    rbs = <<~RBS
      module ::SecureRandom
        def self.hex: (?::Integer?) -> #{HEX_RETURN}
      end
    RBS
    [signature + rbs, audit]
  end
end
