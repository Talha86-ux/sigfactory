# frozen_string_literal: true

require "rbs"
require "stringio"

# What an RBS text declares, with the order of writing taken away.
#
# The pipeline holds a stage that moves to the same bytes, and that is
# too strict where several contracts add members to one class: the
# members are the same and their order is not. This reads a text into
# one entry per class, module, interface, constant, global, or alias,
# whatever number of times the text opens it, and gives the lines of each
# in one fixed order, so two texts that declare the same compare as equal.
#
# It keeps the three orders that change what a checker reads:
#
# - the overloads of one method, which RBS writes as one member;
# - the definitions of one method name, where a later one adds to an
#   earlier one with `| ...`;
# - the mixins of one class or module, which decide where a method is
#   looked up.
#
# A bare `private` or `public` line counts for the members after it, so
# each such member carries the word and the line itself goes.
#
# It reads the text alone. It does not resolve a name, and it does not say
# that two texts check the same: the checker's diagnostics on an
# application say that. The lines it gives are for comparing, and are not
# a signature file (a class that the text opens twice is one entry here).
#
#   ruby verification/signatures/declared.rb FILE         the entries of one text
#   ruby verification/signatures/declared.rb OLD NEW      what the two declare unlike, exit 1 when anything
module Declared
  MIXINS = [RBS::AST::Members::Include, RBS::AST::Members::Extend, RBS::AST::Members::Prepend].freeze
  SCOPES = [RBS::AST::Members::Public, RBS::AST::Members::Private].freeze
  NESTS = [RBS::AST::Declarations::Class, RBS::AST::Declarations::Module, RBS::AST::Declarations::Interface].freeze
  WORDS = { RBS::AST::Declarations::Class => "class", RBS::AST::Declarations::Module => "module",
    RBS::AST::Declarations::Interface => "interface" }.freeze

  # Each entry of the text by its heading, such as "class ::Order": the
  # lines of its head (type parameters, superclass, self types), then its
  # mixins as written, then every other member by name.
  def self.in(text)
    entries = Hash.new { |hash, heading| hash[heading] = { head: [], mixins: [], members: [] } }
    RBS::Parser.parse_signature(text).last.each { read(_1, nil, entries) }
    entries.sort.to_h do |heading, entry|
      members = entry.fetch(:members).each_with_index.sort_by { |(key, _), index| [key, index] }.map { _1.first.last }
      [heading, entry.fetch(:head).uniq + entry.fetch(:mixins) + members]
    end
  end

  def self.text(text)
    self.in(text).map { |heading, lines| "#{heading}\n#{lines.map { "#{indent(_1)}\n" }.join}" }.join
  end

  # The headings that the two texts declare unlike, each with the lines
  # only the old text has and the lines only the new one has. An entry
  # that only one text has shows its heading as a line of that side.
  # Where the lines are the same and only the kept order is not (the
  # mixins, or the definitions of one method), all of them show on both
  # sides, each in its order.
  def self.difference(old, new)
    before = self.in(old)
    after = self.in(new)
    (before.keys | after.keys).sort.filter_map do |heading|
      was = before.key?(heading) ? [heading, *before.fetch(heading)] : []
      is = after.key?(heading) ? [heading, *after.fetch(heading)] : []
      next if was == is
      gone, added = was - is, is - was
      gone, added = was.drop(1), is.drop(1) if gone.empty? && added.empty?
      [heading, { gone:, added: }]
    end.to_h
  end

  def self.read(declaration, outer, entries)
    unless NESTS.include?(declaration.class)
      entries[heading(declaration, outer)][:members] << [[0, ""], written { _1.write_decl(declaration) }]
      return
    end
    name = absolute(declaration.name.to_s, outer)
    entry = entries["#{WORDS.fetch(declaration.class)} #{name}"]
    head = head(declaration)
    entry[:head] << head unless head.empty?
    scope = nil
    declaration.members.each do |member|
      case member
      when *SCOPES then scope = member.is_a?(RBS::AST::Members::Private) ? "private" : nil
      when *MIXINS then entry[:mixins] << written { _1.write_member(member) }
      when RBS::AST::Declarations::Base then read(member, name, entries)
      else
        line = written { _1.write_member(member) }
        line = "#{scope} #{line}" if scope && member.respond_to?(:visibility) && !member.visibility
        entry[:members] << [key(member), line]
      end
    end
  end

  # What follows the name on the first line of a class, module, or
  # interface: the text may say it at one opening and leave it out at
  # another, so it is a line of the entry and no part of the heading.
  def self.head(declaration)
    empty = declaration.class.new(**declaration.class.instance_method(:initialize).parameters.to_h { |_, name|
      [name, { members: [], comment: nil, location: nil }.fetch(name) { declaration.public_send(name) }]
    })
    first = written { _1.write_decl(empty) }.lines.first.chomp
    first.sub(/\A\w+ \S+?(?=\[|\s|\z)/, "").strip
  end

  def self.heading(declaration, outer)
    case declaration
    when RBS::AST::Declarations::Constant then "constant #{absolute(declaration.name.to_s, outer)}"
    when RBS::AST::Declarations::Global then "global #{declaration.name}"
    when RBS::AST::Declarations::TypeAlias then "type #{absolute(declaration.name.to_s, outer)}"
    else "alias #{absolute(declaration.new_name.to_s, outer)}"
    end
  end

  def self.absolute(name, outer) = name.start_with?("::") || !outer ? name : "#{outer}::#{name}"

  # Members of one name stay in the order of the text: a method's later
  # definition may add to its earlier one.
  def self.key(member)
    name = %i[name new_name].filter_map { member.public_send(_1).to_s if member.respond_to?(_1) }.first.to_s
    [1, "#{name} #{member.kind if member.respond_to?(:kind)} #{member.class.name}"]
  end

  def self.written
    out = StringIO.new
    yield RBS::Writer.new(out:)
    out.string.strip
  end

  def self.indent(lines) = lines.lines.map { "  #{_1}" }.join.chomp
end

if $PROGRAM_NAME == __FILE__
  case ARGV.size
  when 1 then print Declared.text(File.read(ARGV.first))
  when 2
    unlike = Declared.difference(*ARGV.map { File.read(_1) })
    unlike.each do |heading, lines|
      puts heading
      lines.fetch(:gone).each { puts "- #{_1.gsub("\n", "\n  ")}" }
      lines.fetch(:added).each { puts "+ #{_1.gsub("\n", "\n  ")}" }
    end
    exit(unlike.empty? ? 0 : 1)
  else abort "usage: declared.rb FILE | declared.rb OLD NEW"
  end
end
