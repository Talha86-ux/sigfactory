# frozen_string_literal: true
# rbs_inline: enabled

module Sigfactory
  # The files sigfactory init writes once, when an app has none, and never
  # again: what an app needs before its first check. sigfactory does not own
  # them, so it never changes one that is there. An RBS collection is not
  # among them: the gems' signatures come from the booted app, and a
  # collection is the app's own to add. Pure: text out.
  module Init
    STEEPFILE = "Steepfile" #: String
    CONFIG = "config/sigfactory.rb" #: String

    # The directories a Steepfile checks, among those an app has.
    CHECKED = %w[app lib].freeze #: Array[String]

    # One target that reads every signature under sig/, sigfactory's
    # included but for what only the tests may see, and checks the given directories. It reads the standard
    # libraries given, whose signatures RBS ships: sigfactory writes none
    # for them.
    # @rbs directories: Array[String]
    # @rbs libraries: Array[String]
    #: (Array[String], ?Array[String]) -> String
    def self.steepfile(directories, libraries = [])
      check = directories.empty? ? "" : "  check #{directories.map(&:inspect).join(", ")}\n"
      library = libraries.empty? ? "" : "  library #{libraries.map(&:inspect).join(", ")}\n"
      <<~RUBY
        # frozen_string_literal: true

        # sig/ holds the app's own signatures and sig/sigfactory/ the ones
        # sigfactory writes, for the app and for the gems it leans on.
        target :app do
          signature "sig"
          # What a test helper's require mixes in, as Mocha's stubs on every
          # object, is true in tests only: sigfactory checks the tests with
          # these signatures in a target of their own.
          ignore_signature "sig/sigfactory/_tests"
        #{library}#{check}end
      RUBY
    end

    PLAIN_CONFIG = <<~RUBY #: String
      # frozen_string_literal: true

      # sigfactory reads the switches in this file as they are written, and
      # runs none of it: each takes true or false.
      # Sigfactory.types_from_bodies = true
    RUBY

    # A line, commented out, for each attribute type sigfactory does not
    # know, so the app fills in two classes and uncomments it.
    # A project with no Rails app has no models: its config holds the
    # switches alone, which sigfactory reads from the text and never runs.
    # @rbs types: Array[String]
    # @rbs plain: bool
    #: (Array[String], ?plain: bool) -> String
    def self.config(types, plain: false)
      return PLAIN_CONFIG if plain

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
