# frozen_string_literal: true

require "fileutils"
require "json"

# Made-up output folders of the portable check, with the stages in the
# order pipeline/chain.rb writes them.
module RunFolder
  def self.error(path, line, message, id: "Ruby::NoMethod", severity: "error")
    { path:, line:, column: 4, id:, severity:, message: }
  end

  def self.write(folder, last:, untyped: 12, earlier: [])
    FileUtils.mkdir_p(folder)
    stage = ->(diagnostics) { { distinct: {}, distinct_untyped: untyped, codes: {}, severity: {}, diagnostics: } }
    report = { summary: { models: 1 }, base: stage.(earlier), skeletons: { added: 1 }, with_candidates: stage.(last),
               saved_world: { readers: 2 } }
    File.write(File.join(folder, "portable.json"), JSON.generate(report))
    folder
  end
end
