# frozen_string_literal: true

# Ask Steep to check each reader in the same environment and reject a mutated call.
require "digest"
require "json"
require "tmpdir"
require_relative "tuple_returns"
require_relative "record_returns"
require_relative "../../lib/sigfactory/scarp_project"

directory = ARGV.fetch(0)
signature = File.read(File.join(directory, "readers.rbs"))
report = JSON.parse(File.read(File.join(directory, "evidence.json")))
abort "Stale signatures" unless Digest::SHA256.hexdigest(signature) == report.fetch("rbs_sha256")

declarations = ["class ReaderCalls"]
calls = ["class ReaderCalls"]
expected = []
report.fetch("emitted").each_with_index do |method, index|
  _, _, owner, singleton, name = method.fetch("key")
  receiver = singleton ? "::#{owner}" : "value"
  arg = singleton ? "" : "::#{owner}"
  param = singleton ? "" : "value"
  evidence = method.fetch("evidence")
  if evidence["indexed"]
    count = evidence.fetch("formals").size
    inputs = Array.new(count, ":ignored")
    slot = evidence.fetch("indexed").fetch("slot")
    inputs[slot] = "items"
    args = [arg, "Array[A]"].reject(&:empty?).join(", ")
    params = [param, "items"].reject(&:empty?).join(", ")
    invocation = "#{receiver}.#{name}(#{inputs.join(', ')})"
    result = method.fetch("type")
    declarations << "  def indexed_#{index}: [A] (#{args}) -> #{result}"
    calls << "  def indexed_#{index}(#{params}) = #{invocation}"
    required = result.delete("?")
    declarations << "  def wrong_indexed_#{index}: [A] (#{args}) -> #{required}"
    calls << "  def wrong_indexed_#{index}(#{params}) = #{invocation}"
    expected << ["probe.rb", calls.size, "Ruby::MethodBodyTypeMismatch"]
    next
  end
  if evidence["tuple"] || evidence["record"]
    count = evidence.fetch("formals", []).size
    shape_signature = if evidence["record"]
                        fields = evidence.fetch("record").transform_values { _1.transform_keys(&:to_sym) }
                        RecordReturns.function(fields, count)
                      else
                        items = evidence.fetch("tuple").map { _1.transform_keys(&:to_sym) }
                        TupleReturns.function(items, count)
                      end
    if !singleton
    shape_signature = shape_signature.sub(/\(/, "(#{arg}#{count.positive? ? ', ' : ''}")
    end
    params = (0...count).map { "x#{_1}" }
    variables = [param, *params].reject(&:empty?).join(", ")
    inputs = params.join(", ")
    declarations << "  def shape_#{index}: #{shape_signature}"
    calls << "  def shape_#{index}(#{variables}) = #{receiver}.#{name}(#{inputs})"
    declarations << "  def wrong_shape_#{index}: (#{arg}) -> String"
    calls << "  def wrong_shape_#{index}(#{param}) = #{receiver}.#{name}(#{Array.new(count, '42').join(', ')})"
    expected << ["probe.rb", calls.size, "Ruby::MethodBodyTypeMismatch"]
    next
  end
  if evidence.key?("projection")
    inputs = Array.new(evidence.fetch("formals").size, ":other")
    inputs[evidence.fetch("projection")] = "argument"
    variables = [param, "argument"].reject(&:empty?).join(", ")
    types = [arg, "A"].reject(&:empty?).join(", ")
    declarations << "  def preserve_#{index}: [A] (#{types}) -> A"
    calls << "  def preserve_#{index}(#{variables}) = #{receiver}.#{name}(#{inputs.join(', ')})"
    [["42", "::Integer", "::String"], ['"word"', "::String", "::Integer"]].each_with_index do |(literal, valid, wrong), i|
      inputs[evidence.fetch("projection")] = literal
      expr = "#{receiver}.#{name}(#{inputs.join(', ')})"
      declarations << "  def result_#{index}_#{i}: (#{arg}) -> #{valid}"
      calls << "  def result_#{index}_#{i}(#{param}) = #{expr}"
      declarations << "  def wrong_#{index}_#{i}: (#{arg}) -> #{wrong}"
      calls << "  def wrong_#{index}_#{i}(#{param}) = #{expr}"
      expected << ["probe.rb", calls.size, "Ruby::MethodBodyTypeMismatch"]
    end
    declarations << "  def extra_#{index}: (#{arg}) -> void"
    calls << "  def extra_#{index}(#{param}) = #{receiver}.#{name}(#{inputs.join(', ')}, 1)"
    expected << ["probe.rb", calls.size, "Ruby::UnexpectedPositionalArgument"]
    declarations << "  def missing_#{index}: (#{arg}) -> void"
    calls << "  def missing_#{index}(#{param}) = #{receiver}.#{name}()"
    expected << ["probe.rb", calls.size, "Ruby::InsufficientPositionalArguments"]
    next
  end
  arity = evidence.fetch("formals", []).size
  minimum = arity - evidence.fetch("optional_defaults", {}).size
  inputs = Array.new(arity, ":example")
  keywords = evidence.fetch("keywords", {})
  notes = keywords.keys.map { "#{_1}: :example" }
  required_notes = keywords.filter_map { |key, info| "#{key}: :example" if info.fetch("kind") == "keyreq" }
  invoke = ->(args, keys) { "#{receiver}.#{name}(#{(args + keys).join(', ')})" }
  expression = invoke.call(inputs, notes)
  result = if evidence["receiver"]
             singleton ? "singleton(::#{owner})" : arg
           else
             method.fetch("type")
           end
  result = "(#{result})" if result.include?(" | ")
  declarations << "  def check_#{index}: (#{arg}) -> #{result}"
  calls << "  def check_#{index}(#{param}) = #{expression}"
  declarations << "  def extra_#{index}: (#{arg}) -> void"
  calls << "  def extra_#{index}(#{param}) = #{invoke.call(inputs + ['1'], notes)}"
  expected << ["probe.rb", calls.size, "Ruby::UnexpectedPositionalArgument"]
  if minimum < arity || required_notes.size < notes.size
    declarations << "  def omit_#{index}: (#{arg}) -> #{result}"
    calls << "  def omit_#{index}(#{param}) = #{invoke.call(inputs.take(minimum), required_notes)}"
  end
  if minimum.positive?
    declarations << "  def missing_#{index}: (#{arg}) -> void"
    calls << "  def missing_#{index}(#{param}) = #{invoke.call(inputs.take(minimum - 1), required_notes)}"
    expected << ["probe.rb", calls.size, "Ruby::InsufficientPositionalArguments"]
  end
  unless keywords.empty?
    key = "__sigfactory_unknown"
    key += "_" while keywords.key?(key)
    declarations << "  def unknown_key_#{index}: (#{arg}) -> void"
    calls << "  def unknown_key_#{index}(#{param}) = #{invoke.call(inputs, notes + ["#{key}: :unexpected"])}"
    expected << ["probe.rb", calls.size, "Ruby::UnexpectedKeywordArgument"]
  end
  unless required_notes.empty?
    declarations << "  def missing_key_#{index}: (#{arg}) -> void"
    calls << "  def missing_key_#{index}(#{param}) = #{invoke.call(inputs, required_notes.drop(1))}"
    expected << ["probe.rb", calls.size, "Ruby::InsufficientKeywordArguments"]
  end
  declarations << "  def invalid_#{index}: (#{arg}) -> ::Array[::String]"
  calls << "  def invalid_#{index}(#{param}) = #{expression}"
  expected << ["probe.rb", calls.size, "Ruby::MethodBodyTypeMismatch"]
end
native_count = 0
native_path = File.join(directory, "native_sqlite.rbs")
if File.file?(native_path)
  native = File.read(native_path)
  signature += "\n" + native
  RBS::Parser.parse_signature(native).last.each do |declaration|
    declaration.members.each do |method|
      native_count += 1
      singleton = method.kind == :singleton
      receiver = singleton ? declaration.name.to_s : "value"
      function = method.overloads.first.method_type.type
      args = function.required_positionals.each_index.map { "arg#{_1}" }
      parameters = (singleton ? args : [receiver, *args]).join(", ")
      arguments = (singleton ? [] : [declaration.name.to_s]) + function.required_positionals.map { _1.type.to_s }
      argument_types = arguments.join(", ")
      result = function.return_type.to_s
      result = declaration.name.to_s if result == "self"
      invocation = "#{receiver}.#{method.name}(#{args.join(', ')})"
      declarations << "  def native_#{native_count}: (#{argument_types}) -> #{result}"
      calls << "  def native_#{native_count}(#{parameters}) = #{invocation}"
      declarations << "  def wrong_native_#{native_count}: (#{argument_types}) -> ::String"
      calls << "  def wrong_native_#{native_count}(#{parameters}) = #{invocation}"
      expected << ["probe.rb", calls.size, "Ruby::MethodBodyTypeMismatch"]
      if method.name == :bind_param && args.size == 2
        declarations << "  def wrong_native_binding: (#{declaration.name}) -> void"
        calls << "  def wrong_native_binding(value) = value.bind_param(:item, false)"
        expected << ["probe.rb", calls.size, "Ruby::ArgumentTypeMismatch"]
      end
    end
  end
end
prepare_path = File.join(directory, "sqlite_prepare.rbs")
if File.file?(prepare_path) && !File.zero?(prepare_path)
  signature += "\n" + File.read(prepare_path)
  declarations << "  def prepared: (::SQLite3::Database) -> ::SQLite3::Statement"
  calls << '  def prepared(db) = db.prepare("SELECT 1")'
  declarations << "  def prepare_block: (::SQLite3::Database) -> ::Integer"
  calls << '  def prepare_block(db) = db.prepare("SELECT 1") { |stmt| stmt.column_count }'
  declarations << "  def wrong_prepare_result: (::SQLite3::Database) -> ::String"
  calls << '  def wrong_prepare_result(db) = db.prepare("SELECT 1") { |stmt| stmt.column_count }'
  expected << ["probe.rb", calls.size, "Ruby::BlockBodyTypeMismatch"]
  declarations << "  def wrong_prepare_input: (::SQLite3::Database) -> void"
  calls << "  def wrong_prepare_input(db) = db.prepare(42)"
  expected << ["probe.rb", calls.size, "Ruby::ArgumentTypeMismatch"]
  native_count += 2
end
cursor_path = File.join(directory, "sqlite_cursor.rbs")
if File.file?(cursor_path) && !File.zero?(cursor_path)
  signature += "\n" + File.read(cursor_path)
  cell = "(::Integer | ::Float | ::String | nil)"
  array = "::Array[#{cell}]"
  hash = "::Hash[::String?, #{cell}]"
  declarations << "  def build_cursor: (::SQLite3::Database, ::SQLite3::Statement) -> ::SQLite3::ResultSet"
  calls << "  def build_cursor(db, stmt) = db.build_result_set(stmt)"
  declarations << "  def cursor_row: (::SQLite3::ResultSet) -> (#{array} | #{hash} | nil)"
  calls << "  def cursor_row(cursor) = cursor.next"
  declarations << "  def hash_cursor_row: (::SQLite3::HashResultSet) -> #{hash}?"
  calls << "  def hash_cursor_row(cursor) = cursor.next"
  declarations << "  def incorrectly_array_only: (::SQLite3::ResultSet) -> #{array}?"
  calls << "  def incorrectly_array_only(cursor) = cursor.next"
  expected << ["probe.rb", calls.size, "Ruby::MethodBodyTypeMismatch"]
  declarations << "  def invalid_cursor_input: (::SQLite3::Database) -> void"
  calls << '  def invalid_cursor_input(db) = db.build_result_set("SELECT 1")'
  expected << ["probe.rb", calls.size, "Ruby::ArgumentTypeMismatch"]
  native_count += 3
end
prism_path = File.join(directory, "native_prism.rbs")
if File.file?(prism_path) && !File.zero?(prism_path)
  signature += "\n" + File.read(prism_path)
  declarations << "  def prism_tree: (::String) -> ::Prism::ProgramNode"
  calls << '  def prism_tree(source) = ::Prism.parse(source, filepath: "input.rb", line: 7).value'
  declarations << "  def prism_status: (::String) -> bool"
  calls << "  def prism_status(source) = ::Prism.parse(source).success? && !::Prism.parse_failure?(source)"
  declarations << "  def prism_wrong_input: () -> void"
  calls << "  def prism_wrong_input = ::Prism.parse(42)"
  expected << ["probe.rb", calls.size, "Ruby::ArgumentTypeMismatch"]
  declarations << "  def prism_wrong_line: (::String) -> void"
  calls << "  def prism_wrong_line(source) = ::Prism.parse_success?(source, line: false)"
  expected << ["probe.rb", calls.size, "Ruby::ArgumentTypeMismatch"]
  declarations << "  def prism_wrong_tree: (::String) -> ::Integer"
  calls << "  def prism_wrong_tree(source) = ::Prism.parse(source).value"
  expected << ["probe.rb", calls.size, "Ruby::MethodBodyTypeMismatch"]
  native_count += 2
end
prism_nodes_path = File.join(directory, "prism_nodes.rbs")
if File.file?(prism_nodes_path) && !File.zero?(prism_nodes_path)
  signature += "\n" + File.read(prism_nodes_path)
  declarations << "  def prism_statements: (::String) -> ::Prism::Node?"
  calls << "  def prism_statements(source) = ::Prism.parse(source).value.statements"
  declarations << "  def prism_call_name: (::Prism::CallNode) -> ::Symbol"
  calls << "  def prism_call_name(node) = node.name"
  declarations << "  def prism_wrong_statements: (::String) -> ::Integer"
  calls << "  def prism_wrong_statements(source) = ::Prism.parse(source).value.statements"
  expected << ["probe.rb", calls.size, "Ruby::MethodBodyTypeMismatch"]
  declarations << "  def prism_wrong_receiver: (::Prism::CallNode) -> ::Prism::Node"
  calls << "  def prism_wrong_receiver(node) = node.receiver"
  expected << ["probe.rb", calls.size, "Ruby::MethodBodyTypeMismatch"]
  native_count += 2
end
declarations << "end"
calls << "end"
if report.fetch("emitted").any? { _1.fetch("key").last(3) == ["Rack", true, "release"] }
  calls << "Rack.release.even?"
  expected << ["probe.rb", calls.size, "Ruby::NoMethod"]
  calls << "Rack.releaze"
  expected << ["probe.rb", calls.size, "Ruby::NoMethod"]
end

Dir.mktmpdir do |root|
  Dir.mkdir("#{root}/sig")
  File.write("#{root}/Steepfile", <<~STEEP)
    target :probe do
      disable_collection
      signature "sig"
      check "probe.rb"
    end
  STEEP
  File.write("#{root}/sig/generated.rbs", signature)
  File.write("#{root}/sig/callers.rbs", declarations.join("\n"))
  File.write("#{root}/probe.rb", calls.join("\n"))
  project = Sigfactory::Project.open(root)
  raise unless project.checked_files == ["probe.rb"]

  results = project.diagnostics(untyped: true).map do |diagnostic, _|
    key = [diagnostic.path, diagnostic.line, diagnostic.id]
    warn diagnostic.to_s unless expected.include?(key)
    key
  end
  unless results.sort == expected.sort
    abort "Unexpected #{(results - expected).size}, missing #{(expected - results).size}: #{(expected - results).first(5)}"
  end
  emitted = report.fetch("emitted")
  valid = emitted.size + 2 * emitted.count { _1.fetch("evidence").key?("projection") } +
          emitted.count do |entry|
            evidence = entry.fetch("evidence")
            evidence.key?("optional_defaults") || evidence.fetch("keywords", {}).values.any? { _1["kind"] == "key" }
          end
  puts "The type checker checked #{valid + native_count} positive cases and rejected #{expected.size} negative cases."
end
