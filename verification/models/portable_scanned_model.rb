# frozen_string_literal: true

require "prism"
require "rbs"
require_relative "portable_schema"

# One model as the scan read it (portable_schema.rb). Each column and each
# association of the model is a reader, which the scan typed or left with
# the reason. A stage that runs before the render types a reader that the
# scan left, and the render writes every reader that has a type.
#
# A stage that is a contract of a folder does so in the words of this file
# (`page.models` gives one of these a model, at a place before the
# render). The scan's row stays the one record of the model: the words
# change it, and the stages after the render read it as before. What a
# contract said of a reader cannot be taken back, so the model counts what
# was said (`entries`), as a sheet of the model queries does.
#
# Boundary: this file knows the scan's rows and the model's class body. It
# knows no library code, no conformance, and no signature text.
class PortableScannedModel
  # What the scan itself says of a reader. A contract gives a type and
  # the facts that hold with it, and none of these.
  SCANNED = %i[name kind line type reason].freeze

  # The models of one scan, each with the others in reach: an association
  # is read against every model and every table.
  def self.all(rows, files, schema)
    tables = PortableSchema.tables(schema)
    rows.map { new(_1, rows, files, tables) }
  end

  attr_reader :row

  # How many readers got a type or another reason here so far.
  attr_reader :entries

  def initialize(row, rows, files, tables)
    @row = row
    @rows = rows
    @files = files
    @tables = tables
    @entries = 0
  end

  def name = row.fetch(:owner)
  def path = row.fetch(:path)
  def line = row.fetch(:line)
  def table = row.fetch(:table)
  def source = @files.fetch(path)

  # The model's class as it is written. The scan keeps a class that
  # opens at the top level of its file, so that is where it is found.
  def klass
    @klass ||= PortableSchema.parse(source).grep(Prism::ClassNode).find { _1.constant_path.slice == name && _1.location.start_line == line } or
      raise "#{path} holds no class #{name} at line #{line}"
  end

  def statements = klass.body&.body || []
  def calls = statements.grep(Prism::CallNode)
  def defs = statements.grep(Prism::DefNode)

  def columns = row.fetch(:columns).map { Reader.new(self, _1) }
  def associations = row.fetch(:associations).map { Reader.new(self, _1) }
  def column(name) = columns.find { _1.name == name }
  def association(name) = associations.find { _1.name == name }

  # What the scan reads from an association's call when the call may hold
  # what the scan refuses by itself, such as a module to extend the
  # collection with. The answer has a type, or the reason it has none.
  def scanned(call, **allowed) = PortableSchema.edge(row, call, @rows, @tables, **allowed).except(:kind, :name, :line)

  def said = @entries += 1

  # One column or one association of a model: its name, the type the
  # render writes for it, or the reason it has none.
  class Reader
    def initialize(model, row)
      @model = model
      @row = row
    end

    def name = @row.fetch(:name)
    def kind = @row[:kind]
    def type = @row[:type]

    # Why the reader has no type, or nil when it has one.
    def left = @row[:reason]

    # A fact that the scan or a stage before this one holds with the
    # reader, such as the model an association leads to (`:target`).
    def [](fact) = @row[fact]

    # The call that declares an association, in the model's class body.
    def call
      @model.calls.find { _1.name == kind && !_1.receiver && _1.location.start_line == @row.fetch(:line) }
    end

    # What the scan reads from the association's call when the call may
    # hold more (PortableScannedModel#scanned).
    def allowing(**allowed) = @model.scanned(call, **allowed)

    # Says what the reader gives. The reader is one that the scan left;
    # for a reader that has a type, `in_place_of:` names that type, so two
    # stages that take the same reader do not pass for one. The facts hold
    # with the type, and the stages after this one read them by name.
    def gives(type, in_place_of: nil, **facts)
      RBS::Parser.parse_type(type) or raise ArgumentError, "#{self}: #{type.inspect} is no type"
      raise ArgumentError, "#{self} has the type #{self.type}, not #{in_place_of || 'none'}" unless self.type == in_place_of
      taken = facts.keys & SCANNED
      raise ArgumentError, "#{self}: #{taken.join(', ')} is the scan's to say" unless taken.empty?
      @row.merge!(facts, type:, reason: nil)
      @model.said
    end

    # Gives another reason for a reader that stays without a type: the
    # stage read more of it than the scan, and cannot type it either.
    def stays_left(reason)
      raise ArgumentError, "#{self} has the type #{type}" if type
      @row[:reason] = reason
      @model.said
    end

    def to_s = "#{@model.name}##{name}"
  end
end
