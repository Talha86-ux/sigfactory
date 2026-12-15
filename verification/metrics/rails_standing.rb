# frozen_string_literal: true

# Compare the source gate with the same gate backed by observed bodies.
# Count a folder only when its optional parts also hold. A boot failure
# leaves the second count unknown, even when no signatures would change.
require "tempfile"
require_relative "rails_review"

module RailsStanding
  def self.observed?(key, digest, observers, closures)
    digest && observers.any? { |name| closures.dig(name, key) == digest }
  end

  def self.questions(contract, lock, cache)
    previous = ENV[MethodDigests::OBSERVED]
    Tempfile.create("questions") do |file|
      ENV[MethodDigests::OBSERVED] = file.path
      parts = contract.standing(lock, cache)
      return unless parts.size == contract.parts.size && contract.sources(lock, cache, parts)
      File.readlines(file.path).map { JSON.parse(_1) }
    end
  ensure
    ENV[MethodDigests::OBSERVED] = previous
  end

  def self.folders(lock, cache, closures)
    Contracts.for(lock).to_h do |folder|
      contract = folder.implementation
      pending = questions(contract, lock, cache)
      state = if !pending
                "unavailable"
              elsif pending.empty?
                "text"
              elsif pending.all? { |q| observed?(q["key"], q["digest"], contract.observers, closures) }
                "observed"
              else
                "unconfirmed"
              end
      [folder.name, state]
    end
  end

  def self.remaining(changes, digests, closures)
    observers = MethodReview.premises.group_by(&:file).transform_values { _1.flat_map(&:observers).compact.uniq }
    changes.each_with_object({}) do |(key, change), groups|
      files = change.fetch(:files)
      files = ["unassigned"] if files.empty?
      files.each do |file|
        next if observed?(key, digests[key], observers.fetch(file, []), closures)
        (groups[file] ||= {})[key] = change.fetch(:lines)
      end
    end
  end
end
