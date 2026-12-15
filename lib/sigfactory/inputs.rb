# frozen_string_literal: true
# rbs_inline: enabled

require "digest"

module Sigfactory
  # The files whose change can change what sigfactory writes, each with its
  # digest, read from the app root by the glob patterns they were read with.
  # Reflect requires this file inside the app process, so it loads nothing but
  # Digest.
  Inputs = Data.define(
    :digest, #: String
    :patterns, #: Array[String]
    :files #: Hash[String, String]
  )

  class Inputs
    # The schema, the type declarations, the gems, the files the boot runs,
    # and the routes. Reflect adds a pattern for each directory the app
    # autoloads from, so every file a class or a method can come from is one,
    # and the path of each other file of the app that the boot required.
    # Rails loads an initializer with `load`, so no list of required files
    # names it, and a new one runs on the next boot with no other file
    # changed: the initializers and the environments need a pattern.
    FACTS = [
      "Gemfile.lock",
      "db/schema.rb", "db/*_schema.rb", "db/structure.sql", "db/*_structure.sql",
      "config/sigfactory.rb", "config/application.rb",
      "config/boot.rb", "config/environment.rb", "config/environments/*.rb", "config/initializers/**/*.rb",
      "config/routes.rb", "config/routes/**/*.rb"
    ].freeze #: Array[String]

    # The files the facts of a project with no Rails app depend on: its
    # gemspec, its lock, which says which libraries its bundle holds, and
    # the switches of config/sigfactory.rb. Its classes and modules are
    # read from the checked files on every run, as the outlines are, so
    # none of its code is an input of the facts.
    PLAIN = ["*.gemspec", "Gemfile.lock", "config/sigfactory.rb"].freeze #: Array[String]

    # What the signatures read besides the facts: the app's own signature
    # files, and what decides which library signatures Steep loads. A change
    # to one of these changes what sigfactory writes, but not what Reflect
    # reads, so it never needs a boot.
    APP_SIGNATURES = "sig/**/*.rbs" #: String
    SIGNATURES = [APP_SIGNATURES, "Steepfile", "rbs_collection.lock.yaml"].freeze #: Array[String]

    # The Ruby a process runs on, as far as it decides what the facts say:
    # with no signature of a library to go by, the facts hold what Ruby's
    # own classes define where a gem adds to them, and a new minor Ruby
    # adds and removes such classes and methods. A patch release is left
    # out: the machines of a team and their CI often differ by one, and
    # committed facts that failed there would be read again for nothing.
    RUBY = RUBY_VERSION[/\A\d+\.\d+/].to_s #: String

    # sigfactory's own output is never an input.
    OUTPUT = "sig/sigfactory/" #: String

    # @rbs root: String
    # @rbs patterns: Array[String]
    #: (String, Array[String]) -> Inputs
    def self.read(root, patterns)
      paths = patterns.flat_map { Dir.glob(_1, base: root) }.uniq.reject { _1.start_with?(OUTPUT) }.sort
      paths = paths.select { File.file?(File.join(root, _1)) }
      files = paths.to_h { [_1, Digest::SHA256.file(File.join(root, _1)).hexdigest] }
      new(digest: digest_of(files), patterns: patterns, files: files)
    end

    # @rbs files: Hash[String, String]
    #: (Hash[String, String]) -> String
    def self.digest_of(files)
      Digest::SHA256.hexdigest(files.sort.map { |path, sha| "#{path}\0#{sha}\n" }.join)
    end

    # Whether a change to the file can change the signatures only.
    # @rbs path: String
    #: (String) -> bool
    def self.signature_only?(path)
      SIGNATURES.any? { File.fnmatch?(_1, path, File::FNM_PATHNAME | File::FNM_EXTGLOB) }
    end

    # Whether the file, by its path from the app root, lies in a directory
    # the app autoloads from: Reflect added a pattern for each, and the
    # rest of the patterns are fixed. A file the boot required is named by
    # its path, with no wildcard, and is no directory.
    # @rbs path: String
    #: (String) -> bool
    def autoloaded?(path) = (patterns - FACTS - PLAIN - SIGNATURES).any? { _1.include?("*") && File.fnmatch?(_1, path, File::FNM_PATHNAME) }

    # The same patterns, read again from the app root.
    # @rbs root: String
    #: (String) -> Inputs
    def reread(root) = Inputs.read(root, patterns)

    # Every file, in path order, that the two disagree on: changed, added,
    # or removed.
    # @rbs other: Inputs
    #: (Inputs) -> Array[String]
    def changes_since(other)
      (files.keys | other.files.keys).sort.select { files[_1] != other.files[_1] }
    end

    #: () -> Hash[Symbol, untyped]
    def to_h = { digest: digest, patterns: patterns, files: files }
  end
end
