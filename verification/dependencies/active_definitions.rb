# frozen_string_literal: true

# Says, in a process that has loaded an app's gems, whether each method on
# the reviewed list is the definition Ruby runs. A method digest
# (method_digests.rb) says that the body in the archive is a reviewed one.
# Ruby can still run another body under the same name: a module prepended
# to the owner, the class opened again by another gem or by the app, or an
# installed file that is not the archive's. So for each listed method whose
# owner is loaded here, the owner must answer the name with a def in the
# listed file of the listed gem, and the body of that def must be on the
# list.
#
# The check is about the owner alone. A class between a receiver and the
# owner that defines the name again is a question of dispatch for the
# receiver's class, which a contract asks of the app's facts.
#
# A key is on the list because a marker sits in that def on some lock. On
# another lock the same name can be made by a string eval, be an
# attr_reader, or have a body that no marker sits in. No contract reads
# such a method there, so nothing displaced it. So the caller gives the
# methods that the markers reach on the lock of this process
# (method_review.rb reached), each with its body in the gem's archive, and
# the check judges those alone. With no such list it judges every key of
# the reviewed list, which is right only for a lock that reaches them all.
#
# It loads nothing: an owner that the process did not load is absent, not
# autoloaded, so the check does not change the run it describes.
require_relative "method_digests"

module ActiveDefinitions
  # state is one of:
  #   active     the owner answers with the listed def, and its body is
  #              reviewed. For a reached method the body is also the one in
  #              the gem's archive
  #   displaced  another definition answers, or the installed body of a
  #              reached method is not the archive's; the contracts that
  #              read this method do not hold in this process
  #   unreached  no marker sits in this method on this lock, so no contract
  #              reads it here. Only with a list of the reached methods
  #   unlisted   the listed def answers, with a body that is not on the list.
  #              For a reached method, method_review.rb diff shows the same
  #              body to review. With no list of the reached methods, either
  #              no marker sits in this method in this release or the
  #              installed file is not the archive's
  #   inactive   another def of the same name in the same file answers (the
  #              file defines the name more than once); that def has a finding
  #              of its own when it is on the list. A reached method is
  #              displaced in this case: its marker sits in a def that does
  #              not run
  #   absent     the owner is not loaded in this process
  #   unsettled  the key's nesting does not say which object owns the method,
  #              as for a def in a block
  Finding = Struct.new(:key, :state, :detail, keyword_init: true)

  KEY = /\A((?:[A-Z]\w*)(?:::[A-Z]\w*)*)(::<<self)?([#.])(.+)\z/

  # The installed gems by their root folder, longest first, so a file is
  # given to the gem whose folder is nearest to it. The standard library
  # is the gem "ruby", as in the keys of the list.
  def self.roots
    gems = Gem.loaded_specs.values.to_h { ["#{_1.full_gem_path}/", _1.name] }
    gems.merge("#{RbConfig::CONFIG.fetch('rubylibdir')}/" => "ruby").sort_by { -_1.first.size }
  end

  # [gem name, path in the gem] of an installed file, or nil.
  def self.place(file, roots)
    root, name = roots.find { file.start_with?(_1.first) }
    root && [name, file.delete_prefix(root)]
  end

  # The constant a name is bound to, without loading anything.
  def self.loaded(name)
    name.split("::").reduce(Object) do |scope, part|
      return nil if scope.autoload?(part, false) || !scope.const_defined?(part, false)
      value = scope.const_get(part, false)
      return nil unless value.is_a?(Module)
      value
    end
  end

  # The reached methods of a lock by key, each with the digest of its body
  # in the gem's archive, from a file that holds one method a line: the
  # key, a space, the digest. A closure file of run_evidence.rb has the
  # same form, so the two compare line by line.
  def self.reached(file)
    File.foreach(file, chomp: true).to_h { _1.rpartition(" ").values_at(0, 2) }
  end

  def self.finding(key, lock, roots, reached = nil)
    gem, path, method = key.split(" ", 3)
    base = method.sub(/@\d+\z/, "")
    result = ->(state, detail = nil) { Finding.new(key:, state:, detail:) }
    return result.("unreached") if reached && !reached.key?(key)
    match = KEY.match(base) or return result.("unsettled", "the nesting names no owner")
    owner = loaded(match[1]) or return result.("absent")
    target = match[2] || match[3] == "." ? owner.singleton_class : owner
    active = begin
      target.instance_method(match[4].to_sym)
    rescue NameError
      return result.("unsettled", "#{match[1]} does not define the name itself")
    end
    unless active.owner == target
      ancestors = target.ancestors
      before = ancestors.index(active.owner)&.<(ancestors.index(target))
      return result.("unsettled", "#{match[1]} does not define the name itself") unless before

      ahead = ahead(active, target, lock, roots, reached)
      return result.("displaced", ahead) if ahead.is_a?(String)
      active = ahead
    end
    file, line = active.source_location
    at = file ? "#{file}:#{line}" : "no Ruby source"
    return result.("displaced", "defined again at #{at}") unless file && place(file, roots) == [gem, path]
    found = MethodDigests.around(File.read(file), line)
    return result.("displaced", "defined again at #{at}, by something that is not a def of that name") unless found&.key&.sub(/@\d+\z/, "") == base
    return result.(reached ? "displaced" : "inactive", "#{found.key} answers") unless found.key == method
    if reached && reached.fetch(key) != found.digest
      return result.("displaced", "the installed body #{found.digest[0, 12]} at #{at} is not the body #{reached.fetch(key)[0, 12]} of the gem's archive")
    end
    return result.("active") if lock.dig(key, "reviewed")&.key?(found.digest)
    result.("unlisted", "the installed body #{found.digest[0, 12]} at #{at} is not on the list")
  end

  # A module prepended to the owner answers the name first. That leaves the
  # owner's def standing only where each def ahead of it is itself a
  # reached method of the lock, with the archive's body and a reviewed
  # one: then a contract reads it as it reads the owner's, and its review
  # says what it hands on, as Active Support's LocalCache#increment hands
  # on what MemoryStore#increment returns. Without a list of the reached
  # methods nothing ahead was read, so it stays displaced. Gives the
  # owner's own method, or why it is displaced.
  def self.ahead(active, target, lock, roots, reached)
    method = active
    while method && method.owner != target
      file, line = method.source_location
      at = file ? "#{file}:#{line}" : "no Ruby source"
      displaced = "#{method.owner.inspect} is prepended and answers first, at #{at}"
      return displaced unless reached && file

      gem, path = place(file, roots)
      found = gem && MethodDigests.around(File.read(file), line)
      key = found && "#{gem} #{path} #{found.key}"
      # The def around the source line must be this method itself: a
      # define_method in a reviewed def of another name makes a method
      # whose body no review read.
      return displaced unless key && found.key.sub(/@\d+\z/, "") == "#{method.owner.name}##{method.name}"
      return displaced unless reached[key] == found.digest && lock.dig(key, "reviewed")&.key?(found.digest)

      method = method.super_method
    end
    method || "#{target.inspect} does not answer the name behind the modules prepended to it"
  end

  # reached is the reached methods of the lock of this process, as
  # ActiveDefinitions.reached reads them. A reached method that is not on
  # the list yet has a finding too.
  def self.findings(lock = MethodDigests.lock, roots: self.roots, reached: nil)
    (lock.keys | reached.to_h.keys).sort.map { finding(_1, lock, roots, reached) }
  end

  # The counts by state, and the displaced methods with what displaced each.
  def self.summary(findings)
    { "states" => findings.map(&:state).tally.sort.to_h,
      "displaced" => findings.select { _1.state == "displaced" }.to_h { [_1.key, _1.detail] } }
  end
end
