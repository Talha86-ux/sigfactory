# frozen_string_literal: true

# Splits the methods typed in an app by the hypotheses their types stand
# on. A shipped contract that says what it takes for granted (the
# sentences `sigfactory assumed` prints) is a hypothesis about the
# libraries: `Sigfactory.does_not_hold` with its sentence withdraws it,
# and every type that stood on it goes untyped. So a method still typed
# with every hypothesis withdrawn stands on the booted app's facts and the
# core and standard library signatures alone (unconditional), and a
# method typed only while they hold is conditional. A contract with no
# such sentence stands on reviewed bodies alone and is not withdrawn.
#
#   ruby verification/targets/gamma_split.rb <app> <output folder> [--measure gem|own] [--each]
#
# <app> is a copy where `sigfactory init` ran, as own_results.rb takes
# it. The script works in copies under the output folder and never
# changes the app. --measure gem (the default) counts the methods the
# gem's own rounds type (`.sigfactory/results.json`, which needs
# `Sigfactory.types_from_bodies = true`); --measure own adds what
# own_results.rb types on top, and needs what it needs (scarp on PATH).
# --each also withdraws each hypothesis the app lists in `sigfactory
# assumed` alone, which says, for each conditional method, the
# hypotheses whose withdrawal takes its type away: its Γ.
#
# Withdrawing a premise is the product's own switch, rather than a list
# of contracts handed to the gem in process, so what is measured is what
# an app gets from the same sentences in its config.
require "fileutils"
require "json"
require "open3"
require "set"

module GammaSplit
  CONFIG = "config/sigfactory.rb"
  CONTRACTS = File.expand_path("../../lib/sigfactory/contracts.json", __dir__)

  # Every sentence a shipped contract assumes, in the order the contracts
  # give them.
  def self.hypotheses(contracts = CONTRACTS)
    JSON.parse(File.read(contracts)).fetch("contracts").flat_map { _1["assumed"] || [] }.uniq
  end

  # The config text with the sentences withdrawn after what it already
  # says. Each is a string literal, because sigfactory reads the config
  # without running it (Plain.withdrawn).
  def self.withdraw(text, sentences)
    lines = sentences.map { "Sigfactory.does_not_hold #{_1.inspect}\n" }
    text = "#{text}\n" unless text.empty? || text.end_with?("\n")
    text + lines.join
  end

  # full and bare: the methods typed with every hypothesis and with none.
  # each: for a hypothesis, the methods typed with it alone withdrawn.
  def self.split(full, bare, each = {})
    full = full.to_set
    bare = bare.to_set
    conditional = full - bare
    gamma = conditional.to_h { |method| [method, each.filter_map { |sentence, typed| sentence unless typed.include?(method) }.sort] }
    carried = each.to_h { |sentence, typed| [sentence, (full - typed.to_set).size] }
    {
      "methods_typed" => full.size,
      "unconditional" => (full & bare).size,
      "conditional" => conditional.size,
      # A type that stands only with hypotheses withdrawn: withdrawing a
      # premise should never add one, so any here is a finding.
      "typed_only_withdrawn" => (bare - full).sort,
      "by_gamma_size" => (gamma.values.map(&:size).tally.sort.to_h unless each.empty?),
      "by_hypothesis" => (carried.reject { _2.zero? }.sort_by { -_2 }.map { |sentence, n| { "sentence" => sentence, "carried" => n } } unless each.empty?),
      "methods" => { "unconditional" => (full & bare).sort, "conditional" => conditional.sort.map { { "method" => _1, "gamma" => gamma[_1] } } }
    }.compact
  end

  def self.sh(dir, *command)
    out, status = Open3.capture2e({ "BUNDLE_GEMFILE" => nil }, *command, chdir: dir)
    raise "#{command.join(" ")} failed in #{dir}:\n#{out.lines.last(10).join}" unless status.success?

    out
  end

  # A copy of the app with the sentences withdrawn and its signatures
  # written again.
  def self.copy(app, dir, sentences)
    FileUtils.rm_rf(dir)
    FileUtils.mkdir_p(File.dirname(dir))
    FileUtils.cp_r(app, dir)
    config = File.join(dir, CONFIG)
    FileUtils.mkdir_p(File.dirname(config))
    File.write(config, withdraw(File.file?(config) ? File.read(config) : "", sentences))
    sh(dir, "bundle", "exec", "sigfactory", "rbs")
    dir
  end

  # own_results.rb types only what the gem left untyped, so its count
  # joins the gem's: alone it would count a method the gem types with a
  # hypothesis and own_results.rb types once the gem no longer does.
  def self.typed(dir, measure, work)
    gem = JSON.parse(File.read("#{dir}/.sigfactory/results.json")).fetch("methods").select { _1["type"] }
              .map { "#{_1["owner"]}#{_1["singleton"] ? "." : "#"}#{_1["name"]}" }
    return gem unless measure == "own"

    sh(Dir.pwd, RbConfig.ruby, File.expand_path("own_results.rb", __dir__), dir, work)
    gem | JSON.parse(File.read("#{work}/typed.json")).fetch("methods").keys
  end

  # The hypotheses the app lists in `sigfactory assumed`: the ones its
  # types can stand on.
  def self.listed(app, all)
    # Standard output alone: the command ends with a count on standard
    # error, which a merged capture can splice into a JSON line.
    out, status = Open3.capture2({ "BUNDLE_GEMFILE" => nil }, "bundle", "exec", "sigfactory", "assumed", "--json", chdir: app)
    raise "sigfactory assumed failed in #{app}" unless status.success?

    listed = out.lines.filter_map { JSON.parse(_1)["assumed"] if _1.start_with?("{") }.to_set
    all.select { listed.include?(_1) }
  end

  def self.run(app, output, measure: "gem", each: false)
    app = File.expand_path(app)
    work = File.expand_path(output)
    all = hypotheses
    full = typed(copy(app, "#{work}/full/app", []), measure, "#{work}/full/own")
    bare = typed(copy(app, "#{work}/bare/app", all), measure, "#{work}/bare/own")
    one = {}
    if each
      listed(app, all).each_with_index do |sentence, i|
        dir = "#{work}/each/#{i}"
        one[sentence] = typed(copy(app, "#{dir}/app", [sentence]), measure, "#{dir}/own")
        FileUtils.rm_rf("#{dir}/app")
      end
    end
    result = { "measure" => measure, "hypotheses" => all.size }.merge(split(full, bare, one))
    File.write("#{work}/split.json", JSON.pretty_generate(result))
    puts JSON.pretty_generate(result.except("methods"))
  end
end

if $PROGRAM_NAME == __FILE__
  args = ARGV.dup
  measure = (i = args.index("--measure")) ? args.slice!(i, 2).last : "gem"
  each = !args.delete("--each").nil?
  abort "usage: gamma_split.rb <app> <output folder> [--measure gem|own] [--each]" unless args.size == 2 && %w[gem own].include?(measure)
  GammaSplit.run(*args, measure:, each:)
end
