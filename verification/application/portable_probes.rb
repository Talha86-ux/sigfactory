# frozen_string_literal: true

# Unreachable checker code and test-block sentinels stay in temporary
# copies. Confirm that replacing test registration did not hide its body.
require "prism"

module PortableProbes
  def self.inject(text)
    parsed = Prism.parse(text)
    raise unless parsed.success?
    offsets = []
    parsed.value.breadth_first_search do |node|
      if node.is_a?(Prism::CallNode) && node.name == :test && !node.receiver && node.block.is_a?(Prism::BlockNode)
        body = node.block.body
        # A test body with rescue or ensure is a BeginNode around the
        # statements; the probe goes before its first statement.
        body = body.statements if body.is_a?(Prism::BeginNode)
        raise "Unsupported test body" unless body.is_a?(Prism::StatementsNode)
        offsets << body.location.start_offset
      end
      false
    end
    copy = text.b.dup
    offsets.sort.reverse_each { |offset| copy.insert(offset, "nil.__sigfactory_probe__; ") }
    raise unless Prism.parse(copy).success?
    [copy, offsets.size]
  end

  def self.test_bodies(files, sig)
    counts = {}
    copies = files.to_h do |path, text|
      next [path, text] unless path.start_with?("test/")
      changed, counts[path] = inject(text)
      [path, changed]
    end
    result = Portable.measure(copies, sig)
    # Steep checks the block of a call it cannot resolve more than once, so
    # one probe can be reported twice at the same place.
    actual = result.fetch(:diagnostics).select { _1[:id] == "Ruby::NoMethod" && _1[:message].include?("__sigfactory_probe__") }.uniq { _1.values_at(:path, :line, :column) }
    raise "Unchecked tests" unless actual.map { _1[:path] }.tally == counts.reject { |_, v| v.zero? }
    counts
  end

  def self.flow(report, sig)
    code = []
    rbs = []
    errors = []
    report.fetch(:flow).fetch(:bindings).each do |owner, vars|
      code << "class #{owner}"
      rbs << "class ::#{owner}"
      vars.each do |var, info|
        method = "check_#{code.size}"
        rbs << "  def #{method}: () -> ::#{info[:owner]}#{'?' if info[:optional]}"
        code << "  def #{method} = #{var}"
        rbs << "  def #{method}_bad: () -> void"
        code << "  def #{method}_bad = #{var}.__probe_missing"
        errors << [code.size, "Ruby::NoMethod"]
      end
      code << "end"
      rbs << "end"
    end
    code << "class FinderProbe"
    rbs << "class FinderProbe"
    report.fetch(:models).each do |row|
      field = row[:columns].find { _1[:type] }
      next unless field
      name = "check_#{code.size}"
      owner = row[:owner]
      %w[find_by! find_by].each_with_index do |finder, i|
        rbs << "  def #{name}_#{i}: () -> ::#{owner}"
        code << "  def #{name}_#{i} = #{owner}.#{finder}(#{field[:name]}: nil)"
        errors << [code.size, "Ruby::MethodBodyTypeMismatch"] if i == 1
      end
    end
    result = Portable.measure({ "app/probe.rb" => (code << "end").join("\n") }, sig + (rbs << "end").join("\n"))
    actual = result.fetch(:diagnostics).map { _1.values_at(:line, :id) }.sort
    raise "Unexpected flow diagnostics: #{[actual, errors]}" unless actual == errors
    errors.size
  end

  def self.writes(report, sig)
    code = ["class WriteProbe"]
    rbs = ["class WriteProbe"]
    errors = []
    # The predicate contract (contracts/shapes/predicates) notes its rows,
    # an empty list where it typed no method.
    (report.dig(:contracts, :predicates, :rows) || []).each do |row|
      name = "check_#{code.size}"
      rbs << "  def #{name}: (::#{row[:owner]}, ::#{row[:parameter]}) -> #{row[:result]}"
      code << "  def #{name}(x, arg) = x.#{row[:name]}(arg)"
      rbs << "  def #{name}_bad: (::#{row[:owner]}) -> void"
      code << "  def #{name}_bad(x) = x.#{row[:name]}(nil)"
      errors << [code.size, "Ruby::ArgumentTypeMismatch"]
    end
    report.fetch(:updates).fetch(:signatures).each do |row|
      name = "check_#{code.size}"
      args = row[:args].map { _1.split(": ", 2).last }
      formals = ["x"] + args.each_index.map { "a#{_1}" }
      keywords = row[:keys].each_with_index.map { |k, i| "#{k}: a#{i}" }
      [row[:status], row[:status].delete_suffix("?")].each_with_index do |result, i|
        rbs << "  def #{name}_#{i}: (::#{row[:owner]}, #{args.join(', ')}) -> #{result}"
        code << "  def #{name}_#{i}(#{formals.join(', ')}) = x.#{row[:name]}(#{keywords.join(', ')})"
      end
      errors << [code.size, "Ruby::MethodBodyTypeMismatch"]
    end
    result = Portable.measure({ "app/probe.rb" => (code << "end").join("\n") }, sig + (rbs << "end").join("\n"))
    actual = result.fetch(:diagnostics).map { _1.values_at(:line, :id) }.sort
    raise "Write diagnostics: #{(actual - errors).take(5)}, missing #{(errors - actual).take(5)}" unless actual == errors
    errors.size
  end

  def self.effects(report, sig)
    code = ["class EffectProbe"]
    rbs = ["class EffectProbe"]
    errors = []
    report[:effects][:rows].select { _1[:emitted] }.each do |fact|
      types = fact[:arity].zero? ? [] : fact[:witnesses].first[:args]
      params = types.each_index.map { "a#{_1}" }
      [fact[:result], "::String"].each do |result|
        name = "effect_#{code.size}"
        rbs << "  def #{name}: (#{(["::#{fact[:owner]}"] + types).join(', ')}) -> #{result}"
        code << "  def #{name}(#{(['x'] + params).join(', ')}) = x.#{fact[:name]}(#{params.join(', ')})"
      end
      errors << [code.size, "Ruby::MethodBodyTypeMismatch"]
    end
    return 0 if errors.empty?
    result = Portable.measure({ "app/probe.rb" => (code << "end").join("\n") }, sig + (rbs << "end").join("\n"))
    actual = result[:diagnostics].map { _1.values_at(:line, :id) }.sort
    raise "Effect diagnostics: #{actual - errors}, missing #{errors - actual}" unless actual == errors
    errors.size
  end

  def self.readers(report, sig)
    code = ["class StaticProbe"]
    rbs = ["class StaticProbe"]
    errors = []
    report.fetch(:models).each do |row|
      (row.fetch(:columns) + row.fetch(:associations)).each do |reader|
        next unless reader[:type]
        name = "check_#{code.size}"
        rbs << "  def #{name}: (::#{row[:owner]}) -> #{reader[:type]}"
        code << "  def #{name}(x) = x.#{reader[:name]}"
        rbs << "  def #{name}_bad: (::#{row[:owner]}) -> void"
        code << "  def #{name}_bad(x) = x.#{reader[:name]}__typo"
        errors << [code.size, "Ruby::NoMethod"]
      end
    end
    code << "end"
    rbs << "end"
    result = Portable.measure({ "app/probe.rb" => code.join("\n") }, sig + rbs.join("\n"))
    actual = result.fetch(:diagnostics).map { _1.values_at(:line, :id) }.sort
    raise "Unexpected reader diagnostics: #{(actual - errors).take(5)}" unless actual == errors
    errors.size
  end
end
