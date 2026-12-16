# frozen_string_literal: true
# rbs_inline: enabled

require "prism"

module Sigfactory
  # Names more libraries in a Steepfile's text, and is pure: a text in, a
  # text out, for a checker to read in place of the file. The Steepfile is
  # the app's, written once and never owned, so nothing here writes it.
  # It knows Prism and nothing of Steep: the caller says which targets set
  # their own libraries, since only Steep can say what a Steepfile means.
  module Steepfile
    # The text with a `library` call added for the names given: shared, at
    # the top level, which every target that sets no library options of its
    # own reads, and targets, by the name of a target that sets its own.
    # Each call goes on a line that is there, so no line of the text moves.
    # A target whose block the text does not show under its name, as one
    # made in a loop, gets none: a guess could name the libraries in a
    # target that must not read them.
    # @rbs text: String
    # @rbs shared: Array[String]
    # @rbs targets: Hash[String, Array[String]]
    #: (String, Array[String], Hash[String, Array[String]]) -> String
    def self.with_libraries(text, shared, targets)
      wanted = targets.reject { |_, names| names.empty? }
      return text if shared.empty? && wanted.empty?

      # Prism counts in bytes.
      bytes = text.b
      blocks(Prism.parse(text).value).select { |name, _| wanted.key?(name) }.sort_by(&:last).reverse_each do |name, offset|
        bytes.insert(offset, " #{call(wanted.fetch(name))};".b)
      end
      # Steep reads the top-level options once the whole file has run, so
      # the end is as good a place as any, and the one that moves no line.
      bytes << "\n#{call(shared)}\n".b unless shared.empty?
      bytes.force_encoding(text.encoding)
    end

    # The text with `implicitly_returns_nil!` at the start of the block of
    # each target the text shows under its name, so a call of a method its
    # signature marks `%a{implicitly-returns-nil}`, such as `Hash#[]`, has
    # nil in its type. RBS writes those types without nil so that code
    # which knows the key reads well, but a type sigfactory writes from
    # such a value must hold the nil the call can return. The switch goes
    # on the line the block opens on, so no line of the text moves. A
    # target made in a loop gets none, and the caller asks Steep which.
    # @rbs text: String
    #: (String) -> String
    def self.with_implicit_nil(text)
      bytes = text.b
      blocks(Prism.parse(text).value).sort_by(&:last).reverse_each do |_name, offset|
        bytes.insert(offset, " implicitly_returns_nil!;".b)
      end
      bytes.force_encoding(text.encoding)
    end

    # The text with a `check` call for the patterns given at the start of
    # the block of the target named, so that target checks them too. It
    # goes on the line the block opens on, so no line of the text moves.
    # A target whose block the text does not show under its name gets
    # none, and the text is as it was.
    # @rbs text: String
    # @rbs target: String
    # @rbs patterns: Array[String]
    #: (String, String, Array[String]) -> String
    def self.with_checks(text, target, patterns)
      return text if patterns.empty?

      bytes = text.b
      blocks(Prism.parse(text).value).select { |name, _| name == target }.sort_by(&:last).reverse_each do |_name, offset|
        bytes.insert(offset, " check(#{patterns.map(&:inspect).join(", ")});".b)
      end
      bytes.force_encoding(text.encoding)
    end

    # The text with `ignore_signature` for the patterns given at the start
    # of the block of the target named, so it does not read them. Like
    # with_checks, it moves no line.
    # @rbs text: String
    # @rbs target: String
    # @rbs patterns: Array[String]
    #: (String, String, Array[String]) -> String
    def self.with_ignored_signatures(text, target, patterns)
      return text if patterns.empty?

      bytes = text.b
      blocks(Prism.parse(text).value).select { |name, _| name == target }.sort_by(&:last).reverse_each do |_name, offset|
        bytes.insert(offset, " ignore_signature(#{patterns.map(&:inspect).join(", ")});".b)
      end
      bytes.force_encoding(text.encoding)
    end

    # The text with a new target at its end, named name, whose block is the
    # body of the block of the target from, followed by calls that ignore
    # what that target checks, check the patterns given, and read the
    # signatures given too. The new target is unreferenced: Steep loads the
    # signatures of every target into each other one unless the target they
    # belong to says so. The copy reads the same libraries, signatures,
    # and diagnostics settings as the target it is made from, whatever
    # Ruby its block holds; a local variable the block reads is still in
    # scope at the end of the text. Nothing is added when the text does not
    # show the block of from under its name. No line moves.
    # @rbs text: String
    # @rbs from: String
    # @rbs name: String
    # @rbs ignored: Array[String]
    # @rbs checks: Array[String]
    # @rbs signatures: Array[String]
    #: (String, String, String, ignored: Array[String], checks: Array[String], signatures: Array[String]) -> String
    def self.with_copy(text, from, name, ignored:, checks:, signatures:)
      body = bodies(Prism.parse(text).value)[from] or return text
      calls = [
        ("ignore(#{ignored.map(&:inspect).join(", ")})" unless ignored.empty?),
        "check(#{checks.map(&:inspect).join(", ")})",
        "unreferenced!",
        ("signature(#{signatures.map(&:inspect).join(", ")})" unless signatures.empty?)
      ].compact
      bytes = text.b
      bytes << "\n".b unless bytes.end_with?("\n".b)
      bytes << "target(#{name.to_sym.inspect}) do #{copy_body(text.byteslice(body.first...body.last).to_s, signatures)}\n#{calls.join("; ")}\nend\n".b
      bytes.force_encoding(text.encoding)
    end

    # The initial Steepfile keeps test signatures out of the app. The
    # copied block must read those same signatures. Drop only their
    # literal arguments, leaving other filters and the original intact.
    # @rbs source: String
    # @rbs signatures: Array[String]
    #: (String, Array[String]) -> String
    def self.copy_body(source, signatures)
      bytes = source.b
      Prism.parse(source).value.statements.body.reverse_each do |node|
        next unless node.is_a?(Prism::CallNode) && node.receiver.nil? && node.name == :ignore_signature

        args = node.arguments&.arguments
        next unless args && args.all? { _1.is_a?(Prism::StringNode) }

        kept = args.reject { _1.is_a?(Prism::StringNode) && signatures.include?(_1.unescaped) }
        next if kept.size == args.size

        place = node.location
        replacement = kept.empty? ? "" : "ignore_signature(#{kept.map(&:slice).join(", ")})"
        bytes[place.start_offset...place.end_offset] = replacement.b
      end
      bytes
    end

    # The names of the targets whose blocks the text shows under their names.
    # @rbs text: String
    #: (String) -> Array[String]
    def self.shown(text) = blocks(Prism.parse(text).value).map(&:first)

    # Each `target` call with a literal name and a block, by its name, with
    # the byte range of its block's body.
    # @rbs node: untyped
    #: (untyped) -> Hash[String, [Integer, Integer]]
    def self.bodies(node)
      found = {} #: Hash[String, [Integer, Integer]]
      queue = [node]
      while (current = queue.shift)
        queue.concat(current.compact_child_nodes)
        next unless current.is_a?(Prism::CallNode) && current.name == :target && current.receiver.nil?

        block = current.block
        name = current.arguments&.arguments&.first
        next unless block.is_a?(Prism::BlockNode) && (name.is_a?(Prism::SymbolNode) || name.is_a?(Prism::StringNode)) && block.parameters.nil?

        found[name.unescaped] = [block.opening_loc.end_offset, block.closing_loc.start_offset]
      end
      found
    end

    # @rbs names: Array[String]
    #: (Array[String]) -> String
    def self.call(names) = "library(#{names.map(&:inspect).join(", ")})"

    # Each `target` call with a literal name and a block, by its name, with
    # the place its block's body starts.
    # @rbs node: untyped
    #: (untyped) -> Array[[String, Integer]]
    def self.blocks(node)
      found = [] #: Array[[String, Integer]]
      queue = [node]
      while (current = queue.shift)
        queue.concat(current.compact_child_nodes)
        next unless current.is_a?(Prism::CallNode) && current.name == :target && current.receiver.nil?

        block = current.block
        name = current.arguments&.arguments&.first
        next unless block.is_a?(Prism::BlockNode) && (name.is_a?(Prism::SymbolNode) || name.is_a?(Prism::StringNode))

        found << [name.unescaped, (block.parameters&.location || block.opening_loc).end_offset]
      end
      found
    end
  end
end
