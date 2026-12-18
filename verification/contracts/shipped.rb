# frozen_string_literal: true

# Builds lib/sigfactory/contracts.json, the contracts the gem ships, from
# the `gives` of the contract folders. Each `gives` becomes one shipped
# contract, so a premise that does not hold in an app withholds the one
# method it is about and no other.
#
#   ruby verification/contracts/shipped.rb [--check] [--cache DIR]
#
# A premise is a method that `by:` names, with the bodies that someone
# read against its claim (metrics/premises.lock.json). A member is the
# method that `gives` names, with the shape of its def in the shop's
# locked source, which `--cache DIR` holds (dependencies/cache_shop.rb
# fills it). The type is the contract's own text: the pipeline writes and
# probes the same constant, so the builder does not compare texts.
#
# Boundary: this file is the one writer of the shipped file. It reads the
# contract folders, the reviewed list, and the shop's locked gems, and
# changes none of them: a method that is not on the list is refused, and
# never added to make the build pass.

require "json"
require "rbs"
require_relative "contracts"
require_relative "../dependencies/locked_files"
require_relative "../../lib/sigfactory/bodies"
require_relative "../dependencies/inventory"
require_relative "../../lib/sigfactory/contracts"
require_relative "../../lib/sigfactory/facts"
require_relative "../../lib/sigfactory/reflect"
require_relative "../../lib/sigfactory/outline"
require_relative "../../lib/sigfactory/signatures"
require_relative "../../lib/sigfactory/receivers"

module Contracts
  module Shipped
    FILE = Sigfactory::Contracts::FILE
    LOCK = File.expand_path("../../test/fixture/shop/Gemfile.lock", __dir__)
    COMMAND = "ruby verification/contracts/shipped.rb --cache DIR"
    ARCHIVES = "ruby verification/dependencies/reviewed_archives.rb DIR"

    class Refused < StandardError; end

    # The text of the shipped file for the contracts under root. reviewed
    # is the parsed reviewed list; cache is read only when a contract
    # gives a type. members, by `Owner#name` (with ` for <expansion>` for
    # a partial one), stands in for the read of the
    # locked source where no cache is at hand, as in a plain checkout: the
    # rest of the file is still built from the folders and the list.
    # guarded, by contract name, stands in the same way for the contract of
    # a guard, whose lines are read from the archives.
    def self.text(root: Contracts::ROOT, reviewed: JSON.parse(File.read(MethodDigests::LOCK)), lock: File.read(LOCK), cache: nil, members: nil, guarded: nil)
      form = reviewed.dig("form", "name")
      raise Refused, "the reviewed list holds digests of the form #{form.inspect}, and the gem reads #{Sigfactory::TreeDigest.form_name}" unless form == Sigfactory::TreeDigest.form_name

      given = {}
      throughs = {}
      contracts = Contracts.all(root).flat_map do |folder|
        rows = folder.implementation.gives
        next [] if rows.empty? && folder.implementation.guards.empty?
        raise Refused, "#{folder.folder}: a contract under shapes/ stands on no gem, so it gives no type" unless folder.gem

        sources = nil
        rows.map do |row|
          method = row.fetch(:method)
          # Partial members of one method are told apart by their values.
          label = row[:partial] ? "#{method} for #{row.fetch(:expands)}" : method
          # Two types for one method would make the one an app gets depend
          # on the order of the file, and the gem refuses such a file.
          raise Refused, "#{folder.name} gives #{label}, which #{given[label]} gives already" if given[label]

          given[label] = folder.name
          throughs[method] = row[:through] if row[:through]
          type(folder, row)
          premises = row.fetch(:by).map { premise(folder, _1, reviewed) }
          # The type and what it stands on are the contract's own, also where the rest of the
          # member stands in.
          typed = members&.fetch(label) do
            raise Refused, "the committed file has no member of #{label}: run `#{COMMAND}`"
          end&.with(type: row.fetch(:type), by: row.fetch(:by))
          typed ||= if row[:generator]
                      generated(folder, row, reviewed, cache)
                    else
                      member(folder, row, sources ||= locked(folder, lock, cache, reviewed), lock, cache)
                    end
          typed = typed.with(calls: row.fetch(:calls, []))
          Sigfactory::Contracts::Contract.new(name: "#{folder.gem}/#{folder.name}: #{label}", premises:, typed: [typed], guards: [], assumed: assumed(folder) + row.fetch(:assumes, []))
        end
      end
      contracts += Contracts.all(root).flat_map do |folder|
        folder.implementation.guards.map do |row|
          name = "#{folder.gem}/#{folder.name}: guard #{row.fetch(:method)}"
          next guarded(folder, row, reviewed, cache) unless guarded

          guarded.fetch(name) { raise Refused, "the committed file has no contract #{name}: run `#{COMMAND}`" }
        end
      end
      # Unlike a return type this is one rule about the values a lookup
      # takes. Its premises include the cached and uncached paths.
      contracts += Contracts.all(root).filter_map do |folder|
        next unless folder.implementation.string_ids?

        by = stood(folder).flat_map { |_, _, markers| markers.map { _1.partition(": ").first } }.uniq
        raise Refused, "#{folder.name}: no cast to check" if by.empty? || !folder.gem

        Sigfactory::Contracts::Contract.new(name: "#{folder.gem}/#{folder.name}: string ids", premises: by.map { premise(folder, _1, reviewed) },
                                            typed: [], guards: [], assumed: assumed(folder), string_ids: true)
      end
      # A method that forwards needs no file of the lock: what the app holds
      # of it is its reviewed body, and nothing else is written from it.
      contracts += Contracts.all(root).flat_map do |folder|
        folder.implementation.forwards.map do |row|
          method = row.fetch(:method)
          raise Refused, "#{folder.folder}: a contract under shapes/ stands on no gem, so it forwards nothing" unless folder.gem

          premises = row.fetch(:by).map { premise(folder, _1, reviewed) }
          Sigfactory::Contracts::Contract.new(name: "#{folder.gem}/#{folder.name}: forwards #{method}", premises:, typed: [], guards: [], assumed: assumed(folder),
                                              forwards: [method])
        end
      end
      # The checker reads these modules from the test bundle. The
      # contract only decides which groups get them.
      contracts += Contracts.all(root).flat_map do |folder|
        folder.implementation.spec_groups.map do |row|
          raise Refused, "#{folder.folder}: only a gem can configure spec groups" unless folder.gem

          premises = row.fetch(:by).map { premise(folder, _1, reviewed) }
          Sigfactory::Contracts::Contract.new(name: "#{folder.gem}/#{folder.name}", premises:, typed: [], guards: [],
            assumed: assumed(folder), spec_shared: row.fetch(:shared), spec_groups: row.fetch(:groups), spec_folders: row.fetch(:folders))
        end
      end
      # A method that renders a partial needs no file of the lock either.
      contracts += Contracts.all(root).flat_map do |folder|
        folder.implementation.renders.map do |row|
          method = row.fetch(:method)
          raise Refused, "#{folder.folder}: a contract under shapes/ stands on no gem, so it renders nothing" unless folder.gem

          bodies = row.fetch(:bodies)
          premises = row.fetch(:by).map do |name|
            held = premise(folder, name, reviewed)
            next held unless bodies.key?(name)

            digest = bodies.fetch(name)
            raise Refused, "#{folder.name}: nobody reviewed #{digest} of #{name}" unless held.bodies.include?(digest)

            held.with(bodies: [digest])
          end
          label = "#{folder.gem}/#{folder.name}: renders #{method}"
          label += " through #{bodies.values.join(", ")}" unless bodies.empty?
          Sigfactory::Contracts::Contract.new(name: label, premises:, typed: [], guards: [], assumed: assumed(folder), renders: [method])
        end
      end
      # A method that writes a column needs no file of the lock either.
      contracts += Contracts.all(root).flat_map do |folder|
        folder.implementation.writes.map do |row|
          method = row.fetch(:method)
          raise Refused, "#{folder.folder}: a contract under shapes/ stands on no gem, so it writes nothing" unless folder.gem

          premises = row.fetch(:by).map { premise(folder, _1, reviewed) }
          Sigfactory::Contracts::Contract.new(name: "#{folder.gem}/#{folder.name}: writes #{method}", premises:, typed: [], guards: [], assumed: assumed(folder),
                                              writes: [method])
        end
      end
      # A rule of a library's test classes gives no type either.
      %i[helper_tests routed_tests].each do |word|
        contracts += Contracts.all(root).flat_map do |folder|
          folder.implementation.public_send(word).map do |row|
            klass = row.fetch(:class)
            raise Refused, "#{folder.folder}: a contract under shapes/ stands on no gem, so it gives no test rule" unless folder.gem

            premises = row.fetch(:by).map { premise(folder, _1, reviewed) }
            Sigfactory::Contracts::Contract.new(name: "#{folder.gem}/#{folder.name}: #{word.to_s.tr('_', ' ')} #{klass}", premises:, typed: [], guards: [], assumed: assumed(folder),
                                                word => [klass])
          end
        end
      end
      # A name a library answers in method_missing has no def of its own.
      contracts += Contracts.all(root).flat_map do |folder|
        folder.implementation.answers.map do |row|
          raise Refused, "#{folder.folder}: a contract under shapes/ stands on no gem, so it answers no name" unless folder.gem

          method = row.fetch(:method)
          type(folder, row)
          premises = row.fetch(:by).map { premise(folder, _1, reviewed) }
          owner, name = method.split("#", 2)
          answered = Sigfactory::Contracts::Answered.new(owner:, name:, type: row.fetch(:type), answered_by: row.fetch(:answered_by), enabled_by: row[:enabled_by], reads: row.fetch(:reads), forwards_to: row.fetch(:forwards_to), on_include: row.fetch(:on_include),
                                                         required: row[:required], expands: row[:expands], by: row.fetch(:by), untyped: row[:untyped],
                                                         overridden_by: row.fetch(:overridden_by))
          Sigfactory::Contracts::Contract.new(name: "#{folder.gem}/#{folder.name}: answers #{method}", premises:, typed: [], guards: [], assumed: assumed(folder), answered: [answered])
        end
      end
      Sigfactory::Contracts.dump(through(contracts, throughs))
    end

    # A member that reads its variable through a reader gets the reader's
    # variable and writers, which the reader's row alone works out.
    def self.through(contracts, throughs)
      readers = contracts.flat_map(&:typed).to_h { ["#{_1.owner}##{_1.name}", _1] }
      contracts.map do |contract|
        typed = contract.typed.map do |member|
          name = throughs["#{member.owner}##{member.name}"] or next member
          reader = readers[name]
          raise Refused, "#{contract.name} gives #{member.owner}##{member.name} through #{name}, which no contract gives as a reader with reads:" unless reader&.reads

          member.with(reaches: reader.reads, writers: reader.writers)
        end
        contract.with(typed:)
      end
    end

    # Each file the contract stands on, its parts' too, as [gem, path, markers].
    def self.stood(folder)
      contract = folder.implementation
      [contract.premises, *contract.parts.values].flat_map do |held|
        held.flat_map { |gem, files| files.map { |path, markers| [gem, path, markers] } }
      end
    end

    # The type parses as one RBS method type, and each class, module,
    # interface, and alias it names is named from the root.
    # A type made for each value of the app holds the values as %{key}, so
    # a name stands in for each while it is parsed.
    def self.type(folder, row)
      keys = [row.fetch(:method), row.fetch(:type), row[:keeps].to_s].join.scan(/%\{(\w+)\}/).flatten.uniq
      # An expansion the app is not asked for is refused where the member
      # is made, with what to name instead.
      fills = row[:expands] ? Sigfactory::Reflect::EXPANSION_FILLS.merge(Sigfactory::Contracts::CHECKED_EXPANSIONS).fetch(row[:expands], keys) : []
      unknown = keys - fills
      raise Refused, "#{folder.name} gives #{row.fetch(:method)} a name or type that holds %{#{unknown.join('}, %{')}}, which no value of #{row[:expands] || "the app"} fills" unless unknown.empty?
      if (expands = row[:expands]) && !Sigfactory::Reflect::EXPANSIONS.key?(expands) && !Sigfactory::Contracts::CHECKED_EXPANSIONS.key?(expands)
        raise Refused, "#{folder.name} gives #{row.fetch(:method)} for the values of #{expands}, which the app is not asked for: name one of #{Sigfactory::Reflect::EXPANSIONS.keys.join(', ')}"
      end

      parsed = RBS::Parser.parse_method_type(format(row.fetch(:type), **STAND_INS))
      raise Refused, "#{folder.name} gives #{row.fetch(:method)} the type #{row.fetch(:type).inspect}, which is no RBS method type" unless parsed

      relative = []
      walk = lambda do |type|
        relative << type.name.to_s if type.respond_to?(:name) && type.name.is_a?(RBS::TypeName) && !type.name.absolute?
        type.each_type { walk.(_1) } if type.respond_to?(:each_type)
      end
      parsed.type_params.each { walk.(_1.upper_bound) if _1.upper_bound }
      parsed.each_type { walk.(_1) }
      parsed.block&.type&.each_type { walk.(_1) }
      return if relative.empty?

      raise Refused, "#{folder.name} gives #{row.fetch(:method)} a type that names #{relative.uniq.join(', ')} not from the root: write ::Name, so the type reads the same wherever it is written"
    rescue RBS::ParsingError => e
      raise Refused, "#{folder.name} gives #{row.fetch(:method)} the type #{row.fetch(:type).inspect}, which is no RBS method type (#{e.message.lines.first.chomp})"
    end

    # A name of each kind for each value an app fills a type with, so that
    # the type parses.
    STAND_INS = { scope: "scope", model: "Model", listed: "Listed", singular: "singular", application: "Application", accessor: "accessor", names: ":name",
                  statement: "statement", definition: "Definition", table: "Table", strategy: "strategy" }.freeze

    # The member of the methods that one def of the library makes for each
    # value the app holds. Its evidence is the generator's reviewed body:
    # the body is read from each archive in the cache at the version the
    # reviewed list names, and stands only where its digest is the one
    # someone read. The def line that makes the method is found once in
    # that body. The shop's lock is not read, since the gem may not be in
    # it.
    def self.generated(folder, row, reviewed, cache)
      method = row.fetch(:method)
      owner, name = method.split("#", 2)
      generator = row.fetch(:generator)
      expands = row.fetch(:expands)
      raise Refused, "#{folder.name} gives #{method}, which #{generator} makes: the generator's body is read from its archives, so run `#{COMMAND}` after `#{ARCHIVES}`" unless cache

      premise, read = generator_bodies(folder, method, generator, reviewed, cache)
      text = row.fetch(:defined_by)
      keeps = row[:keeps]
      # The made method is text the generator evaluates, where a value of
      # the app stands as an interpolation, such as `@current_#{mapping}`.
      kept = keeps && /#{Regexp.escape(keeps).gsub(/%\\{\w+\\}/, '#\{\w+\}')}\s*(?:\|\||&&)?=[^=]/
      read.each do |id, source, body|
        held = source.lines[(body.first - 1)..(body.last - 1)]
        lines = held.count { _1.strip == text }
        raise Refused, "#{folder.name} gives #{method}, made by the line #{text.inspect}, which #{id} #{premise.path} holds #{lines} times in #{generator}: name a line it holds once" unless lines == 1
        raise Refused, "#{folder.name} gives #{method}, which keeps its value in #{keeps}, and #{generator} in #{id} #{premise.path} writes no such variable" if kept && held.none? { kept.match?(_1) }
      end
      Sigfactory::Contracts::Member.new(owner:, name:, gem: premise.gem, path: premise.path, shape: row.fetch(:shape), type: row.fetch(:type),
                                        defined_by: nil, statement: text, reads: nil, reaches: keeps, writers: [], generator: premise.key, expands:, by: row.fetch(:by),
                                        partial: row.fetch(:partial, false))
    end

    # The premise of the generator and, from each archive in the cache at
    # a version the reviewed list names, its source and its def where the
    # def's digest is the reviewed one.
    def self.generator_bodies(folder, method, generator, reviewed, cache)
      premise = premise(folder, generator, reviewed)
      bodies = reviewed.fetch("#{premise.gem} #{premise.path} #{premise.key}").fetch("reviewed")
      read = bodies.filter_map do |digest, id|
        source = archived(cache, id, premise.path)
        body = source && Sigfactory::Bodies.of(source).find { _1.key == premise.key }
        [id, source, body] if body&.digest == digest
      end
      if read.empty?
        raise Refused, "#{folder.name} gives #{method}, which #{generator} makes, and no archive in the cache holds a body of it that someone read " \
                       "(#{bodies.values.sort.join(', ')}): run `#{ARCHIVES}`"
      end
      [premise, read]
    end

    # The text of one file of the archive of id in the cache, or nil.
    def self.archived(cache, id, path)
      file = File.join(cache, "#{id}.gem")
      return unless File.file?(file)

      source = nil
      Inventory.sources(file) { |name, entry| source = entry.read if name == path }
      source
    end

    # The values a premise stands on that no def holds, by the name the gem
    # reads them with (Sigfactory::Definitions::VALUES): the file, and the
    # line the value is written on. The builder finds the line once in the
    # file of each version of the gem that the reviewed list names for a
    # def of that file, and the premise holds the digest of the lambda that
    # starts there. So the line is read where the claim is written, as a
    # reviewed body is.
    VALUES = {
      "ActionController process_action terminator" => {
        gem: "actionpack", path: "lib/abstract_controller/callbacks.rb",
        line: "terminator: ->(controller, result_lambda) { result_lambda.call; controller.performed? },"
      }
    }.freeze

    def self.value(folder, name, reviewed, cache)
      held = VALUES.fetch(name) { raise Refused, "#{folder.name} stands on the value #{name.inspect}, which the gem does not read: name one of #{VALUES.keys.join(', ')}" }
      gem, path, line = held.values_at(:gem, :path, :line)
      ids = reviewed.filter_map { |key, entry| entry["reviewed"]&.values if key.start_with?("#{gem} #{path} ") }.flatten.uniq.sort
      raise Refused, "#{folder.name} stands on the value #{name.inspect}, and the reviewed list holds no def of #{gem} #{path}" if ids.empty?

      bodies = ids.map do |id|
        source = archived(cache, id, path) or raise Refused, "#{folder.name} stands on the value #{name.inspect}, and the cache has no #{id}: run `#{ARCHIVES}`"
        at = source.lines.each_index.select { source.lines[_1].strip == line }
        raise Refused, "#{folder.name} stands on the value #{name.inspect}, written as #{line.inspect}, which #{id} #{path} holds #{at.size} times: it must hold it once" unless at.size == 1

        Sigfactory::Bodies.lambda_at(source, at.first + 1) or raise Refused, "#{folder.name} stands on the value #{name.inspect}, and #{id} #{path}:#{at.first + 1} starts no one lambda"
      end
      Sigfactory::Contracts::Premise.new(gem:, path:, key: name, bodies: bodies.uniq.sort)
    end

    # The contract of one guard: the guard, made by the generator for each
    # value of its expansion, with the premises of every method and value
    # its claim stands on. The def lines of the callback, the reader, and
    # the test are found once in each reviewed body of the generator, and
    # the reader's line writes the variable it keeps its value in.
    def self.guarded(folder, row, reviewed, cache)
      method = row.fetch(:method)
      owner, callback = method.split("#", 2)
      raise Refused, "#{folder.name} guards #{method}, which #{row[:generator]} makes: the generator's body is read from its archives, so run `#{COMMAND}` after `#{ARCHIVES}`" unless cache

      type(folder, { method:, type: row.fetch(:type), keeps: row[:keeps], expands: row.fetch(:expands) })
      premise, read = generator_bodies(folder, method, row.fetch(:generator), reviewed, cache)
      keeps = row[:keeps]
      kept = keeps && /#{Regexp.escape(keeps).gsub(/%\\{\w+\\}/, '#\{\w+\}')}\s*(?:\|\||&&)?=[^=]/
      read.each do |id, source, body|
        held = source.lines[(body.first - 1)..(body.last - 1)]
        row.fetch(:defined_by).each do |role, text|
          lines = held.count { _1.strip == text }
          raise Refused, "#{folder.name} guards #{method}, whose #{role} the line #{text.inspect} makes, which #{id} #{premise.path} holds #{lines} times in #{row[:generator]}: name a line it holds once" unless lines == 1
        end
        raise Refused, "#{folder.name} guards #{method}, whose reader keeps its value in #{keeps}, and #{row[:generator]} in #{id} #{premise.path} writes no such variable" if kept && held.none? { kept.match?(_1) }
      end
      premises = row.fetch(:by).map { premise(folder, _1, reviewed) } + row.fetch(:values).map { value(folder, _1, reviewed, cache) }
      guard = Sigfactory::Contracts::Guard.new(owner:, gem: premise.gem, path: premise.path, callback:, callback_shape: row.fetch(:shape), reader: row.fetch(:reader),
                                               test: row.fetch(:test), type: row.fetch(:type), clears: row.fetch(:clears), calls: row.fetch(:calls), kept: keeps,
                                               generator: premise.key, expands: row.fetch(:expands))
      Sigfactory::Contracts::Contract.new(name: "#{folder.gem}/#{folder.name}: guard #{method}", premises:, typed: [], guards: [guard], assumed: assumed(folder))
    end

    # The premise of one `by:` method: its reviewed bodies, in a file the
    # contract stands on.
    def self.premise(folder, method, reviewed)
      found = stood(folder).map { |gem, path, _| [gem, path, "#{gem} #{path} #{method}@0"] }.uniq.select { reviewed.key?(_3) }
      if found.empty?
        files = stood(folder).map { "#{_1} #{_2}" }.uniq.join(", ")
        raise Refused, "#{folder.name} stands by #{method}, and the reviewed list holds no body of it in a file the contract stands on (#{files}). " \
                       "Read its body and put it on the list with `ruby verification/dependencies/method_review.rb accept LOCK CACHE KEY --claim TEXT --note TEXT`"
      end
      raise Refused, "#{folder.name} stands by #{method}, which the reviewed list holds in #{found.map { "#{_1} #{_2}" }.join(' and ')}: name one" if found.size > 1

      gem, path, key = found.first
      entry = reviewed.fetch(key)
      claim = entry["claim"].to_s
      raise Refused, "#{folder.name} stands by #{method}, whose entry has no claim. Write it with `ruby verification/dependencies/method_review.rb claim #{key.inspect} TEXT`" if claim.strip.empty?

      bodies = (entry["reviewed"] || {}).keys.sort
      raise Refused, "#{folder.name} stands by #{method}, and nobody read a body of it" if bodies.empty?

      Sigfactory::Contracts::Premise.new(gem:, path:, key: "#{method}@0", bodies:, where_loaded: folder.implementation.where_loaded.include?(path),
                                         where_written: sometimes(folder).include?("#{path} #{method}"))
    end

    # Each method, as "path Owner#name", whose lines only some locks the
    # contract stands on hold: one that a part names, or one path of a
    # marker that is a choice of paths, and no marker that every lock
    # holds. A lock that takes one path may lack a method of another, as
    # a newer version of the gem lacks a def that it no longer needs, so a
    # premise on such a method holds where the gem's file has no def of it.
    def self.sometimes(folder)
      contract = folder.implementation
      named = ->(texts) { texts.filter_map { _1.is_a?(String) && _1[/\A[^\s:]+(?:::[^\s:]+)*[#.][^\s:]+(?=: )/] } }
      always = Set.new
      some = Set.new
      contract.premises.each_value do |files|
        files.each do |path, markers|
          markers.each do |marker|
            paths = marker.is_a?(Array) && marker.first.is_a?(Array) ? marker.map { named.(_1) } : [named.(Array(marker))]
            paths.reduce(:&).each { always << "#{path} #{_1}" }
            paths.flatten.each { some << "#{path} #{_1}" }
          end
        end
      end
      contract.parts.each_value do |held|
        held.each_value { |files| files.each { |path, markers| named.(markers.flatten).each { some << "#{path} #{_1}" } } }
      end
      some - always
    end

    # The shop's locked source of each file the contract stands on, by
    # gem and path, as the pipeline reads it.
    def self.locked(folder, lock, cache, reviewed)
      raise Refused, "#{folder.name} gives a type, and its member is read from the shop's locked gems: " \
                     "fill a cache with `ruby verification/dependencies/cache_shop.rb DIR` and run `#{COMMAND}`" unless cache

      # A part whose lines the shop's lock does not hold has no member to
      # read here: the pipeline leaves it out on this lock as well.
      contract = folder.implementation
      parts = contract.parts.values.select { |held| LockedFiles.evidence(lock, cache, files: held) }
      files = {}
      [contract.premises, *parts].each do |held|
        held.each { |gem, paths| paths.each { |path, markers| ((files[gem] ||= {})[path] ||= []).concat(markers) } }
      end
      locked = Inventory.packages(lock, cache).map { _1[:name] }
      absent = files.keys - locked
      unless absent.empty?
        raise Refused, "#{folder.name} stands on #{absent.join(', ')}, which the shop's lock lacks, and on #{(files.keys & locked).join(', ')}, which it holds: stand on one or the other" unless absent == files.keys

        return archived_files(folder, files, reviewed, cache)
      end
      read = {}
      by_path = stood(folder).to_h { |gem, path, _| [path, gem] }
      evidence = LockedFiles.evidence(lock, cache, files:) do |path, source|
        read[[by_path.fetch(path), path]] = source
        {}
      end
      raise Refused, "#{folder.name}: the shop's lock does not hold the lines the contract stands on, so no member can be read from it" unless evidence

      read
    end

    # The source of each file the contract stands on, for a gem the shop's
    # lock lacks, such as a parser library no Rails app needs: read from
    # the archive of each version the reviewed list names for a def of the
    # file, as a generator's body is. Every version must hold every
    # marker, and give the one text, so the member's shape is not a pick
    # among versions.
    def self.archived_files(folder, files, reviewed, cache)
      files.each_with_object({}) do |(gem, paths), read|
        paths.each do |path, markers|
          ids = reviewed.filter_map { |key, entry| entry["reviewed"]&.values if key.start_with?("#{gem} #{path} ") }.flatten.uniq.sort
          raise Refused, "#{folder.name} stands on #{gem} #{path}, which the shop's lock lacks, and the reviewed list holds no def of it to name a version" if ids.empty?

          texts = ids.map do |id|
            source = archived(cache, id, path) or raise Refused, "#{folder.name} stands on #{gem} #{path}, and the cache has no #{id}: run `#{ARCHIVES}`"
            missing = markers.reject { |marker| Array(marker).any? { MethodDigests.find(source, _1) } }
            raise Refused, "#{folder.name}: #{id} #{path} does not hold #{missing.map(&:inspect).join(', ')}" unless missing.empty?

            source
          end
          raise Refused, "#{folder.name} stands on #{gem} #{path}, whose text differs among #{ids.join(', ')}: the member is read from one text" unless texts.uniq.size == 1

          read[[gem, path]] = texts.first
        end
      end
    end

    # The member that `gives` names: the def of the method in a file the
    # contract stands on, with its parameters as an untyped skeleton
    # writes them.
    def self.member(folder, row, sources, lock, cache)
      return reader(folder, row, sources, lock, cache) if row[:reads]
      return defined_by(folder, row, sources) if row[:defined_by]

      method = row.fetch(:method)
      owner, name = method.split("#", 2)
      # A method of the object, as `Rails::<<self#application`, is a
      # singleton def of the module the outline names. A class made for
      # each value answers with an instance def of its module.
      answered_by = row[:answered_by]
      written_in = answered_by || owner.delete_suffix("::<<self")
      singleton = !answered_by && written_in != owner
      held = "#{answered_by ? "#{answered_by}##{name}" : method}@0"
      # `def self.name` keys its body `Owner.name`, and a def in
      # `class << self` keys it `Owner::<<self#name`: both are the method.
      bodies = [held, *("#{written_in}.#{name}@0" if singleton)]
      found = sources.filter_map do |(gem, path), source|
        written = Sigfactory::Outline.of(source).find { _1.name == written_in }&.defined_methods&.find { _1.singleton == singleton && _1.name == name }
        next unless written

        [gem, path, written, Sigfactory::Bodies.of(source).any? { bodies.include?(_1.key) }]
      end
      raise Refused, "#{folder.name} gives #{method}, and no file it stands on in the shop's lock defines it" if found.empty?
      raise Refused, "#{folder.name} gives #{method}, which #{found.map { _2 }.join(' and ')} define: stand on one" if found.size > 1

      gem, path, written, body = found.first
      # A reader that attr_reader or attr_internal makes has no body to
      # compare, so what an app holds of it cannot be checked yet.
      raise Refused, "#{folder.name} gives #{method}, which #{path} defines with no def: name the statement that defines it with defined_by: and shape:, or the variable an attribute reader reads with reads:" unless body

      keeps = row[:keeps]
      if keeps && Sigfactory::Outline.writes_on(sources.fetch([gem, path]), [keeps]).empty?
        raise Refused, "#{folder.name} gives #{method}, which keeps its value in #{keeps}, and #{path} writes no #{keeps}"
      end
      # A writer of the kept variable that an accessor makes has no body
      # to read, so the file has to hold the accessor that makes it.
      row.fetch(:writers).each do |writer|
        next if row.fetch(:by).any? { _1.end_with?("##{writer}") }

        made = sources.fetch([gem, path]).match?(/^\s*attr_(?:writer|accessor)\b[^\n]*:#{Regexp.escape(writer.delete_suffix('='))}\b/)
        raise Refused, "#{folder.name} gives #{method} with the writer #{writer}, and #{path} has no attr_writer or attr_accessor that makes it" unless made
      end
      Sigfactory::Contracts::Member.new(owner:, name:, gem:, path:, shape: Sigfactory::Signatures.parameters(written.parameters), type: row.fetch(:type),
                                        defined_by: nil, statement: nil, reads: nil, reaches: keeps, writers: row.fetch(:writers), generator: nil, expands: row[:expands],
                                        answered_by:, by: row.fetch(:by), registry: row[:registry])
    end

    # The calls whose methods Ruby says are defined on one shared line of
    # Active Support, which does not say which variable a reader reads:
    # the booted app says that, so a type of one names it with reads:.
    SHARED_LINES = %w[attr_internal attr_internal_reader attr_internal_accessor attr_internal_writer].freeze

    # The methods that make each method a `delegate` statement names:
    # delegate hands the statement to generate, which writes the def. Each
    # with the file of Active Support that defines it.
    DELEGATE = {
      "Module#delegate" => "lib/active_support/core_ext/module/delegation.rb",
      "ActiveSupport::Delegation::<<self#generate" => "lib/active_support/delegation.rb"
    }.freeze

    # The member of a method that a statement in a class body defines: the
    # statement found once in the files the contract stands on, digested
    # as the app's answer digests the line Ruby names.
    def self.defined_by(folder, row, sources)
      method = row.fetch(:method)
      owner, name = method.split("#", 2)
      text = row.fetch(:defined_by)
      found = sources.flat_map do |(gem, path), source|
        result = Prism.parse(source)
        statements(result.value).select { _1.slice == text }.map { [gem, path, _1, result.source.encoding] }
      end
      raise Refused, "#{folder.name} gives #{method} defined by #{text.inspect}, which no file it stands on in the shop's lock holds as a statement" if found.empty?
      raise Refused, "#{folder.name} gives #{method} defined by #{text.inspect}, which #{found.map { "#{_1}/#{_2}:#{_3.location.start_line}" }.join(" and ")} hold: stand on one" if found.size > 1

      gem, path, node, encoding = found.first
      if node.is_a?(Prism::CallNode) && node.receiver.nil? && node.name == :delegate && !(missing = DELEGATE.keys - row.fetch(:by)).empty?
        raise Refused, "#{folder.name} gives #{method}, which a delegate statement defines: the digest of the statement holds what the line says, " \
                       "and #{DELEGATE.keys.join(' and ')} make the method from it, so put #{missing.join(' and ')} in by:, after reading each body, " \
                       "and stand on activesupport #{missing.map { DELEGATE.fetch(_1) }.join(' and ')}"
      end
      if node.is_a?(Prism::CallNode) && SHARED_LINES.include?(node.name.to_s)
        raise Refused, "#{folder.name} gives #{method}, a reader that #{node.name} makes: Ruby names one shared line of Active Support for every such reader, " \
                       "which does not say which variable it reads: name the variable with reads:, and the app answers which one its reader reads"
      end
      Sigfactory::Contracts::Member.new(owner:, name:, gem:, path:, shape: row.fetch(:shape), type: row.fetch(:type),
                                        defined_by: Sigfactory::TreeDigest.of(node, encoding), statement: text, reads: nil, reaches: nil, writers: [], generator: nil,
                                        expands: row[:expands], answered_by: row[:answered_by], by: row.fetch(:by))

    end

    # The calls that make Ruby's own attribute readers.
    READERS = %w[attr_reader attr_accessor attr attr_internal attr_internal_reader attr_internal_accessor].freeze
    ACCESSORS = %w[attr_accessor attr_internal attr_internal_accessor].freeze

    # The member of Ruby's own reader of a variable. The reader is named
    # once by a call in a file the contract stands on; which variable it
    # reads is the app's to answer, so the text of the call decides
    # nothing. The type is the type of what was written to the variable,
    # so every def of the contract's gems that writes it is in `by:`,
    # where each is a reviewed body with a claim.
    def self.reader(folder, row, sources, lock, cache)
      method = row.fetch(:method)
      owner, name = method.split("#", 2)
      found = sources.flat_map do |(gem, path), source|
        statements = class_statements(Prism.parse(source).value, owner)
        statements.select do |node|
          node.is_a?(Prism::CallNode) && node.receiver.nil? && READERS.include?(node.name.to_s) &&
            node.arguments&.arguments&.any? { (_1.is_a?(Prism::SymbolNode) || _1.is_a?(Prism::StringNode)) && _1.unescaped == name }
        end.map { [gem, path, _1, statements] }
      end
      raise Refused, "#{folder.name} gives #{method} as a reader of #{row[:reads]}, and no file it stands on in the shop's lock names #{name} in a call of #{READERS.join(', ')}" if found.empty?
      raise Refused, "#{folder.name} gives #{method} as a reader, which #{found.map { "#{_1}/#{_2}:#{_3.location.start_line}" }.join(" and ")} name: stand on one" if found.size > 1

      gem, path, call, statements = found.first
      writers = writers(folder, owner, row.fetch(:reads), lock, cache)
      # An accessor makes a writer of the same variable beside the reader,
      # public unless the call comes after a bare private or protected.
      if ACCESSORS.include?(call.name.to_s)
        before = statements.take_while { !_1.equal?(call) }
        hidden = before.reverse.find { _1.is_a?(Prism::CallNode) && _1.receiver.nil? && %i[private protected public].include?(_1.name) && _1.arguments.nil? }
        writers["#{owner}##{name}="] = hidden.nil? || hidden.name == :public
      end
      missing = writers.keys.reject { row.fetch(:by).include?(_1) || _1 == "#{owner}##{name}=" }
      unless missing.empty?
        raise Refused, "#{folder.name} gives #{method} as a reader of #{row[:reads]}, which #{missing.join(', ')} also #{missing.size == 1 ? "writes" : "write"}: " \
                       "put each in by:, after reading its body, so the type holds what every writer writes"
      end
      # A public writer takes its value from its caller, so the type holds
      # only where the app calls none: the gem looks for those calls by name.
      open = writers.select { _2 }.keys.map { _1.split("#", 2).last }.sort
      named = row.fetch(:writers).sort
      unless open == named
        raise Refused, "#{folder.name} gives #{method} as a reader of #{row[:reads]}, whose public writers are #{open.empty? ? "none" : open.join(', ')}, " \
                       "and writers: names #{named.empty? ? "none" : named.join(', ')}: name each public writer in writers:, so the gem withholds the type where the app calls one"
      end
      Sigfactory::Contracts::Member.new(owner:, name:, gem:, path:, shape: "()", type: row.fetch(:type), defined_by: nil, statement: nil, reads: row.fetch(:reads),
                                        reaches: nil, writers: named, generator: nil, expands: nil, by: row.fetch(:by))
    end

    # Each def of the contract's gems in the shop's lock that writes the
    # variable, as `Owner#name`, with whether the def is public: an
    # assignment of any kind, one target of several, or
    # `instance_variable_set` with the name as a literal. A def of the same
    # owner that calls one of those on self, as `dispatch` calls
    # `set_request!`, writes the variable too: what it passes is what the
    # reader gives. A write outside a def is refused, since no body of it
    # can be read.
    def self.writers(folder, reader, variable, lock, cache)
      hierarchy = nil
      found = defs_at(folder, lock, cache, variable, "writes #{variable}") do |tree|
        written_lines(tree, variable) do |owner|
          next true unless owner && owner != reader

          hierarchy ||= writer_hierarchy(folder, lock, cache)
          Sigfactory::Receivers.shared?(hierarchy, reader, owner)
        end
      end
      loop do
        reached = found.keys.flat_map do |key|
          owner, method = key.split("#", 2)
          defs_at(folder, lock, cache, method, "calls #{method}") { self_calls(_1, method) }.select { |at, _| at.start_with?("#{owner}#") }.to_a
        end.to_h
        added = reached.reject { found.key?(_1) }
        break found.sort.to_h if added.empty?

        found.merge!(added)
      end
    end

    # A class can be reopened in a file that never names the variable.
    # A parent can come from a dependency of the gem that defines the
    # writer. Read the locked declarations, without loading the gems.
    def self.writer_hierarchy(folder, lock, cache)
      gems = stood(folder).map(&:first).uniq
      specs = Bundler::LockfileParser.new(lock).specs
      dependencies = specs.select { gems.include?(_1.name) }.flat_map(&:dependencies).map(&:name)
      classes = Hash.new { |h, key| h[key] = [] }
      mixins = Hash.new { |h, key| h[key] = [] }
      modules = []
      (gems | dependencies).each do |gem|
        mentioning(lock, cache, gem, "").each_value do |source|
          tree = Prism.parse(source)
          declarations(tree.value.statements, [], classes, mixins, modules) if tree.success?
        end
      end
      known = ->(name) { mixins.key?(name) }
      parents = classes.filter_map do |name, declarations|
        parents = declarations.compact.map do |reference|
          Sigfactory::Signatures.resolve(reference, known)
        end.uniq
        [name, parents.first] if parents.size <= 1
      end.to_h
      resolved = mixins.to_h do |host, references|
        [host, references.map { Sigfactory::Signatures.resolve(_1, known) }]
      end
      # No library class is closed: the app can subclass any of them. The
      # gem itself is not open, so a module's hosts are the ones its
      # sources name.
      Sigfactory::Receivers.hierarchy(parents:, modules: modules.to_set, mixins: resolved)
    end

    # Use the same nesting as Bodies for a scoped class inside a module.
    # An opening without a superclass must not erase a parent specified
    # in another file. A computed superclass remains an unknown link.
    def self.declarations(statements, nesting, classes, mixins, modules)
      statements&.body&.each do |node|
        next unless node.is_a?(Prism::ClassNode) || node.is_a?(Prism::ModuleNode)

        path = Sigfactory::Outline.written(node.constant_path) or next
        name = path.start_with?("::") ? path.delete_prefix("::") : [nesting.first, path].compact.join("::")
        if node.is_a?(Prism::ClassNode)
          parent = node.superclass
          classes[name] << (parent && Sigfactory::Outline::Reference.new(path: parent.slice, nesting: nesting))
        else
          modules << name
        end
        inner = [name, *nesting]
        includes = mixins[name]
        next unless node.body.is_a?(Prism::StatementsNode)

        node.body.body.each do |call|
          next unless call.is_a?(Prism::CallNode) && %i[include prepend].include?(call.name)
          next unless call.receiver.nil? || call.receiver.is_a?(Prism::SelfNode)

          call.arguments&.arguments&.each do |argument|
            path = Sigfactory::Outline.written(argument)
            includes << Sigfactory::Outline::Reference.new(path: path, nesting: inner) if path
          end
        end
        declarations(node.body, inner, classes, mixins, modules)
      end
    end

    # The defs of the contract's gems that hold a line the block gives for
    # a file's tree, each as `Owner#name` with whether it is public.
    def self.defs_at(folder, lock, cache, needle, doing)
      stood(folder).map(&:first).uniq.flat_map do |name|
        found = []
        mentioning(lock, cache, name, needle).each do |path, source|
          tree = Prism.parse(source).value
          lines = yield(tree)
          next if lines.empty?

          hidden = hidden_defs(tree)
          defs = Sigfactory::Bodies.of(source)
          lines.each do |line|
            inner = defs.select { (_1.first.._1.last).cover?(line) }.min_by { _1.last - _1.first }
            raise Refused, "#{folder.name}: #{name} #{path}:#{line} #{doing} outside a def, which no reviewed body can hold" unless inner

            key = inner.key.sub(/@\d+\z/, "")
            found << [key, !hidden.include?(key) && !key.include?("::<<self#") && !key.end_with?("#initialize")]
          end
        end
        found
      end.uniq.to_h
    end

    # The lines of the tree that call the method on self, with no receiver
    # or with `self`.
    def self.self_calls(node, method)
      own = node.is_a?(Prism::CallNode) && node.name.to_s == method && (node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode)) ? [node.location.start_line] : []
      own + node.compact_child_nodes.flat_map { self_calls(_1, method) }
    end

    # The instance methods that the text makes private or protected, as
    # `Owner#name`: after a bare `private` or `protected` in the class
    # body, with `private def`, or with the names given to `private`. A
    # method whose visibility the text does not settle so counts as public,
    # which asks the contract for more, never for less.
    def self.hidden_defs(node, nesting = [])
      case node
      when Prism::ClassNode, Prism::ModuleNode
        nesting = [*nesting, node.constant_path.full_name]
        owner = nesting.join("::")
        hidden = []
        hiding = false
        (node.body&.body || []).each do |statement|
          if statement.is_a?(Prism::CallNode) && statement.receiver.nil? && %i[private protected public module_function].include?(statement.name)
            arguments = statement.arguments&.arguments || []
            if arguments.empty?
              hiding = statement.name != :public
            elsif statement.name != :public
              arguments.each do |argument|
                hidden << "#{owner}##{argument.name}" if argument.is_a?(Prism::DefNode)
                hidden << "#{owner}##{argument.unescaped}" if argument.is_a?(Prism::SymbolNode) || argument.is_a?(Prism::StringNode)
              end
            end
          elsif statement.is_a?(Prism::DefNode) && statement.receiver.nil? && hiding
            hidden << "#{owner}##{statement.name}"
          end
          hidden.concat(hidden_defs(statement, nesting))
        end
        hidden
      when Prism::DefNode then []
      else node.compact_child_nodes.flat_map { hidden_defs(_1, nesting) }
      end
    end

    # The Ruby files of a gem of the shop's lock that name the variable,
    # by path.
    def self.mentioning(lock, cache, name, variable)
      gem = Inventory.packages(lock, cache).find { _1[:name] == name } or raise Refused, "the shop's lock holds no #{name}"
      found = {}
      Inventory.sources(File.join(cache, "#{gem.fetch(:id)}.gem")) do |path, entry|
        next unless path.end_with?(".rb")

        source = entry.read
        found[path] = source if source.include?(variable)
      end
      found
    end

    # The lines of the tree that write the variable.
    def self.written_lines(node, variable, owner = nil, nesting = [], in_method = false, &keep)
      own = case node
            when Prism::InstanceVariableWriteNode, Prism::InstanceVariableOrWriteNode, Prism::InstanceVariableAndWriteNode,
                 Prism::InstanceVariableOperatorWriteNode, Prism::InstanceVariableTargetNode
              node.name.to_s == variable ? [node.location.start_line] : []
            when Prism::CallNode
              first = node.arguments&.arguments&.first
              literal = node.name == :instance_variable_set && (first.is_a?(Prism::SymbolNode) || first.is_a?(Prism::StringNode)) && first.unescaped == variable
              literal ? [node.location.start_line] : []
            else []
            end
      # Only a write on self can be ruled out by the enclosing class.
      # Outside a def there is no body to review. Preserve the refusal.
      if own.any? && node.is_a?(Prism::CallNode) && node.receiver && !node.receiver.is_a?(Prism::SelfNode)
        owner = nil
      end
      own = [] if own.any? && in_method && !keep.call(owner)
      inner, around = Sigfactory::Outline.within(node, owner, nesting)
      inner = around.join("::") if node.is_a?(Prism::ModuleNode)
      in_method = true if node.is_a?(Prism::DefNode)
      own + node.compact_child_nodes.flat_map { written_lines(_1, variable, inner, around, in_method, &keep) }
    end

    # What the contract takes for granted and cannot show, each as the
    # sentence it gives: the values it reads at run time that it assumes,
    # then what it assumes of the application (`assumes`); a type of its
    # own adds what it alone assumes (`gives ..., assumes:`). `sigfactory
    # assumed` prints them for an app that gets the type, so a user can
    # see each premise the type stands on and take the type back where
    # one does not hold.
    def self.assumed(folder)
      run_time = folder.implementation.run_time_values.values.filter_map { _1.delete_prefix("assumed: ") if _1.start_with?("assumed: ") }
      run_time + folder.implementation.assumptions
    end

    # Every statement of every list in the tree.
    # The statements written in the body of the class or module named
    # owner, outside its defs: another class of the same file can name a
    # reader of the same name, as a response names its request.
    def self.class_statements(node, owner, nesting = [])
      if node.is_a?(Prism::ClassNode) || node.is_a?(Prism::ModuleNode)
        nesting = [*nesting, node.constant_path.full_name]
        return node.body&.body || [] if nesting.join("::") == owner
      end
      return [] if node.is_a?(Prism::DefNode)

      node.compact_child_nodes.flat_map { class_statements(_1, owner, nesting) }
    end

    def self.statements(node)
      own = node.is_a?(Prism::StatementsNode) ? node.body : []
      own + node.compact_child_nodes.flat_map { statements(_1) }
    end

    def self.main(argv)
      check = argv.delete("--check")
      at = argv.index("--cache")
      cache = at && argv.slice!(at, 2).last
      abort "usage: ruby verification/contracts/shipped.rb [--check] [--cache DIR]" unless argv.empty?

      written = text(cache:)
      current = File.file?(FILE) ? File.read(FILE, encoding: "UTF-8") : nil
      if check
        return if written == current

        warn "#{FILE} is not what the contract folders give. Run `#{COMMAND}`."
        exit 1
      end
      File.write(FILE, written)
    rescue Refused => e
      abort e.message
    end
  end
end

Contracts::Shipped.main(ARGV.dup) if $PROGRAM_NAME == __FILE__
