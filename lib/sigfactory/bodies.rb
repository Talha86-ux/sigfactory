# frozen_string_literal: true
# rbs_inline: enabled

require "digest"
require "prism"
require_relative "tree_digest"

module Sigfactory
  # The defs of a Ruby text, each with the digest of its body, and the
  # place of a line in one of them. A premise about a library's code names
  # a method and a line in it; the line can stay while another line of the
  # method changes, so the premise is held to the method's whole body.
  #
  # The digest covers the method, not what it calls.
  #
  # Knows Prism and TreeDigest. Knows nothing of gems, files, or records:
  # a text in, its methods out.
  module Bodies
    # A def of a text. key is its nesting, its name, and its place among
    # the defs of that name: "ActionController::Parameters#[]@0". digest
    # is nil for a def that holds syntax the digest form does not know,
    # and reason says which.
    Method = Data.define(
      :key, #: String
      :digest, #: String?
      :first, #: Integer
      :last, #: Integer
      :range, #: Range[Integer]
      :reason #: String?
    )

    # @rbs!
    #   self.@read: Hash[String, Array[Method]]?
    #   self.@placed: Hash[String, Placed]?
    #   self.@digests: Hash[[String, String], [String?, String?]]?

    # The defs of a text with no digest, with the node of each def by
    # its key and the encoding the digest reads them in.
    Placed = Data.define(
      :defs, #: Array[Method]
      :nodes, #: Hash[String, Prism::DefNode]
      :encoding #: Encoding
    )

    # Every def of a source, in the order it is written. A text is read
    # once: a caller asks for the same file once a marker.
    # @rbs source: String
    #: (String) -> Array[Method]
    def self.of(source)
      read = (@read ||= {}) #: Hash[String, Array[Method]]
      read[Digest::SHA256.hexdigest(source)] ||= begin
        result = Prism.parse(source)
        found = [] #: Array[Method]
        gather(result.value, [], result.source.encoding, found)
        found
      end
    end

    # Every def of a source, as of gives them, with no digest and no
    # reason: the key and the lines alone. A digest of every def of a
    # large file of a gem took most of the time a boot spent on the
    # premises, where a few defs of the file are asked about.
    # @rbs source: String
    #: (String) -> Array[Method]
    def self.places(source) = placed(source).defs

    # The digest of the def with the key, as of gives it, and the reason
    # where it has none. nil when the source has no such def.
    # @rbs source: String
    # @rbs key: String
    #: (String, String) -> [String?, String?]?
    def self.digest(source, key)
      found = placed(source)
      node = found.nodes[key] or return nil

      digests = (@digests ||= {}) #: Hash[[String, String], [String?, String?]]
      digests[[Digest::SHA256.hexdigest(source), key]] ||= begin
        [TreeDigest.of(node, found.encoding), nil]
      rescue TreeDigest::Unknown => e
        [nil, e.message]
      end
    end

    # @rbs source: String
    #: (String) -> Placed
    def self.placed(source)
      placed = (@placed ||= {}) #: Hash[String, Placed]
      placed[Digest::SHA256.hexdigest(source)] ||= begin
        result = Prism.parse(source)
        found = [] #: Array[Method]
        nodes = {} #: Hash[String, Prism::DefNode]
        gather(result.value, [], result.source.encoding, found, {}, nodes)
        Placed.new(defs: found, nodes:, encoding: result.source.encoding)
      end
    end

    # Each def of the node, digested, or with no digest and its node kept
    # by its key where the caller gives nodes.
    # @rbs node: Prism::Node
    # @rbs nesting: Array[String]
    # @rbs encoding: Encoding
    # @rbs found: Array[Method]
    # @rbs counts: Hash[String, Integer]
    # @rbs nodes: Hash[String, Prism::DefNode]?
    #: (Prism::Node, Array[String], Encoding, Array[Method], ?Hash[String, Integer], ?Hash[String, Prism::DefNode]?) -> void
    def self.gather(node, nesting, encoding, found, counts = {}, nodes = nil)
      case node
      when Prism::ClassNode, Prism::ModuleNode
        inner = nesting + [node.constant_path.slice]
        return node.compact_child_nodes.each { gather(_1, inner, encoding, found, counts, nodes) }
      when Prism::SingletonClassNode
        inner = nesting + ["<<#{node.expression.slice}"]
        return node.compact_child_nodes.each { gather(_1, inner, encoding, found, counts, nodes) }
      when Prism::DefNode
        base = "#{nesting.join('::')}#{node.receiver ? '.' : '#'}#{node.name}"
        # Counted as the defs of the name go by: a count of the found ones
        # for each def grew with the square of a file's defs.
        index = counts.fetch(base, 0)
        counts[base] = index + 1
        key = "#{base}@#{index}"
        location = node.location
        digest = nil #: String?
        reason = nil #: String?
        if nodes
          nodes[key] = node
        else
          begin
            digest = TreeDigest.of(node, encoding)
          rescue TreeDigest::Unknown => e
            reason = e.message
          end
        end
        found << Method.new(key:, digest:, first: location.start_line, last: location.end_line,
                            range: location.start_offset...location.end_offset, reason:)
      end
      node.compact_child_nodes.each { gather(_1, nesting, encoding, found, counts, nodes) }
    end

    # The innermost def around a 1-based line, or nil in a class body.
    # Without digests, the def has neither digest nor reason.
    # @rbs source: String
    # @rbs line: Integer
    # @rbs digests: bool
    #: (String, Integer, ?digests: bool) -> Method?
    def self.around(source, line, digests: true)
      (digests ? of(source) : places(source)).select { (_1.first.._1.last).cover?(line) }.min_by { _1.last - _1.first }
    end

    # The digest of the one lambda of a text that starts on a 1-based
    # line, as a premise names a value that no def holds, such as the
    # terminator a callback chain stops with: Ruby names the line where a
    # lambda starts. nil when no lambda or more than one starts there, or
    # its syntax is one the digest form does not know.
    # @rbs source: String
    # @rbs line: Integer
    #: (String, Integer) -> String?
    def self.lambda_at(source, line)
      result = Prism.parse(source)
      found = [] #: Array[Prism::LambdaNode]
      pending = [result.value] #: Array[Prism::Node]
      until pending.empty?
        node = pending.pop or break
        found << node if node.is_a?(Prism::LambdaNode) && node.location.start_line == line
        pending.concat(node.compact_child_nodes)
      end
      return nil unless found.size == 1

      TreeDigest.of(found.fetch(0), result.source.encoding)
    rescue TreeDigest::Unknown
      nil
    end

    # A marker written as "Owner#name: line" is looked up in that method
    # alone, so the same line in another method of the file is not taken for
    # it. Owner is the whole nesting, as in a method's key; "@1" after the
    # name picks the second def of that name.
    SCOPED = /\A((?:<<\w+|[A-Z]\w*)(?:::(?:<<\w+|[A-Z]\w*))*[#.][^\s@:]+)(@\d+)?: (.+)\z/m #: Regexp

    # The 0-based line a marker is on, or nil. A plain marker is the first
    # line that is the text, anywhere in the file. With part, a line that
    # holds the text and is not a comment counts.
    # @rbs source: String
    # @rbs marker: String
    # @rbs part: bool
    #: (String, String, ?part: bool) -> Integer?
    def self.find(source, marker, part: false)
      lines = source.lines
      first, last, text = 0, lines.size - 1, marker
      if (scoped = SCOPED.match(marker))
        method = of(source).find { _1.key == "#{scoped[1]}#{scoped[2] || '@0'}" } or return
        first, last, text = method.first - 1, method.last - 1, scoped[3].to_s
      end
      (first..last).find do |index|
        line = lines.fetch(index)
        part ? !line.lstrip.start_with?("#") && line.include?(text) : line.strip == text
      end
    end
  end
end
