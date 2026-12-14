# frozen_string_literal: true

require "digest"
require "json"
require_relative "dependency_sqlite_cursor"

# Contracts for a small subset of the bundled SQLite C implementation.
module DependencyNativeSQLite
  TYPES = { "integer" => "::Integer", "boolean" => "bool", "receiver" => "self",
    "row" => "::Array[(::Integer | ::Float | ::String | nil)]?" }.freeze
  DATABASE_ACCESS = ["sqlite3RubyPtr ctx;", "TypedData_Get_Struct(self, sqlite3Ruby, &database_type, ctx);"].freeze
  STATEMENT_ACCESS = ["sqlite3StmtRubyPtr ctx;", "TypedData_Get_Struct(self, sqlite3StmtRuby, &statement_type, ctx);"].freeze
  # The complete reviewed body covers the five sqlite3_column_type branches.
  STEP_BODY_SHA256 = "17e6ec026a928146e77e057dbecfa9ef71e6cd0a60748262d95d8d4bcf3ee76d"
  BIND_BODY_SHA256 = "33055640174a037a91d2caf79688390b605eeb81c2f6b449c1311f5bf599b9c5"
  PREPARE_PATH = "lib/sqlite3/database.rb"
  PREPARE_BODY = ["def prepare sql", "stmt = SQLite3::Statement.new(self, sql)", "return stmt unless block_given?",
    "begin", "yield stmt", "ensure", "stmt.close unless stmt.closed?", "end", "end"].freeze
  CONTRACTS = [
    ["sqlite3.c", "mSqlite3", "SQLite3", true, "libversion", "libversion", "integer",
      ["return INT2NUM(sqlite3_libversion_number());"]],
    ["sqlite3.c", "mSqlite3", "SQLite3", true, "threadsafe", "threadsafe_p", "integer",
      ["return INT2NUM(sqlite3_threadsafe());"]],
    ["sqlite3.c", "mSqlite3", "SQLite3", true, "sqlcipher?", "using_sqlcipher", "boolean",
      ["#ifdef USING_SQLCIPHER", "return Qtrue;", "#else", "return Qfalse;", "#endif"]],
    ["database.c", "cSqlite3Database", "SQLite3::Database", false, "closed?", "closed_p", "boolean",
      DATABASE_ACCESS + ["if (!ctx->db) { return Qtrue; }", "return Qfalse;"]],
    ["database.c", "cSqlite3Database", "SQLite3::Database", false, "last_insert_row_id", "last_insert_row_id", "integer",
      DATABASE_ACCESS + ["REQUIRE_OPEN_DB(ctx);", "return LL2NUM(sqlite3_last_insert_rowid(ctx->db));"]],
    ["database.c", "cSqlite3Database", "SQLite3::Database", false, "changes", "changes", "integer",
      DATABASE_ACCESS + ["REQUIRE_OPEN_DB(ctx);", "return INT2NUM(sqlite3_changes(ctx->db));"]],
    ["statement.c", "cSqlite3Statement", "SQLite3::Statement", false, "closed?", "closed_p", "boolean",
      STATEMENT_ACCESS + ["if (!ctx->st) { return Qtrue; }", "return Qfalse;"]],
    ["statement.c", "cSqlite3Statement", "SQLite3::Statement", false, "done?", "done_p", "boolean",
      STATEMENT_ACCESS + ["if (ctx->done_p) { return Qtrue; }", "return Qfalse;"]],
    ["statement.c", "cSqlite3Statement", "SQLite3::Statement", false, "column_count", "column_count", "integer",
      STATEMENT_ACCESS + ["REQUIRE_LIVE_DB(ctx);", "REQUIRE_OPEN_STMT(ctx);", "return INT2NUM(sqlite3_column_count(ctx->st));"]],
    ["statement.c", "cSqlite3Statement", "SQLite3::Statement", false, "bind_parameter_count", "bind_parameter_count", "integer",
      STATEMENT_ACCESS + ["REQUIRE_LIVE_DB(ctx);", "REQUIRE_OPEN_STMT(ctx);", "return INT2NUM(sqlite3_bind_parameter_count(ctx->st));"]],
    ["statement.c", "cSqlite3Statement", "SQLite3::Statement", false, "bind_param", "bind_param", "receiver", BIND_BODY_SHA256,
      ["(::Integer | ::String | ::Symbol)", "(::Integer | ::Float | ::String | nil)"]],
    ["statement.c", "cSqlite3Statement", "SQLite3::Statement", false, "reset!", "reset_bang", "receiver",
      STATEMENT_ACCESS + ["REQUIRE_LIVE_DB(ctx);", "REQUIRE_OPEN_STMT(ctx);", "sqlite3_reset(ctx->st);", "ctx->done_p = 0;", "return self;"]],
    ["statement.c", "cSqlite3Statement", "SQLite3::Statement", false, "clear_bindings!", "clear_bindings_bang", "receiver",
      STATEMENT_ACCESS + ["REQUIRE_LIVE_DB(ctx);", "REQUIRE_OPEN_STMT(ctx);", "sqlite3_clear_bindings(ctx->st);", "ctx->done_p = 0;", "return self;"]],
    ["statement.c", "cSqlite3Statement", "SQLite3::Statement", false, "step", "step", "row", STEP_BODY_SHA256]
  ].freeze

  def self.scan(archive)
    sources = {}
    binaries = {}
    Inventory.sources(archive) do |path, entry|
      if path.match?(%r{\Alib/sqlite3/\d+\.\d+/sqlite3_native\.(?:so|bundle)\z})
        binaries[path] = Digest::SHA256.hexdigest(entry.read)
      elsif path == PREPARE_PATH || DependencySQLiteCursor::SOURCES.key?(path) || CONTRACTS.any? { path == "ext/sqlite3/#{_1.first}" }
        sources[path] = entry.read
      end
    end
    methods = CONTRACTS.filter_map do |file, constant, owner, singleton, name, c_name, kind, expected_body, arguments|
      path = "ext/sqlite3/#{file}"
      source = sources[path] or next
      arguments ||= []
      arity = arguments.size
      registration = "rb_define_#{'singleton_' if singleton}method(#{constant}, \"#{name}\", #{c_name}, #{arity});"
      index = source.lines.index { _1.strip == registration }
      body = source[/^static VALUE\n#{c_name}\([^\n]+\n\{\n(.*?)^\}/m, 1]
      next unless index && body
      lines = body.lines.map(&:strip).reject(&:empty?)
      actual = expected_body.is_a?(Array) ? lines : Digest::SHA256.hexdigest(lines.join("\n"))
      next unless actual == expected_body
      { owner:, singleton:, name:, kind:, arity:, arguments:, path:, line: index + 1, sha256: Digest::SHA256.hexdigest(source) }
    end
    return if methods.empty? || binaries.empty?
    { methods:, binaries:, prepare: prepare_source(sources[PREPARE_PATH]), cursor: DependencySQLiteCursor.scan(sources) }
  end

  def self.prepare_source(source)
    return unless source
    parsed = Prism.parse(source)
    return unless parsed.success?
    modules = parsed.value.statements.body.grep(Prism::ModuleNode)
    sqlite = modules.find { _1.constant_path.slice == "SQLite3" }
    database = sqlite&.body&.body&.grep(Prism::ClassNode)&.find { _1.constant_path.slice == "Database" }
    definitions = database&.body&.body&.grep(Prism::DefNode)&.select { !_1.receiver && _1.name == :prepare }
    return unless definitions&.one?
    method = definitions.first
    return unless method.slice.lines.map(&:strip).reject(&:empty?) == PREPARE_BODY
    { path: PREPARE_PATH, line: method.location.start_line, sha256: Digest::SHA256.hexdigest(source) }
  end

  def self.observe(row)
    candidate = row["native_sqlite"]
    return unless candidate
    root = Gem.loaded_specs.fetch("sqlite3").full_gem_path + "/"
    loaded = $LOADED_FEATURES.select { _1.start_with?(root) && candidate.fetch("binaries").key?(_1.delete_prefix(root)) }
    return { unresolved: "no unique archived SQLite binary loaded" } unless loaded.one?
    binary = loaded.first.delete_prefix(root)
    sha256 = Digest::SHA256.file(loaded.first).hexdigest
    return { unresolved: "loaded SQLite binary differs from archive" } unless sha256 == candidate.fetch("binaries").fetch(binary)
    owners = { "SQLite3" => SQLite3, "SQLite3::Database" => SQLite3::Database, "SQLite3::Statement" => SQLite3::Statement }
    result = conformance(candidate.fetch("methods"), owners).merge(binary:, sha256:)
    result[:prepare] = observe_prepare(root, candidate.fetch("prepare")) if candidate["prepare"]
    if candidate["cursor"] && candidate.fetch("methods").any? { _1.fetch("kind") == "row" }
      result[:cursor] = DependencySQLiteCursor.observe(root, candidate.fetch("cursor"))
    end
    result
  end

  def self.observe_prepare(root, evidence)
    method = SQLite3::Database.public_instance_method(:prepare)
    path = File.join(root, evidence.fetch("path"))
    unless method.owner == SQLite3::Database && method.source_location == [path, evidence.fetch("line")] &&
        method.parameters == [[:req, :sql]] && Digest::SHA256.file(path).hexdigest == evidence.fetch("sha256")
      return { unresolved: "SQLite prepare source differs from archive" }
    end
    db = SQLite3::Database.new(":memory:")
    statement = db.prepare("SELECT 1")
    no_block = statement.instance_of?(SQLite3::Statement) && !statement.closed? && statement.step == [1]
    statement.close
    yielded = nil
    value = Object.new
    returned = db.prepare("SELECT 2") { |prepared| yielded = prepared; value }
    failed = nil
    raised = begin
      db.prepare("SELECT 3") { |prepared| failed = prepared; raise "prepare probe" }
      false
    rescue RuntimeError => error
      error.message == "prepare probe" && failed.closed?
    end
    result = { no_block:, yielded_statement: yielded.instance_of?(SQLite3::Statement), returns_block_value: returned.equal?(value),
      closes_after_block: yielded.closed?, closes_after_exception: raised }
    raise "Unexpected SQLite prepare behavior" unless result.values.all?
    result
  ensure
    statement.close if statement && !statement.closed?
    db.close if db && !db.closed?
  end

  def self.conformance(methods, owners)
    db = SQLite3::Database.new(":memory:")
    rowid = 1 << 40
    db.execute("CREATE TABLE probe (id INTEGER PRIMARY KEY)")
    db.execute("INSERT INTO probe VALUES (?)", [rowid])
    stmt = db.prepare("SELECT ?1, 1.25, 'text', x'0061', NULL")
    binding_stmt = db.prepare("SELECT :item")
    stmt.bind_param(1, 42)
    values = methods.map do |row|
      owner = owners.fetch(row.fetch("owner"))
      receiver = row.fetch("singleton") ? owner : (owner == SQLite3::Database ? db : stmt)
      receiver = binding_stmt if row.fetch("kind") == "receiver"
      method = receiver.public_method(row.fetch("name"))
      expected_owner = row.fetch("singleton") ? owner.singleton_class : owner
      arity = row.fetch("arity")
      unless method.owner == expected_owner && method.source_location.nil? && method.parameters == Array.new(arity) { [:req] }
        raise "Different SQLite native implementation #{row.fetch('name')}"
      end
      args = row.fetch("name") == "bind_param" ? [1, 42] : []
      begin
        method.call(*args, :unexpected)
        raise "SQLite native method accepted an extra argument"
      rescue ArgumentError
        value = method.call(*args)
      end
      row.fetch("kind") == "receiver" && value.equal?(receiver) ? "self" : value
    end
    step_index = methods.index { _1.fetch("kind") == "row" }
    first_row = step_index ? values.fetch(step_index) : stmt.step
    exhausted = stmt.step
    raise "Unexpected SQLite result" unless first_row == [42, 1.25, "text", "\x00a".b, nil] && exhausted.nil? && stmt.done?
    expected = { "closed?" => false, "done?" => false, "changes" => 1, "last_insert_row_id" => rowid,
      "column_count" => 5, "bind_parameter_count" => 1 }
    methods.zip(values).each do |row, value|
      name = row.fetch("name")
      raise "Unexpected SQLite native return for #{name}" unless kind?(row.fetch("kind"), value) && expected.fetch(name, value) == value
    end
    binding = verify_bindings(binding_stmt) if %w[bind_param reset! clear_bindings!].all? { |name| methods.any? { _1.fetch("name") == name } }
    stmt.close
    binding_stmt.close
    db.close
    raise "Unexpected closed SQLite objects" unless stmt.closed? && db.closed?
    { values:, exhausted:, binding: }
  ensure
    stmt.close if stmt && !stmt.closed?
    binding_stmt.close if binding_stmt && !binding_stmt.closed?
    db.close if db && !db.closed?
  end

  def self.verify_bindings(statement)
    values = [[1, 42], ["item", 1.25], [:item, "text"], [":item", "\x00a".b], [:item, nil], [:item, 1 << 40]]
    values.each do |key, input|
      unless statement.reset!.equal?(statement) && statement.bind_param(key, input).equal?(statement) && statement.step == [input]
        raise "Unexpected bound SQLite value"
      end
    end
    statement.reset!
    invalid_value = begin
      statement.bind_param(:item, false)
      false
    rescue RuntimeError => error
      error.message.include?("can't prepare FalseClass")
    end
    unknown_key = begin
      statement.bind_param(:absent, 42)
      false
    rescue SQLite3::Exception => error
      error.message.include?("no such bind parameter")
    end
    statement.bind_param(:item, 42)
    cleared = statement.clear_bindings!.equal?(statement) && statement.step == [nil]
    raise "Unexpected SQLite binding lifecycle" unless invalid_value && unknown_key && cleared
    { round_trips: values.size, invalid_value:, unknown_key:, cleared: }
  end

  def self.kind?(kind, value)
    case kind
    when "integer" then value.is_a?(Integer)
    when "boolean" then value == true || value == false
    when "receiver" then value == "self"
    when "row" then value.is_a?(Array) && value.all? { [Integer, Float, String, NilClass].include?(_1.class) }
    end
  end

  def self.render(selected, boot)
    outcome = boot["native_sqlite"]
    return "" unless outcome && !outcome["unresolved"]
    plan = selected.fetch("gems").find { _1.fetch("name") == "sqlite3" }.fetch("native_sqlite")
    raise "Changed SQLite binary evidence" unless plan.fetch("binaries").fetch(outcome.fetch("binary")) == outcome.fetch("sha256")
    methods = plan.fetch("methods")
    values = outcome.fetch("values")
    raise "Changed SQLite native return evidence" unless methods.size == values.size && methods.zip(values).all? { kind?(_1.fetch("kind"), _2) }
    if %w[bind_param reset! clear_bindings!].all? { |name| methods.any? { _1.fetch("name") == name } }
      expected = { "round_trips" => 6, "invalid_value" => true, "unknown_key" => true, "cleared" => true }
      raise "Changed SQLite binding evidence" unless outcome.fetch("binding") == expected
    end
    if methods.any? { _1.fetch("kind") == "row" } && !outcome.fetch("exhausted").nil?
      raise "Changed SQLite end-of-rows result"
    end
    signature = methods.group_by { _1.fetch("owner") }.map do |owner, rows|
      kind = owner == "SQLite3" ? "module" : "class"
      lines = rows.map do |row|
        receiver = row.fetch("singleton") ? "self." : ""
        type = TYPES.fetch(row.fetch("kind"))
        "  def #{receiver}#{row.fetch('name')}: (#{row.fetch('arguments', []).join(', ')}) -> #{type}\n"
      end
      "#{kind} ::#{owner}\n#{lines.join}end\n"
    end.join
    signature
  end

  def self.read(directory, selected, boot)
    expected = render(selected, boot)
    file = File.binread(File.join(directory, "sig/native_sqlite.rbs"))
    raise "Changed SQLite native signatures" unless file == expected
    file
  end

  def self.render_prepare(selected, boot)
    observed = boot.dig("native_sqlite", "prepare")
    return "" unless observed && !observed["unresolved"]
    plan = selected.fetch("gems").find { _1.fetch("name") == "sqlite3" }.fetch("native_sqlite")
    expected = %w[no_block yielded_statement returns_block_value closes_after_block closes_after_exception].to_h { [_1, true] }
    raise "Changed SQLite prepare evidence" unless plan["prepare"] && observed == expected
    <<~RBS
      class ::SQLite3::Database
        def prepare: (::String) -> ::SQLite3::Statement
                   | [A] (::String) { (::SQLite3::Statement) -> A } -> A
      end
    RBS
  end

  def self.read_prepare(directory, selected, boot)
    expected = render_prepare(selected, boot)
    path = File.join(directory, "sig/sqlite_prepare.rbs")
    text = File.file?(path) ? File.binread(path) : ""
    raise "Changed SQLite prepare signatures" unless text == expected
    text
  end
end

if $PROGRAM_NAME == __FILE__
  output = ARGV.fetch(0)
  selected = JSON.parse(File.binread(File.join(output, "source.json")))
  boot = JSON.parse(File.binread(File.join(output, "runtime.json")))
  text = DependencyNativeSQLite.render(selected, boot)
  File.write(File.join(output, "sig/native_sqlite.rbs"), text)
  File.write(File.join(output, "sig/sqlite_prepare.rbs"), DependencyNativeSQLite.render_prepare(selected, boot))
  File.write(File.join(output, "sig/sqlite_cursor.rbs"), DependencySQLiteCursor.render(selected, boot))
end
