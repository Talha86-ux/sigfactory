# frozen_string_literal: true
# rbs_inline: enabled

module Sigfactory
  # The files sigfactory init writes once, when an app has none, and never
  # again: what an app needs before its first check. sigfactory does not own
  # them, so it never changes one that is there. Pure: text out.
  module Init
    STEEPFILE = "Steepfile" #: String
    COLLECTION = "rbs_collection.yaml" #: String
    CONFIG = "config/sigfactory.rb" #: String

    # What `rbs collection init` writes, so the gems' signatures come from
    # gem_rbs_collection, as they do for any app that uses Steep.
    COLLECTION_TEXT = <<~YAML #: String
      # Download sources
      sources:
        - type: git
          name: ruby/gem_rbs_collection
          remote: https://github.com/ruby/gem_rbs_collection.git
          revision: main
          repo_dir: gems

      # You can specify local directories as sources also.
      # - type: local
      #   path: path/to/your/local/repository

      # A directory to install the downloaded RBSs
      path: .gem_rbs_collection

      # gems:
      #   # If you want to avoid installing rbs files for gems, you can specify them here.
      #   - name: GEM_NAME
      #     ignore: true
    YAML

    # The directories a Steepfile checks, among those an app has.
    CHECKED = %w[app lib].freeze #: Array[String]

    # One target that reads every signature under sig/, sigfactory's
    # included, and checks the given directories. It reads the standard
    # libraries given, which RBS ships and the collection does not bring.
    # @rbs directories: Array[String]
    # @rbs libraries: Array[String]
    #: (Array[String], ?Array[String]) -> String
    def self.steepfile(directories, libraries = [])
      check = directories.empty? ? "" : "  check #{directories.map(&:inspect).join(", ")}\n"
      library = libraries.empty? ? "" : "  library #{libraries.map(&:inspect).join(", ")}\n"
      <<~RUBY
        # frozen_string_literal: true

        # sig/ holds the app's own signatures and sig/sigfactory/ the ones
        # sigfactory writes. rbs_collection.yaml brings the gems' signatures.
        target :app do
          signature "sig"
        #{library}#{check}end
      RUBY
    end

    # A line, commented out, for each attribute type sigfactory does not
    # know, so the app fills in two classes and uncomments it.
    # @rbs types: Array[String]
    #: (Array[String]) -> String
    def self.config(types)
      lines =
        if types.empty?
          ["# For example:", "# Sigfactory.attribute_type \"Money::Type\", reads: Money, writes: [Money, Integer]"]
        else
          ["# sigfactory does not know these: fill in the classes and uncomment each line."] +
            types.map { "# Sigfactory.attribute_type #{_1.inspect}, reads: <class a read returns>, writes: [<classes an assignment accepts>]" }
        end
      <<~RUBY
        # frozen_string_literal: true

        # sigfactory loads this file when it boots the app to read its models.
        # An attribute type of the app's own reads and takes Ruby types that
        # sigfactory cannot know, so this file declares them.
        #{lines.join("\n")}
      RUBY
    end
  end
end
