# frozen_string_literal: true
# rbs_inline: enabled

require "set"

module Sigfactory
  # Whether code of one class or module, writing an instance variable on
  # self, can be writing on an object that a reader of another class or
  # module reads the variable from. A type of a reader holds what the
  # writers of its variable write, so every write that may land on the
  # reader's object counts, and only a write shown to land elsewhere is
  # left out.
  #
  # One rule for the two places that ask: the builder of the shipped
  # contracts, which reads the library's sources, and the gem, which reads
  # the app's checked code and the facts. Each hands in the hierarchy it
  # knows; this module reads no file and knows neither Prism nor Rails.
  module Receivers
    # What the caller knows of the classes and modules.
    # parents: each class whose superclass is known, with it, or nil where
    # it is Object; a class missing here is unknown. modules: the known
    # modules. mixins: what each class or module includes, prepends, or
    # extends. closed: the classes whose subclasses and mixins are all in
    # this hierarchy, which only a reading of the whole program can say.
    # open: the modules that code outside this hierarchy may mix into
    # something. hosts: what mixes each module in, which `hierarchy` works
    # out from mixins. views: the view classes Rails makes at run time for
    # the controllers and mailers, one each, as subclasses of
    # ActionView::Base with no name, which no class can inherit from.
    Hierarchy = Data.define(
      :parents, #: Hash[String, String?]
      :modules, #: Set[String]
      :mixins, #: Hash[String, Array[String]]
      :closed, #: Set[String]
      :open, #: Set[String]
      :hosts, #: Hash[String, Array[String]]
      :views #: Set[String]
    )

    # The class Rails makes each view class a subclass of.
    VIEW = "ActionView::Base" #: String

    # @rbs parents: Hash[String, String?]
    # @rbs modules: Set[String]
    # @rbs mixins: Hash[String, Array[String]]
    # @rbs closed: Set[String]
    # @rbs open: Set[String]
    # @rbs views: Set[String]
    #: (parents: Hash[String, String?], modules: Set[String], mixins: Hash[String, Array[String]], ?closed: Set[String], ?open: Set[String], ?views: Set[String]) -> Hierarchy
    def self.hierarchy(parents:, modules:, mixins:, closed: Set.new, open: Set.new, views: Set.new)
      hosts = {} #: Hash[String, Array[String]]
      mixins.each { |host, names| names.each { (hosts[_1] ||= []) << host } }
      Hierarchy.new(parents:, modules:, mixins:, closed:, open:, hosts:, views:)
    end

    # The known classes below one class.
    # @rbs hierarchy: Hierarchy
    # @rbs klass: String
    #: (Hierarchy, String) -> Array[String]
    def self.descendants(hierarchy, klass)
      parents = hierarchy.parents
      parents.keys.select { ancestry(parents, _1).first.drop(1).include?(klass) }
    end

    # A class and its ancestors as far as they are known, the first unknown
    # one included, and whether the walk ended above a known root.
    # @rbs parents: Hash[String, String?]
    # @rbs klass: String
    #: (Hash[String, String?], String) -> [Array[String], bool]
    def self.ancestry(parents, klass)
      found = [] #: Array[String]
      at = klass #: String?
      loop do
        name = at or break
        return [found, false] if found.include?(name)

        found << name
        return [found, false] unless parents.key?(name)

        at = parents[name]
      end
      [found, true]
    end

    # Whether a write by code of writer can land on an object that a reader
    # owned by reader reads. A module's code runs on its hosts. Between
    # two classes, single inheritance rules out a shared instance when
    # neither inherits from the other. Where the reader is a module, or a
    # class this hierarchy does not hold, a subclass of the writer can mix
    # it in, so the write is left out only when the writer and every class
    # below it are closed and mix in nothing but known modules that are
    # not the reader. An unknown link keeps the write.
    # @rbs hierarchy: Hierarchy
    # @rbs reader: String
    # @rbs writer: String
    # @rbs seen: Set[String]
    #: (Hierarchy, String, String, ?Set[String]) -> bool
    def self.shared?(hierarchy, reader, writer, seen = Set.new)
      return true if writer == reader

      parents = hierarchy.parents
      # A view object is an instance of its view class, which nothing
      # inherits from, so it is a class of the app's only where that class
      # is ActionView::Base or one of its ancestors. Those are the
      # library's, unless the app opens ActionView::Base and the hierarchy
      # holds its superclass. A module may be mixed into anything.
      if hierarchy.views.include?(writer)
        return true unless parents.key?(reader)

        return ancestry(parents, VIEW).first.include?(reader)
      end
      unless parents.key?(writer)
        return true unless hierarchy.modules.include?(writer) && !hierarchy.open.include?(writer)

        hosts = hierarchy.hosts.fetch(writer, [])
        return true if hosts.empty? || !seen.add?(writer)

        return hosts.any? { shared?(hierarchy, reader, _1, seen.dup) }
      end
      return related?(parents, reader, writer) if parents.key?(reader)

      return true unless hierarchy.closed.include?(writer)

      family = [writer, *descendants(hierarchy, writer)]
      !family.all? { hierarchy.closed.include?(_1) && clear?(hierarchy, _1, reader) }
    end

    # Whether one class inherits from the other, or a link between them is
    # unknown.
    # @rbs parents: Hash[String, String?]
    # @rbs reader: String
    # @rbs writer: String
    #: (Hash[String, String?], String, String) -> bool
    def self.related?(parents, reader, writer)
      down, rooted_down = ancestry(parents, reader)
      up, rooted_up = ancestry(parents, writer)
      down.include?(writer) || up.include?(reader) || !rooted_down || !rooted_up
    end

    # Whether a class's whole ancestry is known and holds neither the
    # reader nor a module that is not known.
    # @rbs hierarchy: Hierarchy
    # @rbs klass: String
    # @rbs reader: String
    #: (Hierarchy, String, String) -> bool
    def self.clear?(hierarchy, klass, reader)
      names, rooted = ancestry(hierarchy.parents, klass)
      rooted && !names.include?(reader) && names.all? { known_modules?(hierarchy, hierarchy.mixins.fetch(_1, []), reader, Set.new) }
    end

    # @rbs hierarchy: Hierarchy
    # @rbs names: Array[String]
    # @rbs reader: String
    # @rbs seen: Set[String]
    #: (Hierarchy, Array[String], String, Set[String]) -> bool
    def self.known_modules?(hierarchy, names, reader, seen)
      names.all? do |name|
        next false if name == reader || !hierarchy.modules.include?(name)
        next true unless seen.add?(name)

        known_modules?(hierarchy, hierarchy.mixins.fetch(name, []), reader, seen)
      end
    end
  end
end
