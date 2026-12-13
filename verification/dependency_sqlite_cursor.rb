# frozen_string_literal: true

require "digest"

# The locked Ruby row adapters call the verified native step operation.
module DependencySQLiteCursor
  SOURCES = {
    "ext/sqlite3/statement.c" => "16a9941908204d0d804c3233ce2eb9ceac0dd0abce0bd7bf3f5b7e5efc6077d6",
    "lib/sqlite3/database.rb" => "406ce6c033ddc700b28784061fb18561bf738fe78648d9b3f2bd9596a94ef464",
    "lib/sqlite3/resultset.rb" => "f97da82be374d8e3addfd0d243b4b77a2ef1310902ceffabcfc3d87934a23c81",
    "lib/sqlite3/statement.rb" => "ac4a47847a2b4156263acdbebd039b97d718bea41a505af4c4c63c6e71603bf9"
  }.freeze
  METHODS = [
    ["SQLite3::Database", :build_result_set, :build_result_set, "lib/sqlite3/database.rb", 780],
    ["SQLite3::ResultSet", :initialize, :initialize, "lib/sqlite3/resultset.rb", 14],
    ["SQLite3::ResultSet", :next, :next, "lib/sqlite3/resultset.rb", 46],
    ["SQLite3::ResultSet", :next_hash, :next_hash, "lib/sqlite3/resultset.rb", 95],
    ["SQLite3::HashResultSet", :next, :next_hash, "lib/sqlite3/resultset.rb", 95],
    ["SQLite3::Statement", :columns, :columns, "lib/sqlite3/statement.rb", 152],
    ["SQLite3::Statement", :get_metadata, :get_metadata, "lib/sqlite3/statement.rb", 216]
  ].freeze
  FLAGS = %w[array_mode hash_mode array_eof hash_eof hash_reader].freeze

  def self.scan(sources)
    actual = sources.slice(*SOURCES.keys).transform_values { Digest::SHA256.hexdigest(_1) }
    actual if actual == SOURCES
  end

  def self.observe(root, sources)
    ruby_files = sources.select { |path, _| path.end_with?(".rb") }
    valid = ruby_files.all? do |relative, digest|
      installed = File.join(root, relative)
      File.file?(installed) && Digest::SHA256.file(installed).hexdigest == digest
    end
    return { unresolved: "SQLite cursor source differs from archive" } unless valid
    owners = [SQLite3::Database, SQLite3::ResultSet, SQLite3::HashResultSet, SQLite3::Statement].to_h { [_1.name, _1] }
    dispatch_matches = METHODS.all? do |type, name, original, path, line|
      owner = owners.fetch(type)
      method = owner.instance_method(name)
      method.owner == owner && method.original_name == original && method.source_location == [File.join(root, path), line]
    end
    column = SQLite3::Statement.instance_method(:column_name)
    return { unresolved: "SQLite cursor dispatch differs from archive" } unless dispatch_matches &&
      SQLite3::HashResultSet.superclass == SQLite3::ResultSet && column.owner == SQLite3::Statement && column.source_location.nil? && column.arity == 1
    plain = SQLite3::Database.new(":memory:")
    hashed = SQLite3::Database.new(":memory:", results_as_hash: true)
    sql = "SELECT 42 AS number, NULL AS absent"
    array_mode, array_eof, hash_reader = plain.prepare(sql) do |statement|
      cursor = plain.build_result_set(statement)
      array = cursor.instance_of?(SQLite3::ResultSet) && cursor.next == [42, nil]
      eof = cursor.next.nil?
      statement.reset!
      [array, eof, cursor.next_hash == { "number" => 42, "absent" => nil }]
    end
    hash_mode, hash_eof = hashed.prepare(sql) do |statement|
      cursor = hashed.build_result_set(statement)
      [cursor.instance_of?(SQLite3::HashResultSet) && cursor.next == { "number" => 42, "absent" => nil }, cursor.next.nil?]
    end
    observation = { array_mode:, hash_mode:, array_eof:, hash_eof:, hash_reader: }
    raise "Unexpected SQLite cursor behavior" unless observation.values.all?
    observation
  ensure
    plain.close if plain && !plain.closed?
    hashed.close if hashed && !hashed.closed?
  end

  def self.render(selected, boot)
    evidence = boot.dig("native_sqlite", "cursor")
    return "" unless evidence && !evidence["unresolved"]
    sqlite = selected.fetch("gems").find { _1.fetch("name") == "sqlite3" }.fetch("native_sqlite")
    unless sqlite["cursor"] == SOURCES && evidence == FLAGS.to_h { [_1, true] }
      raise "Changed SQLite cursor evidence"
    end
    cell = "(::Integer | ::Float | ::String | nil)"
    array = "::Array[#{cell}]"
    hash = "::Hash[::String?, #{cell}]"
    <<~RBS
      class ::SQLite3::Database
        def build_result_set: (::SQLite3::Statement) -> ::SQLite3::ResultSet
      end
      class ::SQLite3::ResultSet
        private def initialize: (::SQLite3::Database, ::SQLite3::Statement) -> void
        def next: () -> (#{array} | #{hash} | nil)
        def next_hash: () -> #{hash}?
      end
      class ::SQLite3::HashResultSet < ::SQLite3::ResultSet
        def next: () -> #{hash}?
      end
    RBS
  end

  def self.read(directory, selected, boot)
    expected = render(selected, boot)
    path = File.join(directory, "sig/sqlite_cursor.rbs")
    text = File.file?(path) ? File.binread(path) : ""
    raise "Changed SQLite cursor signatures" unless text == expected
    text
  end
end
