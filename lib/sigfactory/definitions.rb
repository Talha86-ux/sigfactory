# frozen_string_literal: true
# rbs_inline: enabled

require_relative "bodies"

module Sigfactory
  # Says, inside a booted app, what the app holds of each method of a
  # library that a shipped contract stands on: the body the def has in the
  # gem of the app's bundle, as a digest, and whether that def is the one
  # Ruby runs. A digest says what the file holds; Ruby can still run
  # another body under the same name, from a module prepended to the owner
  # or from a file that opens the class again. So the owner is asked.
  #
  # The check is about the owner alone. A class between a receiver and the
  # owner that defines the name again is a question of that class, which
  # the facts answer where the class is the app's.
  #
  # Reflect loads this file, and through it Bodies and TreeDigest, only
  # when the request names a method: they need Prism, which every Ruby
  # sigfactory runs on ships, and an app no contract speaks of boots as it
  # did without them. It writes no absolute path into an answer: a gem's
  # folder is another one on each machine.
  module Definitions
    # A key of Bodies: the nesting, whether the def is in `class << self`,
    # `#` or `.`, the name, and the place among the defs of that name.
    KEY = /\A((?:[A-Z]\w*)(?:::[A-Z]\w*)*)(::<<self)?([#.])(.+?)(?:@\d+)?\z/ #: Regexp

    # One answer per asked method, in the order asked. asked is the
    # request's list: the gem, the path in it, and the keys. root is the
    # app's folder, which a file of the app is named from, and specs the
    # gems of the bundle by name.
    # @rbs asked: Array[Hash[String, untyped]]
    # @rbs root: String
    # @rbs specs: Hash[String, untyped]
    #: (Array[Hash[String, untyped]], String, ?Hash[String, untyped]) -> Array[Hash[Symbol, untyped]]
    def self.read(asked, root, specs = Gem.loaded_specs)
      asked.flat_map do |row|
        name = row.fetch("gem") #: String
        path = row.fetch("path") #: String
        spec = specs[name]
        file = spec && real(File.join(spec.full_gem_path, path))
        source = file && File.file?(file) ? File.read(file) : nil
        row.fetch("keys").map do |key|
          digest, state, detail = answer(key, file, source, root, spec ? "the gem has no such file" : "the bundle has no such gem")
          { gem: name, version: spec&.version&.to_s, path: path, key: key, digest: digest, state: state, detail: detail }
        end
      end
    end

    # @rbs key: String
    # @rbs file: String?
    # @rbs source: String?
    # @rbs root: String
    # @rbs lacking: String
    #: (String, String?, String?, String, String) -> [String?, String, String?]
    def self.answer(key, file, source, root, lacking)
      return [nil, "missing", lacking] unless file && source

      listed = Bodies.of(source).find { _1.key == key } or return [nil, "missing", "the file has no such def"]
      digest = listed.digest or return [nil, "unread", listed.reason]
      state, detail = running(key, file, source, root)
      [digest, state, detail]
    end

    # Whether the def with this key in this file is what its owner answers
    # the name with.
    # @rbs key: String
    # @rbs file: String
    # @rbs source: String
    # @rbs root: String
    #: (String, String, String, String) -> [String, String?]
    def self.running(key, file, source, root)
      match = KEY.match(key) or return ["unsettled", "the nesting names no class or module"]
      owner = constant(match[1].to_s) or return ["unloaded", "the app cannot load #{match[1]}"]
      target = owner
      target = owner.singleton_class if match[2] || match[3] == "."
      active = begin
        target.instance_method(match[4].to_s.to_sym)
      rescue NameError
        return ["displaced", "#{match[1]} does not answer the name"]
      end
      at, line = active.source_location
      unless active.owner == target
        ancestors = target.ancestors
        first = ancestors.index(active.owner)
        # Module#name, not the owner's own: a module can define name, and
        # one with none must not put an address into the facts.
        named = Module.instance_method(:name).bind_call(active.owner) || "a module with no name"
        return ["displaced", "#{named} is prepended and answers first"] if first && first < ancestors.index(target)

        return ["unsettled", "#{match[1]} does not define the name itself"]
      end
      return ["displaced", "defined again in #{place(at, root)}"] unless at && real(at) == file

      found = Bodies.around(source, line)
      return ["displaced", "defined again by something that is not a def of the name"] unless found && found.key.sub(/@\d+\z/, "") == key.sub(/@\d+\z/, "")
      return ["displaced", "#{found.key} answers"] unless found.key == key

      ["active", nil]
    end

    # The class or module a name is bound to. The lookup may load it, as
    # the app's first use of the name would, and a hook that changes the
    # owner when it loads has then run.
    # @rbs name: String
    #: (String) -> untyped
    def self.constant(name)
      found = Object.const_get(name)
      found if found.is_a?(Module)
    rescue NameError, LoadError
      nil
    end

    # @rbs path: String
    #: (String) -> String?
    def self.real(path)
      File.realpath(path)
    rescue SystemCallError
      nil
    end

    # A file as an answer names it: from the app's folder, by its gem, or
    # by its name alone.
    # @rbs file: String?
    # @rbs root: String
    #: (String?, String) -> String
    def self.place(file, root)
      return "no Ruby source" unless file

      full = real(file) || file
      return full.delete_prefix("#{root}/") if full.start_with?("#{root}/")

      Gem.loaded_specs.each_value do |spec|
        folder = real(spec.full_gem_path) or next
        return "#{spec.name}/#{full.delete_prefix("#{folder}/")}" if full.start_with?("#{folder}/")
      end
      File.basename(full)
    end
  end
end
