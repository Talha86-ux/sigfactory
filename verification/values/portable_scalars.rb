# frozen_string_literal: true

require_relative "../application/portable_flow"

module PortableScalars
  BLANK_PATH = "lib/active_support/core_ext/object/blank.rb"

  def self.blank_source(lock, cache)
    package = Inventory.packages(lock, cache).find { _1[:name] == "activesupport" }
    return unless package && package[:sha256]
    Inventory.sources(File.join(cache, "#{package.fetch(:id)}.gem")) do |path, entry|
      next unless path == BLANK_PATH
      source = entry.read
      string = PortableSchema.parse(source).grep(Prism::ClassNode).find { _1.constant_path.slice == "String" }
      method = string&.body&.body&.grep(Prism::DefNode)&.find { _1.name == :blank? }
      return unless method && !method.receiver && !method.parameters && method.body.is_a?(Prism::StatementsNode)
      body = method.body.body
      return unless body.one? && body.first.is_a?(Prism::OrNode) && body.first.left.slice == "empty?"
      calls = %w[BLANK_RE.match?(self) ENCODED_BLANKS[self.encoding].match?(self)]
      return unless calls.all? { |name| body.first.right.breadth_first_search { _1.is_a?(Prism::CallNode) && _1.slice == name } }
      return { path:, gem: package[:id], digest: Digest::SHA256.hexdigest(source), line: method.location.start_line }
    end
    nil
  end

  def self.prefixes(files)
    files.flat_map do |path, source|
      sites = []
      Prism.parse(source).value.breadth_first_search do |node|
        if node.is_a?(Prism::CallNode) && node.name == :[] && node.receiver && !node.block
          start, length, extra = node.arguments&.arguments
          if !extra && start.is_a?(Prism::IntegerNode) && start.value.zero? &&
             length.is_a?(Prism::IntegerNode) && (0..2_147_483_647).cover?(length.value)
            sites << { path:, line: node.location.start_line, length: length.value }
          end
        end
        false
      end
      sites
    end
  end

  def self.render(files, lock, cache, text)
    source = blank_source(lock, cache)
    sites = prefixes(files)
    lengths = sites.map { _1[:length] }.uniq.sort
    declarations = []
    declarations << "  def blank?: () -> bool" if source
    unless lengths.empty?
      arms = lengths.map { "(0, #{_1}) -> ::String" }
      declarations << "  def []: #{(arms + ['...']).join("\n    | ")}"
    end
    rendered = declarations.empty? ? text : text + "class ::String\n#{declarations.join("\n")}\nend\n"
    rendered += <<~RBS
      class ::Integer
        def clamp: (::Integer?, ::Integer?) -> ::Integer
                 | ...
      end
    RBS
    [rendered, { blank: source, prefixes: sites,
       assumptions: ["ordinary CRuby String#[] and Integer#clamp", "standard Active Support String extension loaded"] }]
  end

  def self.probe(text, facts)
    methods = ["def bound(s) = 5.clamp(0, s)", "def float_bound(s) = 5.clamp(0, s)"]
    invalid = [3]
    facts[:prefixes].map { _1[:length] }.uniq.sort.each do |length|
      methods << "def prefix_#{length}(s) = s[0, #{length}]"
      methods << "def overrun_#{length}(s) = s[1, #{length}]"
      invalid << methods.size + 1
    end
    if facts[:blank]
      methods << "def blank(s) = s.blank?"
      methods << "def wrong_blank(s) = s.blank?"
      invalid << methods.size + 1
    end
    signatures = methods.map do |method|
      name = method[/^def (\w+)/, 1]
      arg, type = case name
                  when "bound" then ["::Integer?", "::Integer"]
                  when "float_bound" then ["::Float", "::Integer"]
                  when "blank" then ["::String", "bool"]
                  else ["::String", "::String"]
                  end
      "  def #{name}: (#{arg}) -> #{type}"
    end
    source = (["class ScalarProbe"] + methods + ["end"]).join("\n")
    rbs = text + "class ::ScalarProbe\n#{signatures.join("\n")}\nend\n"
    diagnostics = Portable.measure({ "app/scalar_probe.rb" => source }, rbs)[:diagnostics]
    expected = invalid.map { [_1, "Ruby::MethodBodyTypeMismatch"] }
    raise "Unexpected scalar diagnostics #{diagnostics}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected
    expected.size
  end
end
