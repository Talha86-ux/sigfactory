# frozen_string_literal: true

# Which test files may read the installed RBS collection of
# test/fixture/collection. CI's collection job installs it and runs only
# these files (`bin/test --collection`); every other test runs the same
# with or without it, so the test job, which has none, covers it. A file
# counts when its code names the collection: Shop::Collection, or a
# `collection:` argument. The helpers that reach the installed
# collection (Shop::Collection.name_in and .require!) call `reached!`,
# which raises for a test written in a file the rule leaves out, so the
# rule cannot drop a test silently.
module CollectionReaders
  ROOT = File.expand_path(__dir__) #: String
  NAMES = /\bCollection(\.|::)|\bcollection:/ #: Regexp

  # @rbs path: String
  #: (String) -> bool
  def self.reads?(path) = NAMES.match?(File.read(path, encoding: "UTF-8"))

  #: () -> Array[String]
  def self.files = Dir[File.join(ROOT, "**/*_test.rb")].reject { _1.include?("/fixture/") }.select { reads?(_1) }.sort

  # The test that runs now is the outermost frame in a test file: the test
  # method, or its setup, whatever helpers it went through.
  #: () -> void
  def self.reached!
    frame = caller_locations.reverse.find { |location| (path = location.absolute_path) && path.start_with?(ROOT) && path.end_with?("_test.rb") && !path.include?("/fixture/") }
    return unless frame

    path = frame.absolute_path.to_s
    return if reads?(path)

    raise "#{path} reaches the installed RBS collection but its code never names Shop::Collection or a collection: argument, so `bin/test --collection` leaves it out"
  end
end
