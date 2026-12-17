# frozen_string_literal: true

# A path can occur more than once. Preserve every observation, including
# equal diagnostics, without making their order part of the proof.
module OwnResults
  module DiagnosticCounts
    def self.of(document)
      files = document.fetch("files").group_by { _1.fetch("path") }
      files.transform_values { |group| group.flat_map { _1.fetch("diagnostics") }.tally }
    end
  end
end
