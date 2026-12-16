# frozen_string_literal: true

# The files of this repository that one process stood on, as the process
# itself met them, so that a kept result of a conformance is keyed on those
# files and no others (conformance_cache.rb). A walk of the source names
# every file a conformance could require, so any change in the verification
# tree changed every key; this names the ones that were there.
#
# What a process stood on:
#   loaded  each file of $LOADED_FEATURES under the root, taken when the
#           record is made, at the end of the process: a file an autoload
#           or a require inside a method loaded is there by then, since
#           Ruby adds a file to $LOADED_FEATURES once it is loaded
#   read    each path under the root the process read, opened, or asked
#           about (whether it is a file or a folder, and so on) through
#           Ruby's own File, FileTest, IO, and Dir methods, which this file
#           watches once watch ran; Pathname, Digest's file, JSON's and
#           Psych's load_file reach the file through those
#   listed  each folder under the root whose names the process listed, and
#           each glob under the root, with what it found
#
# The state of a path is the SHA-256 of a file, "directory", or nil when
# nothing is there; a listing's is the SHA-256 of the sorted names it found.
# A record holds what a later process must find again for the result to
# stand (same?). A file read by code that does not go through those Ruby
# methods, such as a parser's own C reader or another process, is not seen:
# a conformance names such inputs as arguments or variables, which the key
# holds by content.
#
# It requires nothing but digest when the record is made, so watching does
# not choose a version of a gem before the conformance does.
module RepositoryInputs
  # Path arguments, by method: the methods of File, FileTest, IO, and Dir
  # whose first argument is a path the process reads or asks about.
  ASKED = %i[exist? file? directory? size? zero? empty? readable? symlink? size ftype stat lstat].freeze
  READ = %i[read binread readlines foreach].freeze
  OPENED = %i[open new].freeze
  LISTED = %i[children entries each_child foreach].freeze

  @root = nil
  @skip = []
  @paths = {}
  @folders = {}
  @globs = {}
  @quiet = false

  class << self
    attr_reader :root

    # Watches this process from now on. Paths under skip (the evidence
    # folder, the cache) hold what the run writes, not what it stood on.
    def watch(root, skip: [])
      @root = File.expand_path(root)
      @skip = skip.compact.map { File.expand_path(_1) }
      return if @watching

      @watching = true
      IO.singleton_class.prepend(Reading)
      File.singleton_class.prepend(Opening)
      File.singleton_class.prepend(Asking)
      FileTest.singleton_class.prepend(Asking)
      Dir.singleton_class.prepend(Listing)
    end

    def inside(path)
      return nil unless @root
      return nil unless path.is_a?(String) || (defined?(::Pathname) && path.is_a?(::Pathname))

      text = path.to_s
      return nil if text.start_with?("|")

      full = File.expand_path(text)
      return nil unless full.start_with?("#{@root}/")
      return nil if @skip.any? { full == _1 || full.start_with?("#{_1}/") }

      full
    rescue ArgumentError, TypeError
      nil
    end

    def note(path)
      return if @quiet

      full = inside(path) and @paths[full] = true
    end

    def folder(path)
      return if @quiet

      full = inside(path) and @folders[full] = true
    end

    # A glob is kept by its pattern made whole and its base, so it can be
    # run again from any directory; what a whole pattern found is kept from
    # the root, so a checkout at another path finds the same.
    def glob(patterns, base, flags)
      return unless @root && !@quiet

      base = base && File.expand_path(base.to_s)
      Array(patterns).flatten.each do |pattern|
        next unless pattern.is_a?(String) || (defined?(::Pathname) && pattern.is_a?(::Pathname))

        whole = base ? pattern.to_s : File.expand_path(pattern.to_s)
        start = base || whole
        next unless start == @root || start.start_with?("#{@root}/")

        @globs[[whole, base, flags.to_i]] = true
      end
    end

    # Runs the block without noting what it reads.
    def quietly
      was, @quiet = @quiet, true
      yield
    ensure
      @quiet = was
    end

    def relative(path) = path == @root ? "." : path.delete_prefix("#{@root}/")

    def absolute(root, path) = path == "." ? root : File.join(root, path)

    def state(path)
      require "digest"
      return "directory" if File.directory?(path)
      return Digest::SHA256.file(path).hexdigest if File.file?(path)

      nil
    end

    def listing(names) = (require "digest"; Digest::SHA256.hexdigest(names.sort.join("\n")))

    # The record of this process: what it stood on, as it is now.
    def record(features = $LOADED_FEATURES)
      return nil unless @root

      quietly do
        # A feature Ruby holds by a bare name, such as enumerator.so, is built in.
        loaded = features.filter_map { inside(_1) if _1.start_with?("/") }
        paths = (loaded + @paths.keys).uniq.sort
        globs = @globs.keys.map do |pattern, base, flags|
          found = base ? Dir.glob(pattern, flags, base:) : Dir.glob(pattern, flags).map { relative(_1) }
          { "pattern" => base ? pattern : relative(pattern), "base" => base && relative(base), "flags" => flags, "found" => listing(found) }
        end
        { "files" => paths.to_h { [relative(_1), state(_1)] },
          "listed" => @folders.keys.sort.to_h { [relative(_1), File.directory?(_1) ? listing(Dir.children(_1)) : nil] },
          "globs" => globs.sort_by { _1.values_at("pattern", "base").map(&:to_s) } }
      end
    end

    # The records of several processes of one conformance as one. A path
    # two processes saw in two states keeps both, so no later state
    # matches it: the result stands on neither alone.
    def merge(records)
      records = records.compact
      return nil if records.empty?

      files = {}
      listed = {}
      records.each do |one|
        one.fetch("files").each { |path, value| files[path] = files.key?(path) && files[path] != value ? "changed while it ran" : value }
        one.fetch("listed").each { |path, value| listed[path] = listed.key?(path) && listed[path] != value ? "changed while it ran" : value }
      end
      { "files" => files.sort.to_h, "listed" => listed.sort.to_h, "globs" => records.flat_map { _1.fetch("globs") }.uniq }
    end

    # What differs between a record and the repository at root now: an
    # empty list when the result still stands.
    def differences(record, root)
      root = File.expand_path(root)
      was, @quiet = @quiet, true
      changed = record.fetch("files").reject { |path, value| state(absolute(root, path)) == value }.keys
      record.fetch("listed").each do |path, value|
        full = absolute(root, path)
        changed << "#{path}/" unless (File.directory?(full) ? listing(Dir.children(full)) : nil) == value
      end
      record.fetch("globs").each do |glob|
        base = glob["base"] && absolute(root, glob["base"])
        pattern = base ? glob["pattern"] : absolute(root, glob["pattern"])
        found = base ? Dir.glob(pattern, glob["flags"], base:) : Dir.glob(pattern, glob["flags"]).map { _1 == root ? "." : _1.delete_prefix("#{root}/") }
        changed << "glob #{glob["pattern"]}" unless listing(found) == glob["found"]
      end
      changed
    ensure
      @quiet = was
    end
  end

  # IO.read and its kin, which File and Pathname reach.
  module Reading
    READ.each do |name|
      define_method(name) do |path = nil, *rest, **options, &block|
        RepositoryInputs.note(path)
        super(path, *rest, **options, &block)
      end
    end
  end

  module Opening
    OPENED.each do |name|
      define_method(name) do |path = nil, *rest, **options, &block|
        RepositoryInputs.note(path)
        super(path, *rest, **options, &block)
      end
    end
  end

  module Asking
    ASKED.each do |name|
      define_method(name) do |path, *rest, **options, &block|
        RepositoryInputs.note(path)
        super(path, *rest, **options, &block)
      end
    end
  end

  module Listing
    LISTED.each do |name|
      define_method(name) do |path, *rest, **options, &block|
        RepositoryInputs.folder(path)
        super(path, *rest, **options, &block)
      end
    end

    %i[exist? empty?].each do |name|
      define_method(name) do |path, *rest, **options, &block|
        RepositoryInputs.note(path)
        super(path, *rest, **options, &block)
      end
    end

    define_method(:glob) do |pattern, flags = 0, *rest, base: nil, **options, &block|
      RepositoryInputs.glob(pattern, base, flags)
      super(pattern, flags, *rest, base:, **options, &block)
    end

    define_method(:[]) do |*patterns, base: nil, **options|
      RepositoryInputs.glob(patterns, base, 0)
      super(*patterns, base:, **options)
    end
  end
end
