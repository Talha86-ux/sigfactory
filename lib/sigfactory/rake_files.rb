# frozen_string_literal: true
# rbs_inline: enabled

require "prism"

module Sigfactory
  # The app's Rake files, as the checker reads them. Rake loads a Rakefile
  # and each `.rake` file with `load`, so its top level runs on Ruby's main
  # object, which Rake's own file extends with Rake's DSL: `task`,
  # `namespace`, and `desc` are calls on self there. The checker reads the
  # top level of a file as an instance of Object and has no note that says
  # otherwise, so the text it reads is the file as the body of a method of
  # a class written in RBS alone (MAIN), whose signature includes the
  # modules Reflect saw main extended with.
  #
  # A blank or comment line opens the class and the method. A literal
  # require can stay above it because it runs at the top level.
  # A line after the last closes them, so every line of the file stays
  # where it is and every column too. A text that cannot be read so is
  # read as it is, with the reason: a first line with code, a class, a
  # module, or a constant written in it, which Ruby refuses in a method
  # body, a `BEGIN` block, or data after `__END__`.
  #
  # It is pure: a path or a text in, the text the checker reads out. It
  # knows Prism, and nothing of Steep, files, or Rake's code.
  module RakeFiles
    # The feature Rake's command requires before it loads a Rake file.
    FEATURE = "rake" #: String

    # The calls with no receiver whose block Rake runs where it is
    # written: `namespace` yields to its block in place, so a def there
    # is a def of the top level.
    IN_PLACE = %w[namespace].freeze #: Array[String]

    # The globs that find the Rake files under a root.
    PATTERNS = %w[**/*.rake **/Rakefile].freeze #: Array[String]

    # The class the checker reads a Rake file's top level as.
    MAIN = "Sigfactory::RakeMain" #: String

    # The method of MAIN whose body the file is.
    BODY = "__rake__" #: String

    # The nodes Ruby refuses in a method body.
    REFUSED = [Prism::ClassNode, Prism::ModuleNode, Prism::ConstantWriteNode, Prism::ConstantOrWriteNode, Prism::ConstantAndWriteNode,
               Prism::ConstantOperatorWriteNode, Prism::ConstantPathWriteNode, Prism::ConstantPathOrWriteNode, Prism::ConstantPathAndWriteNode,
               Prism::ConstantPathOperatorWriteNode, Prism::PreExecutionNode].freeze #: Array[Class]

    # Whether Rake loads the file at path, a path from the root: a `.rake`
    # file or a Rakefile.
    # @rbs path: String
    #: (String) -> bool
    def self.file?(path) = path.end_with?(".rake") || File.basename(path) == "Rakefile"

    # The text the checker reads for a Rake file's text, or nil with the
    # reason it is read as it is.
    # @rbs text: String
    #: (String) -> [String?, String?]
    def self.wrap(text)
      result = Prism.parse(text)
      return [nil, "it does not parse"] unless result.success?
      return [nil, "it has data after __END__"] if result.data_loc

      lines = text.lines
      # Keep the original require and its position. A dynamic argument
      # could itself call the DSL before the checker sees main.
      header = lines.take_while { _1.match?(/\A[ \t]*require[ \t]+(?:"[\w.\/-]+"|'[\w.\/-]+')[ \t]*\r?\n\z/) }
      first = lines[header.size] || ""
      return [nil, "its first line holds code"] unless first.match?(/\A[ \t]*(?:#.*)?\r?\n?\z/) && !first.start_with?("=begin")

      refused = refused(result.value)
      return [nil, "it writes #{refused} at line #{refused_line(result.value)}, which Ruby refuses in a method body"] if refused

      body = lines.drop(header.size + 1).join
      body += "\n" unless body.empty? || body.end_with?("\n")
      ["#{header.join}class ::#{MAIN}; def #{BODY}\n#{body}end; end\n", nil]
    end

    # The RBS of MAIN, given the modules main is extended with.
    # @rbs extends: Array[String]
    #: (Array[String]) -> String
    def self.signature(extends)
      mixins = extends.map { "    include ::#{_1}\n" }.join
      namespace, name = MAIN.split("::")
      "module #{namespace}\n  class #{name}\n#{mixins}    def #{BODY}: () -> untyped\n  end\nend\n"
    end

    # @rbs node: Prism::Node
    #: (Prism::Node) -> String?
    def self.refused(node)
      found = first_refused(node) or return nil
      case found
      when Prism::ClassNode then "a class"
      when Prism::ModuleNode then "a module"
      when Prism::PreExecutionNode then "a BEGIN block"
      else "a constant"
      end
    end

    # @rbs node: Prism::Node
    #: (Prism::Node) -> Integer?
    def self.refused_line(node) = first_refused(node)&.location&.start_line

    # @rbs node: Prism::Node
    #: (Prism::Node) -> Prism::Node?
    def self.first_refused(node)
      return node if REFUSED.any? { node.is_a?(_1) }

      node.compact_child_nodes.each do |child|
        found = first_refused(child)
        return found if found
      end
      nil
    end
    private_class_method :refused, :refused_line, :first_refused
  end
end
