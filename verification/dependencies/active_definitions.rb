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
# It loads nothing: an owner that the process did not load is absent, not
# autoloaded, so the check does not change the run it describes.
require_relative "method_digests"

module ActiveDefinitions
  # state is one of:
  #   active     the owner answers with the listed def, and its body is reviewed
  #   displaced  another definition answers; the contracts that read this
  #              method do not hold in this process
  #   unlisted   the listed def answers, with a body that is not on the list.
  #              Either no marker sits in this method in this release, which
  #              method_review.rb diff tells from the archive, or the
  #              installed file is not the archive's
  #   inactive   another def of the same name in the same file answers (the
  #              file defines the name more than once); that def has a finding
  #              of its own when it is on the list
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

  def self.finding(key, lock, roots)
    gem, path, method = key.split(" ", 3)
    base = method.sub(/@\d+\z/, "")
    result = ->(state, detail = nil) { Finding.new(key:, state:, detail:) }
    match = KEY.match(base) or return result.("unsettled", "the nesting names no owner")
    owner = loaded(match[1]) or return result.("absent")
    target = match[2] || match[3] == "." ? owner.singleton_class : owner
    active = begin
      target.instance_method(match[4].to_sym)
    rescue NameError
      return result.("unsettled", "#{match[1]} does not define the name itself")
    end
    file, line = active.source_location
    at = file ? "#{file}:#{line}" : "no Ruby source"
    unless active.owner == target
      ancestors = target.ancestors
      before = ancestors.index(active.owner)&.<(ancestors.index(target))
      return result.("displaced", "#{active.owner.inspect} is prepended and answers first, at #{at}") if before
      return result.("unsettled", "#{match[1]} does not define the name itself")
    end
    return result.("displaced", "defined again at #{at}") unless file && place(file, roots) == [gem, path]
    found = MethodDigests.around(File.read(file), line)
    return result.("displaced", "defined again at #{at}, by something that is not a def of that name") unless found&.key&.sub(/@\d+\z/, "") == base
    return result.("inactive", "#{found.key} answers") unless found.key == method
    return result.("active") if lock.dig(key, "reviewed")&.key?(found.digest)
    result.("unlisted", "the installed body #{found.digest[0, 12]} at #{at} is not on the list")
  end

  def self.findings(lock = MethodDigests.lock, roots: self.roots)
    lock.keys.sort.map { finding(_1, lock, roots) }
  end

  # The counts by state, and the displaced methods with what displaced each.
  def self.summary(findings)
    { "states" => findings.map(&:state).tally.sort.to_h,
      "displaced" => findings.select { _1.state == "displaced" }.to_h { [_1.key, _1.detail] } }
  end
end
