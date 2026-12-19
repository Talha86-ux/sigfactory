# frozen_string_literal: true

# The dashboard of the KPIs that docs/metrics.md defines: kpi.jsonl from
# the targets branch in, one static page and the README's badges out.
#   ruby verification/metrics/dashboard.rb <kpi.jsonl> <folder>
# It reads nothing else and runs nothing, so the page is the same for the
# same file. The page draws a few charts that say what sigfactory gives an
# app, one line per target, each with the last value a run gave and its
# change over a day. The rename goal stays on the page, folded, and every
# other number stays in kpi.jsonl. A failed run is not drawn: the line goes
# on from the run before, and the health table says which runs failed. The
# charts are inline SVG with no script, so the page loads nothing from
# anywhere else.

require "json"
require "time"
require "fileutils"

module Dashboard
  REPOSITORY = "https://github.com/meganemura/sigfactory"
  # The roadmap is prose the owner edits, kept as HTML beside the docs, so
  # one page shows where the project is going and what it measures now.
  ROADMAP = File.read(File.expand_path("../../docs/roadmap.html", __dir__))
  # Each target keeps its color on every chart, in the order of
  # docs/goals.md, so a color names one app wherever it is.
  TARGETS = %w[codetriage lobsters writebook campfire].freeze
  NAMES = { "codetriage" => "CodeTriage", "lobsters" => "Lobsters", "writebook" => "Writebook", "campfire" => "Campfire",
            "sigfactory" => "sigfactory" }.freeze
  DAY = 24 * 60 * 60

  # One chart: where its number is in a target's KPIs, and how to say it.
  # `parts` splits the latest value into a count for each part, drawn as a
  # list of bars under the chart. `stands_on` adds, under the chart, what
  # the gem's types stand on in each target (the `gamma` group).
  Chart = Data.define(:id, :title, :note, :value, :format, :goal, :shared, :parts, :stands_on, :slots)

  def self.chart(id, title, note, value:, format: :count, goal: nil, shared: false, parts: nil, stands_on: false, slots: false) =
    Chart.new(id:, title:, note:, value:, format:, goal:, shared:, parts:, stands_on:, slots:)

  # Where the counts of the parts are in the KPIs, the heading of the list,
  # how to name a part, and the kind of each part, so a list that mixes gems
  # and rules shows each kind under its own heading.
  Parts = Data.define(:group, :key, :heading, :name, :kind, :about) do
    def initialize(group:, key:, heading:, name:, kind: nil, about: nil) = super
  end

  # The kinds of the parts of verification/, in the order the list shows them.
  KINDS = ["Gems", "Rules"].freeze

  # A gem's contracts sit under contracts/gems/; the rest are rules that hold
  # for every app, whatever gems it uses.
  def self.part_kind(part) = part.start_with?("contracts/gems/") ? "Gems" : "Rules"

  # A part of verification/ as a reader knows it: a gem by its name.
  def self.part_name(part)
    case part
    when "lean" then "Rules of the pipeline"
    when "contracts/shapes" then "Rules on Ruby's own shapes"
    when "contracts/shared" then "Definitions the contracts share"
    else part.delete_prefix("contracts/gems/")
    end
  end

  # What each rule of verification/ is, for a reader who meets its name in
  # the list: a sentence, a few examples, and the folder it lives in.
  About = Data.define(:summary, :examples, :folder)

  RULES = {
    "lean" => About.new(
      summary: "Theorems about how sigfactory itself reasons. They hold for every app and every gem, and Lean checks each proof.",
      examples: [
        "A derived type is a conditional theorem: it records the hypotheses it stands on. Withdrawing a refuted hypothesis withdraws exactly the types that stand on it.",
        "An untyped skeleton of a method accepts exactly the positional calls that Ruby accepts.",
        "What a method gives back through a branch, a local variable, an indexed write, or `self`.",
        "A query keeps the model's relation, and reads and writes stay compatible across a schema migration."
      ],
      folder: "verification/lean"
    ),
    "contracts/shapes" => About.new(
      summary: "Rules that type a common shape of the app's own code, whatever gems the app uses. Each has a Lean model and a run on the app that checks it.",
      examples: [
        "A constant bound once to a literal, or to a frozen array or hash of one kind of literal, gets that type.",
        "A `Data` class written as a literal gets its readers.",
        "A method whose exits are `false` and a final `true`, or a Turbo broadcast, returns `bool`.",
        "A private parser that turns each String into a Float or nil, readers set by parallel assignment, and predicates on an association."
      ],
      folder: "verification/contracts/shapes"
    ),
    "contracts/shared" => About.new(
      summary: "Lean definitions that several contracts build on, with the theorems about them.",
      examples: [
        "A datetime column decodes to a Time, or nil when nothing is stored, and keeps the stored instant.",
        "A name as a number, so a certificate's checker compares two names at once instead of byte by byte.",
        "How a check over a list of rows gives back the evidence for each row."
      ],
      folder: "verification/contracts/shared"
    )
  }.freeze

  # A part's name, and where the part has an explanation, a button that opens
  # it as a popover. The popover needs no script; a browser without popovers
  # shows the explanation under the name.
  def self.named(name, about, part)
    return h(name) unless about

    id = "about-#{part.tr('^a-z0-9', '-')}"
    examples = about.examples.map { "<li>#{code(_1)}</li>" }.join
    "<button type=\"button\" class=\"about-open\" popovertarget=\"#{id}\">#{h(name)}<span class=\"info\" aria-hidden=\"true\">i</span></button>" \
      "<div id=\"#{id}\" class=\"about\" popover><div class=\"about-head\"><strong>#{h(name)}</strong>" \
      "<button type=\"button\" class=\"about-close\" popovertarget=\"#{id}\" popovertargetaction=\"hide\" aria-label=\"Close\">×</button></div>" \
      "<p>#{h(about.summary)}</p><ul>#{examples}</ul>" \
      "<p class=\"dim\"><a href=\"#{REPOSITORY}/tree/main/#{about.folder}\">#{h(about.folder)}</a></p></div>"
  end

  # The value of a group's key, or nil with the reason the KPIs give.
  def self.at(group, key)
    lambda do |kpi|
      found = kpi[group] || {}
      value = found[key]
      [value, value.nil? ? found.dig("reasons", key) || found.dig("reasons", "all") || "the run wrote no #{group}.#{key}" : nil]
    end
  end

  def self.ratio(group, part, whole)
    lambda do |kpi|
      found = kpi[group] || {}
      a = found[part]
      b = found[whole]
      # The counts go with the share, so a reader sees how many it is of.
      next [a.to_f / b, nil, [a, b]] if a && b&.positive?

      [nil, found.dig("reasons", a.nil? ? part : whole) || "the run wrote no #{group}.#{part}"]
    end
  end

  # The share of places with a verdict. A request for a type is a verdict.
  def self.graded(group = "check", places: "places", ungraded: "ungraded")
    lambda do |kpi|
      found = kpi[group] || {}
      # The verdicts count places, which a repeated finding has several of.
      all = found[places]
      open = found[ungraded]
      next [(all - open).to_f / all, nil] if all&.positive? && open

      [nil, found.dig("reasons", ungraded) || found.dig("reasons", places) || "the run wrote no #{group}.#{places}"]
    end
  end

  # A chart's goals as [value, label] pairs: one number is the goal, and a
  # chart with stages names each.
  def self.goals(chart)
    case chart.goal
    when nil then []
    when Array then chart.goal
    else [[chart.goal, "goal"]]
    end
  end

  # The charts whose numbers lead the page, a tile per target.
  HERO = %w[types-slots check-false].freeze

  # The charts that say what sigfactory gives an app, a section for each
  # kind of work. Each number is one docs/metrics.md defines; the page adds
  # none of its own.
  SECTIONS = [
    ["Type slots", "Every place in the app's own code that can hold a type: each method's result, each parameter, and each instance variable. " \
                   "The roadmap's gate is 70% in every app for phase 2 and 100% for phase 3, counting the types that stand on a library hypothesis.", [
      chart("types-slots", "Type slots with a type", "Method results, parameters, and instance variables whose type sigfactory writes, as a share of all of them.",
            format: :share, goal: [[0.7, "phase 2"], [1.0, "phase 3"]], value: ratio("slots", "typed", "total"), slots: true)
    ]],
    ["Types", "What sigfactory types in the app's own code, with types from bodies on.", [
      chart("types-methods", "Methods with a type", "The app's own methods whose type sigfactory writes, as a share of all of them.",
            format: :share, value: ratio("types", "methods_typed", "methods"), stands_on: true),
      chart("types-untyped-calls", "Calls on an untyped receiver", "Calls in the checked code that the checker cannot check, because the receiver has no type. Lower is better.",
            value: at("types", "untyped_calls"))
    ]],
    ["Truth of the check", "What `sigfactory check` prints on the app and its tests, with templates and tests read. Each place gets a verdict by hand.", [
      chart("check-false", "False findings", "Places where the check reports a fault that the code does not have. The goal is 0.",
            goal: 0, value: at("everything_on", "check_false")),
      chart("check-graded", "Findings with a verdict", "The share of places that have a verdict. The count of false findings is complete only where this is 100%.",
            format: :share, value: graded("everything_on", places: "check_places", ungraded: "check_ungraded"))
    ]],
    ["Reach", "How much of the app the checker reads.", [
      chart("read-ruby", "Ruby files the checker reads", "The app's .rb and .rake files that the checker types, as a share of all of them.",
            format: :share, value: ratio("read", "ruby_files_read", "ruby_files"))
    ]],
    ["Evidence", "What the types stand on. These numbers are the same for every target.", [
      chart("trust-shipped", "Shipped contracts", "Types of library methods that the gem ships, each checked against the library's code.",
            shared: true, value: at("trust", "shipped_contracts"),
            parts: Parts.new(group: "trust", key: "shipped_contracts_by_gem", heading: "By gem", name: :itself.to_proc)),
      chart("trust-theorems", "Lean theorems", "Theorems that prove the rules the contracts stand on. The count of sorry and axioms stays at 0.",
            shared: true, value: at("trust", "lean_theorems"),
            parts: Parts.new(group: "trust", key: "lean_theorems_by_part", heading: "By gem and by rule", name: method(:part_name),
                         kind: method(:part_kind), about: RULES))
    ]]
  ].freeze

  # The rename goal (goal 2 of docs/goals.md). Its numbers stay on the page,
  # folded under the charts above.
  KEPT = ["Rename (goal 2)", "The share of names not fixed from outside that tydy renames with sigfactory's signatures alone.", [
    chart("goal-rename", "Renamable share of free names", "With the app's code only.",
          format: :share, goal: 0.9, value: at("rename", "share_of_free")),
    chart("goal-rename-all-on", "Renamable share of free names, everything on", "With types from bodies, templates, and tests.",
          format: :share, goal: 0.9, value: at("everything_on", "share_of_free"))
  ]].freeze

  # A run of one line of kpi.jsonl.
  # A run's numbers are official unless the commit it measured holds a
  # merged change whose review is still open (pending counts those);
  # then they are preliminary.
  Run = Data.define(:name, :at, :sigfactory, :targets, :pending) do
    def initialize(name:, at:, sigfactory:, targets:, pending: 0) = super
    def official? = pending.zero?
  end

  # Each run with the count of merged changes awaiting review that its
  # commit holds. ancestor answers whether a merge commit is in a run's
  # commit, or nil when it cannot tell, as in a shallow checkout; then the
  # merge counts when it came before the run started. The answer is decided
  # when the page is built, since a review that ends after a run makes that
  # run official.
  def self.standing(runs, pending, ancestor:)
    runs.map do |run|
      held = pending.count do |change|
        known = ancestor.call(change.fetch("merge_commit_sha"), run.sigfactory)
        known.nil? ? Time.iso8601(change.fetch("merged_at")) <= run.at : known
      end
      run.with(pending: held)
    end
  end

  # Whether commit a is in the history of commit b, by git in the checkout.
  def self.git_ancestor(a, b)
    return nil unless a && b

    known = ->(sha) { system("git", "cat-file", "-e", "#{sha}^{commit}", out: File::NULL, err: File::NULL) }
    return nil unless known.(a) && known.(b)

    system("git", "merge-base", "--is-ancestor", a, b, out: File::NULL, err: File::NULL)
  end

  def self.runs(text)
    text.each_line.filter_map do |line|
      next if line.strip.empty?

      row = JSON.parse(line)
      Run.new(name: row.fetch("run"), at: Time.strptime(row.fetch("run")[0, 16], "%Y-%m-%dT%H%M%z"), sigfactory: row["sigfactory"],
              targets: row.fetch("targets"))
    end.sort_by(&:at)
  end

  def self.targets(runs)
    seen = runs.flat_map { _1.targets.keys }.uniq
    (TARGETS & seen) + (seen - TARGETS).sort
  end

  # The points of one series: each run with the value, or the reason it
  # has none, and whether the run failed. `counts` is the part and the
  # whole of a share.
  Point = Data.define(:run, :value, :reason, :failed, :counts) do
    def initialize(run:, value:, reason:, failed:, counts: nil) = super
  end

  def self.series(runs, chart, target)
    runs.filter_map do |run|
      row = run.targets[target] or next
      failed = !row["status"].to_i.zero?
      next Point.new(run:, value: nil, reason: "the run failed (exit #{row['status']})", failed: true) if failed

      value, reason, counts = chart.value.call(row["kpi"] || {})
      Point.new(run:, value:, reason: value.nil? ? reason : nil, failed: false, counts:)
    end
  end

  # The numbers that are the same for every target, from the first target
  # of each run that has them. They are read from the sigfactory commit, so
  # a run that failed on the app still has them. A run where no target has
  # them is left out.
  def self.shared_series(runs, chart, targets)
    runs.filter_map do |run|
      found = targets.filter_map { (row = run.targets[_1]) && row["kpi"] && chart.value.call(row["kpi"]) }
      value, = found.find { !_1.first.nil? }
      next if value.nil?

      Point.new(run:, value:, reason: nil, failed: false)
    end
  end

  def self.lines(runs, targets, chart)
    return { "sigfactory" => shared_series(runs, chart, targets) } if chart.shared

    targets.to_h { [_1, series(runs, chart, _1)] }
  end

  # The value to show for a line: the last one a run gave. A failed run
  # gives none, so it does not hide the run before it. A run that did not
  # fail but has no number does, since the number is gone for a reason.
  # The newest official point that did not fail.
  def self.current(points)
    points.reverse.find { !_1.failed && _1.run.official? }
  end

  # The newest point after the official one, when its run is preliminary
  # and has a value.
  def self.preliminary(points)
    newest = points.reverse.find { !_1.failed }
    newest if newest && !newest.run.official? && newest.value
  end

  # The preliminary value beside an official one, with how many merged
  # changes it waits on.
  def self.early(points, target, chart)
    point = preliminary(points) or return ""
    "<span class=\"early-value\" title=\"#{h("#{said(point, chart.format)}, #{awaiting(point.run)}")}\">preliminary #{link(point, target, say(point.value, chart.format))} (#{point.run.pending} awaiting review)</span>"
  end

  def self.awaiting(run) = "#{run.pending} merged #{run.pending == 1 ? 'change' : 'changes'} awaiting review"

  def self.build(text, folder, pending: nil, ancestor: method(:git_ancestor))
    runs = runs(text)
    runs = standing(runs, pending, ancestor:) if pending
    FileUtils.mkdir_p(folder)
    File.write(File.join(folder, "index.html"), page(runs))
    badges(runs).each { |name, badge| File.write(File.join(folder, name), "#{JSON.generate(badge)}\n") }
  end

  def self.page(runs)
    targets = targets(runs)
    last = runs.last
    body = if last.nil?
             "<p>No run has written KPIs yet.</p>"
           else
             [summary(last, targets), legend(targets), hero(runs, targets),
              SECTIONS.map { section(runs, targets, *_1) }.join, kept(runs, targets), health(runs, targets)].join
           end
    <<~HTML
      <!DOCTYPE html>
      <html lang="en">
      <head>
      <meta charset="utf-8">
      <meta name="viewport" content="width=device-width, initial-scale=1">
      <title>sigfactory: roadmap and KPIs</title>
      <style>#{STYLE}</style>
      </head>
      <body>
      <main class="viz-root">
      <h1>sigfactory</h1>
      <p><a href="#{REPOSITORY}">#{REPOSITORY.delete_prefix("https://")}</a></p>
      #{ROADMAP}
      <h2 id="kpis">KPIs</h2>
      <p class="note">sigfactory writes RBS for a Rails app from the booted app. These charts show how much of each target app it types, whether its check tells the truth, and what the types stand on. The numbers come from the scheduled runs of the Targets workflow on main, as <a href="#{REPOSITORY}/blob/main/docs/metrics.md">docs/metrics.md</a> defines them. A missing number shows its reason. It is never shown as 0.</p>
      #{body}
      #{related}
      #{FOOTER}
      </main>
      </body>
      </html>
    HTML
  end

  # The end of the page: a rule that fades at both ends around a small
  # ornament, then the author. Its parts sit in one flex row, so they share
  # one center line, and they take the text color, so they follow light and
  # dark mode.
  FOOTER = <<~HTML.chomp
    <footer class="foot"><div class="rule" role="separator"><span class="line"></span><span class="dot"></span><span class="gem"></span><span class="dot"></span><span class="line"></span></div>
    <p><a href="https://github.com/meganemura">meganemura</a></p></footer>
  HTML

  # The projects that work with sigfactory, each with what it does and how
  # it meets sigfactory. Only public repositories go here, since the page is
  # public.
  RELATED = [
    ["tydy", "https://github.com/meganemura/tydy",
     "Refactors Ruby code and RBS signatures together, where the types prove that the change is safe. The rename goal measures what it can rename with sigfactory's signatures."],
    ["scarp", "https://github.com/meganemura/scarp",
     "A Ruby type checker in Rust that reports what Steep 2.1.0 reports. sigfactory uses it in place of Steep where it is installed."],
    ["sigtap", "https://github.com/meganemura/sigtap",
     "Checks real calls against a project's RBS signatures while the code runs. It runs the target apps' tests against the types sigfactory derives."],
    ["typegap", "https://github.com/meganemura/typegap",
     "Finds where a Ruby project's RBS types and its code disagree, with the type-aware rules of typescript-eslint on the types Steep infers."],
    ["sigmold", "https://github.com/meganemura/sigmold",
     "Shapes a Ruby class first in RBS signatures and tests, then checks the code poured into it."],
    ["rbs-lean", "https://github.com/meganemura/rbs-lean",
     "A Lean 4 checker for RBS types. It proves when one record type can replace another, and gives a counterexample when it cannot."],
    ["hegel-ruby", "https://github.com/meganemura/hegel-ruby",
     "Property-based testing for Ruby (the hegeltest gem). sigfactory's property tests use it."]
  ].freeze

  def self.related
    items = RELATED.map { |name, url, what| "<li><a href=\"#{h(url)}\">#{h(name)}</a>: #{h(what)}</li>" }
    "<section id=\"related\"><h2>Related projects</h2><ul class=\"related\">#{items.join}</ul></section>"
  end

  # Official numbers come from a commit whose merged changes have all been
  # reviewed. A later commit's numbers are preliminary until the reviews of
  # the changes it holds are done.
  def self.preliminary_note(run)
    return "" if run.official?

    " Its commit holds #{awaiting(run)}, so its numbers are preliminary: they stand beside the official ones, " \
      "with a dashed line and a hollow dot in the charts."
  end

  def self.summary(run, targets)
    commit = run.sigfactory.to_s
    failed = targets.select { (row = run.targets[_1]) && !row["status"].to_i.zero? }
    warning = if failed.empty? then ""
              else
                " <strong class=\"bad\">The latest run failed on #{h(failed.map { NAMES.fetch(_1, _1) }.join(', '))}.</strong> " \
                  "Their values are from the last run that did not fail."
              end
    "<p class=\"note\">Latest run <a href=\"#{REPOSITORY}/tree/targets/runs/#{h(run.name)}\">#{h(day(run.at))}</a>, " \
      "sigfactory <a href=\"#{REPOSITORY}/commit/#{h(commit)}\">#{h(commit[0, 7])}</a>.#{warning}#{preliminary_note(run)}</p>"
  end

  # The first chart of the first two sections as big numbers, a tile per
  # target.
  def self.hero(runs, targets)
    tiles = HERO.map { |id| SECTIONS.flat_map(&:last).find { _1.id == id } }.map do |chart|
      rows = targets.map do |target|
        point = current(series(runs, chart, target))
        number = if point.nil? then "<span class=\"dim\">–</span>"
                 elsif point.value.nil? then "<span class=\"why\">not measured: #{h(point.reason)}</span>"
                 else
                   counts = point.counts ? " <span class=\"dim\">#{h(point.counts.join(' of '))}</span>" : ""
                   "<span>#{counts} <span class=\"big\">#{link(point, target, say(point.value, chart.format))}</span>#{early(series(runs, chart, target), target, chart)}</span>"
                 end
        "<div class=\"tile\"><span class=\"name\">#{swatch(targets, target)}#{h(NAMES.fetch(target, target))}</span>#{number}</div>"
      end
      goal = goals(chart).empty? ? "" : " <span class=\"dim\">(#{h(goals(chart).map { "#{_2} #{say(_1, chart.format)}" }.join(', '))})</span>"
      "<div class=\"hero\"><a class=\"plain\" href=\"##{chart.id}\"><strong>#{h(chart.title)}</strong></a>#{goal}#{rows.join}</div>"
    end
    "<div class=\"heroes\">#{tiles.join}</div>"
  end

  def self.legend(targets)
    items = targets.map { "<li>#{swatch(targets, _1)}#{h(NAMES.fetch(_1, _1))}</li>" }
    "<ul class=\"legend\">#{items.join}</ul>"
  end

  def self.slot(targets, target) = target == "sigfactory" ? 0 : targets.index(target) + 1

  def self.swatch(targets, target) = "<span class=\"swatch s#{slot(targets, target)}\"></span>"

  def self.section(runs, targets, title, note, charts)
    "<section><h2>#{h(title)}</h2><p class=\"note\">#{code(note)}</p>" \
      "<div class=\"charts\">#{charts.map { figure(runs, targets, _1) }.join}</div></section>"
  end

  def self.kept(runs, targets)
    title, note, charts = KEPT
    "<details class=\"fold\"><summary><h2>#{h(title)}</h2></summary><p class=\"note\">#{h(note)}</p>" \
      "<div class=\"charts\">#{charts.map { figure(runs, targets, _1) }.join}</div></details>"
  end

  def self.figure(runs, targets, chart)
    lines = lines(runs, targets, chart)
    "<figure id=\"#{chart.id}\"><figcaption><strong>#{h(chart.title)}</strong>" \
      "<span class=\"what\">#{h(chart.note)}</span></figcaption>" \
      "#{svg(runs, targets, chart, lines)}#{latest(targets, chart, lines)}#{parts(runs, targets, chart)}#{stands_on(runs, targets, chart)}#{slot_split(runs, targets, chart)}</figure>"
  end

  WIDTH = 480
  HEIGHT = 200
  LEFT = 52
  RIGHT = 12
  TOP = 12
  BOTTOM = 28

  def self.svg(runs, targets, chart, lines)
    values = lines.values.flatten.filter_map(&:value)
    return "<p class=\"empty\">#{h(reason_of(lines) || 'No value yet.')}</p>" if values.empty?

    top = chart.format == :share ? 1.0 : nice([values.max, *goals(chart).map(&:first)].max)
    drawn = lines.values.flatten.reject(&:failed).map(&:run).uniq.sort_by(&:at)
    first = drawn.first.at
    span = [drawn.last.at - first, 1].max
    x = ->(time) { LEFT + ((time - first) / span * (WIDTH - LEFT - RIGHT)) }
    y = ->(value) { TOP + ((1 - (value.to_f / top)) * (HEIGHT - TOP - BOTTOM)) }
    parts = []
    [0, 0.25, 0.5, 0.75, 1].each do |share|
      tick = top * share
      parts << "<line class=\"grid\" x1=\"#{LEFT}\" x2=\"#{WIDTH - RIGHT}\" y1=\"#{y.(tick).round(1)}\" y2=\"#{y.(tick).round(1)}\"/>"
      next unless [0, 0.5, 1].include?(share)

      parts << "<text class=\"axis\" x=\"#{LEFT - 6}\" y=\"#{(y.(tick) + 4).round(1)}\" text-anchor=\"end\">#{h(say(tick, chart.format))}</text>"
    end
    parts.concat(days(first, drawn.last.at, x))
    goals(chart).each do |goal, label|
      gy = y.(goal).round(1)
      parts << "<line class=\"goal\" x1=\"#{LEFT}\" x2=\"#{WIDTH - RIGHT}\" y1=\"#{gy}\" y2=\"#{gy}\"/>"
      parts << "<text class=\"axis\" x=\"#{WIDTH - RIGHT}\" y=\"#{(gy + (gy < TOP + 14 ? 14 : -5)).round(1)}\" text-anchor=\"end\">#{h(label)} #{h(say(goal, chart.format))}</text>"
    end
    parts.concat(hover(drawn, lines, chart, x))
    lines.each do |target, points|
      klass = "s#{slot(targets, target)}"
      # A failed run is skipped, so the line goes on; a run with no number
      # breaks it.
      points.reject { _1.failed || !_1.run.official? }.chunk_while { |a, b| !a.value.nil? && !b.value.nil? }.each do |run|
        shown = run.reject { _1.value.nil? }
        next if shown.size < 2

        path = shown.map { "#{x.(_1.run.at).round(1)},#{y.(_1.value).round(1)}" }.join(" ")
        parts << "<polyline class=\"line #{klass}\" points=\"#{path}\"/>"
      end
      point = current(points)
      parts << "<circle class=\"dot #{klass}\" cx=\"#{x.(point.run.at).round(1)}\" cy=\"#{y.(point.value).round(1)}\" r=\"4\"/>" if point&.value
      # The preliminary runs come after the official ones: a dashed line
      # from the last official value, and a hollow dot at the newest.
      early = preliminary(points) or next
      tail = points.select { !_1.failed && !_1.run.official? && _1.value }
      tail.unshift(point) if point&.value
      if tail.size > 1
        parts << "<polyline class=\"line early #{klass}\" points=\"#{tail.map { "#{x.(_1.run.at).round(1)},#{y.(_1.value).round(1)}" }.join(' ')}\"/>"
      end
      parts << "<circle class=\"dot early #{klass}\" cx=\"#{x.(early.run.at).round(1)}\" cy=\"#{y.(early.value).round(1)}\" r=\"4\"/>"
    end
    "<svg viewBox=\"0 0 #{WIDTH} #{HEIGHT}\" role=\"img\" aria-label=\"#{h(chart.title)}\">#{parts.join}</svg>"
  end

  # A label and a faint line at each midnight UTC, at most seven labels.
  def self.days(first, last, x)
    start = Time.utc(first.utc.year, first.utc.month, first.utc.day) + DAY
    marks = (0..).lazy.map { start + (_1 * DAY) }.take_while { _1 <= last }.to_a
    every = (marks.size / 7.0).ceil.clamp(1, nil)
    marks.each_with_index.flat_map do |mark, index|
      mx = x.(mark).round(1)
      tick = "<line class=\"day\" x1=\"#{mx}\" x2=\"#{mx}\" y1=\"#{TOP}\" y2=\"#{HEIGHT - BOTTOM}\"/>"
      next [tick] unless (index % every).zero?

      [tick, "<text class=\"axis\" x=\"#{mx}\" y=\"#{HEIGHT - 8}\" text-anchor=\"middle\">#{h(mark.strftime('%m-%d'))}</text>"]
    end
  end

  # One band per run, as wide as the space to its neighbors. Hovering it
  # shows a line at the run and the value of each target there.
  def self.hover(drawn, lines, chart, x)
    xs = drawn.map { x.(_1.at) }
    drawn.each_with_index.map do |run, index|
      left = index.zero? ? LEFT : (xs[index - 1] + xs[index]) / 2
      right = index == drawn.size - 1 ? WIDTH - RIGHT : (xs[index] + xs[index + 1]) / 2
      said = lines.map do |target, points|
        point = points.find { _1.run == run }
        value = if point.nil? then "–"
                elsif point.failed then "failed"
                elsif point.value.nil? then "not measured"
                else said(point, chart.format)
                end
        "#{NAMES.fetch(target, target)}: #{value}"
      end
      "<g class=\"run\"><title>#{h(([day(run.at)] + said).join("\n"))}</title>" \
        "<rect x=\"#{left.round(1)}\" y=\"#{TOP}\" width=\"#{[right - left, 1].max.round(1)}\" height=\"#{HEIGHT - TOP - BOTTOM}\"/>" \
        "<line x1=\"#{xs[index].round(1)}\" x2=\"#{xs[index].round(1)}\" y1=\"#{TOP}\" y2=\"#{HEIGHT - BOTTOM}\"/></g>"
    end
  end

  def self.reason_of(lines) = lines.values.flatten.reverse.find(&:reason)&.reason

  # The value of each line now, with its change over the last day, or the
  # reason it has none. A value older than the newest one in the chart says
  # its time, since the runs after it failed on that target.
  def self.latest(targets, chart, lines)
    newest = lines.values.filter_map { current(_1)&.run&.at }.max
    # A share has a column for the counts it is made of.
    counted = lines.values.any? { current(_1)&.counts }
    rows = lines.filter_map do |target, points|
      point = current(points) or next
      cell = if point.value.nil?
               "<td colspan=\"#{counted ? 3 : 2}\" class=\"why\">not measured: #{h(point.reason)}</td>"
             else
               day = points.reverse.find { !_1.failed && _1.run.at <= point.run.at - DAY && _1.value }
               old = point.run.at == newest ? "" : " <span class=\"dim\">(#{h(day(point.run.at))})</span>"
               count = counted ? "<td class=\"num\">#{h(point.counts&.join(' of '))}</td>" : ""
               "<td class=\"num\">#{link(point, target, say(point.value, chart.format))}#{old}#{early(points, target, chart)}</td>#{count}" \
                 "<td class=\"num\">#{change(point, day, chart.format)}</td>"
             end
      "<tr><th scope=\"row\">#{swatch(targets, target)}#{h(NAMES.fetch(target, target))}</th>#{cell}</tr>"
    end
    count = counted ? "<th class=\"num\">count</th>" : ""
    "<table><thead><tr><th></th><th class=\"num\">latest</th>#{count}<th class=\"num\">in a day</th></tr></thead><tbody>#{rows.join}</tbody></table>"
  end

  # The latest value split into its parts, largest first, a bar for each.
  # The parts come from the newest run that wrote them. Runs before the
  # split was kept wrote only the total, so until one does there is no list.
  def self.parts(runs, targets, chart)
    return "" unless chart.parts

    found, run = runs.select(&:official?).reverse_each.lazy.filter_map do |each|
      split = targets.filter_map { each.targets.dig(_1, "kpi", chart.parts.group, chart.parts.key) }.first
      [split, each] if split
    end.first
    return "" unless found

    top = found.values.max.to_f
    kinds = found.group_by { |part, _| chart.parts.kind&.call(part) }
    bodies = kinds.sort_by { |kind, _| KINDS.index(kind) || KINDS.size }.map do |kind, members|
      rows = members.sort_by { |part, count| [-count, part] }.map do |part, count|
        name = chart.parts.name.call(part)
        "<tr title=\"#{h("#{name}: #{count}")}\"><th scope=\"row\">#{named(name, chart.parts.about&.[](part), part)}</th>" \
          "<td class=\"bar\"><span style=\"width: #{(count / top * 100).round(1)}%\"></span></td><td class=\"num\">#{count}</td></tr>"
      end
      head = kind ? "<tr class=\"kind\"><th scope=\"rowgroup\" colspan=\"2\">#{h(kind)} <span class=\"dim\">(#{members.size})</span></th>" \
                    "<td class=\"num\">#{members.sum { _2 }}</td></tr>" : ""
      "<tbody>#{head}#{rows.join}</tbody>"
    end
    "<details class=\"parts\" open><summary>#{h(chart.parts.heading)} <span class=\"dim\">(#{h(day(run.at))})</span></summary>" \
      "<table>#{bodies.join}</table></details>"
  end

  # For each target, the methods the gem types split by what their types
  # stand on, as one bar in two parts, from the newest run that did not
  # fail and has the split. It counts the gem's own rounds, which type
  # fewer methods than the chart above, so it says its own total.
  def self.stands_on(runs, targets, chart)
    return "" unless chart.stands_on

    rows = targets.filter_map do |target|
      run = runs.reverse.find { (row = _1.targets[target]) && _1.official? && row["status"].to_i.zero? && row.dig("kpi", "gamma", "methods_typed") }
      next unless run

      split = run.targets[target].dig("kpi", "gamma")
      sure, assumed, typed = split.values_at("unconditional", "conditional", "methods_typed")
      width = ->(n) { typed.positive? ? (n * 100.0 / typed).round(1) : 0 }
      bar = "<span class=\"sure\" style=\"width: #{width.(sure)}%\"></span><span class=\"assumed\" style=\"width: #{width.(assumed)}%\"></span>"
      "<tr title=\"#{h("#{NAMES.fetch(target, target)}: #{sure} on facts and core signatures, #{assumed} also on a library hypothesis, #{day(run.at)}")}\">" \
        "<th scope=\"row\">#{swatch(targets, target)}#{h(NAMES.fetch(target, target))}</th><td class=\"stack\"><div>#{bar}</div></td>" \
        "<td class=\"num\">#{sure} + #{assumed} = #{typed}</td></tr>"
    end
    return "" if rows.empty?

    "<details class=\"parts\" open><summary>What the gem's types stand on</summary>" \
      "<p class=\"what\"><span class=\"key sure\"></span>the booted app's facts and the core and standard library signatures alone (a theorem) " \
      "<span class=\"key assumed\"></span>also a hypothesis about a library that a shipped contract assumes (a conditional theorem). " \
      "It counts what the gem's own rounds type, so its total can differ from the chart above.</p>" \
      "<table><tbody>#{rows.join}</tbody></table></details>"
  end

  # The newest run of each target that did not fail and wrote the slots.
  def self.slot_runs(runs, targets)
    targets.filter_map do |target|
      run = runs.reverse.find { (row = _1.targets[target]) && _1.official? && row["status"].to_i.zero? && row.dig("kpi", "slots", "total") }
      [target, run, run.targets[target].dig("kpi", "slots")] if run
    end
  end

  SLOT_NAMES = { "results" => "Method results", "parameters" => "Parameters", "ivars" => "Instance variables" }.freeze

  # Under the slots chart: each kind's count, and a bar per target of what
  # the typed slots stand on, with the untyped rest after it.
  def self.slot_split(runs, targets, chart)
    return "" unless chart.slots

    found = slot_runs(runs, targets)
    return "" if found.empty?

    head = SLOT_NAMES.values.map { "<th class=\"num\">#{h(_1)}</th>" }.join
    kinds = found.map do |target, run, slots|
      cells = SLOT_NAMES.keys.map do |kind|
        typed, total = slots.dig("by_kind", kind).values_at("typed", "total")
        "<td class=\"num\" title=\"#{h("#{SLOT_NAMES[kind]}: #{typed} of #{total}, #{day(run.at)}")}\">#{typed} of #{total}</td>"
      end
      "<tr><th scope=\"row\">#{swatch(targets, target)}#{h(NAMES.fetch(target, target))}</th>#{cells.join}</tr>"
    end
    bars = found.map do |target, run, slots|
      unless slots["gamma"]
        next "<tr><th scope=\"row\">#{swatch(targets, target)}#{h(NAMES.fetch(target, target))}</th>" \
             "<td colspan=\"2\" class=\"why\">not measured: #{h(slots.dig('reasons', 'gamma') || 'the run wrote no slots.gamma')}</td></tr>"
      end

      sure, assumed = slots["gamma"].values_at("unconditional", "conditional")
      total = slots["total"]
      width = ->(n) { total.positive? ? (n * 100.0 / total).round(1) : 0 }
      bar = "<span class=\"sure\" style=\"width: #{width.(sure)}%\"></span><span class=\"assumed\" style=\"width: #{width.(assumed)}%\"></span>"
      "<tr title=\"#{h("#{NAMES.fetch(target, target)}: #{sure} on facts and core signatures, #{assumed} also on a library hypothesis, " \
                      "#{total - sure - assumed} untyped, #{day(run.at)}")}\">" \
        "<th scope=\"row\">#{swatch(targets, target)}#{h(NAMES.fetch(target, target))}</th><td class=\"stack whole\"><div>#{bar}</div></td>" \
        "<td class=\"num\">#{sure} + #{assumed} of #{total}</td></tr>"
    end
    # One reason in place of a row per target when no target has the split.
    reasons = found.map { |_, _, slots| slots["gamma"] ? nil : slots.dig("reasons", "gamma") }
    footing = if reasons.none?(&:nil?) && reasons.uniq.size == 1
                "<p class=\"why\">not measured: #{h(reasons.first || 'the run wrote no slots.gamma')}</p>"
              else
                "<table><tbody>#{bars.join}</tbody></table>"
              end
    "<details class=\"parts\" open><summary>By kind</summary>" \
      "<table><thead><tr><th></th>#{head}</tr></thead><tbody>#{kinds.join}</tbody></table></details>" \
      "<details class=\"parts\" open><summary>What the typed slots stand on</summary>" \
      "<p class=\"what\"><span class=\"key sure\"></span>the booted app's facts and the core and standard library signatures alone (a theorem) " \
      "<span class=\"key assumed\"></span>also a hypothesis about a library that a shipped contract assumes (a conditional theorem). " \
      "The bar's full width is every slot, so the space after it is what stays untyped.</p>" \
      "#{footing}</details>#{causes(found, targets)}"
  end

  # What would raise the share: each cause that keeps slots untyped, with
  # the slots it alone keeps untyped in each target, which get a type once
  # it goes away. A slot that two causes hold is in neither's count.
  def self.causes(found, targets)
    alone = Hash.new { |all, cause| all[cause] = {} }
    held = Hash.new(0)
    found.each do |target, _, slots|
      slots["causes"].each do |row|
        alone[row["cause"]][target] = row["freed_alone"]
        held[row["cause"]] += row["untyped"]
      end
    end
    return "" if alone.empty?

    shown = found.map(&:first)
    head = shown.map { "<th class=\"num\">#{swatch(targets, _1)}#{h(NAMES.fetch(_1, _1))}</th>" }.join
    rows = alone.sort_by { |cause, by| [-by.values.sum, -held[cause], cause] }.map do |cause, by|
      cells = shown.map { |target| by[target] ? "<td class=\"num\">+#{by[target]}</td>" : "<td class=\"num dim\">–</td>" }
      "<tr><th scope=\"row\" class=\"cause\">#{h(cause)}</th>#{cells.join}<td class=\"num dim\">#{held[cause]}</td></tr>"
    end
    "<details class=\"parts\" open><summary>What would raise it</summary>" \
      "<p class=\"what\">Each cause that keeps slots untyped. A number is the slots that cause alone keeps untyped in that app, " \
      "which get a type once it goes away. A slot that two causes hold counts for neither, so the numbers do not add up to the untyped slots. " \
      "The last column is every slot the cause holds, in all the apps.</p>" \
      "<div class=\"wide\"><table><thead><tr><th>Cause</th>#{head}<th class=\"num\">holds</th></tr></thead>" \
      "<tbody>#{rows.first(CAUSES_SHOWN).join}</tbody></table></div>#{more_causes(rows, head)}</details>"
  end

  # An app has a hundred causes or more, most of them holding a few slots,
  # so the table shows those that free the most and folds the rest.
  CAUSES_SHOWN = 15

  def self.more_causes(rows, head)
    return "" if rows.size <= CAUSES_SHOWN

    "<details><summary class=\"dim\">#{rows.size - CAUSES_SHOWN} more causes</summary>" \
      "<div class=\"wide\"><table><thead><tr><th>Cause</th>#{head}<th class=\"num\">holds</th></tr></thead><tbody>#{rows.drop(CAUSES_SHOWN).join}</tbody></table></div></details>"
  end

  def self.link(point, target, text)
    return h(text) if target == "sigfactory"

    "<a href=\"#{REPOSITORY}/blob/targets/runs/#{h(point.run.name)}/#{h(target)}.json\">#{h(text)}</a>"
  end

  def self.change(point, other, format)
    return "<span class=\"dim\">–</span>" unless other

    delta = point.value - other.value
    return "±0" if delta.zero?

    "#{delta.positive? ? '+' : '−'}#{say(delta.abs, format == :share ? :points : format)}"
  end

  def self.health(runs, targets)
    recent = runs.last(20).reverse
    head = targets.map { "<th>#{h(NAMES.fetch(_1, _1))}</th>" }.join
    rows = recent.map do |run|
      cells = targets.map do |target|
        row = run.targets[target]
        next "<td class=\"dim\">–</td>" unless row

        row["status"].to_i.zero? ? "<td>ok</td>" : "<td class=\"bad\">failed #{h(row["status"])}</td>"
      end
      "<tr><th scope=\"row\" title=\"#{h(run.name)}\">#{h(run.at.utc.strftime("%m-%d %H:%M"))} #{h(run.name[-7, 7])}</th>#{cells.join}</tr>"
    end
    "<details class=\"fold\"><summary><h2>Health</h2></summary><p class=\"note\">Each run, newest first. Times are UTC, and a failed run shows its exit status.</p>" \
      "<div class=\"wide\"><table><thead><tr><th>run</th>#{head}</tr></thead><tbody>#{rows.join}</tbody></table></div></details>"
  end

  # The README's badges: the last value the first target that has it gave.
  # The rename badge is no longer in the README, and stays for links to it.
  def self.badges(runs)
    targets = targets(runs)
    typed = find(runs, targets, ratio("types", "methods_typed", "methods"))
    false_lines = find(runs, targets, at("everything_on", "check_false"))
    rename = find(runs, targets, at("rename", "share_of_free"))
    theorems = find(runs, targets, at("trust", "lean_theorems"), shared: true)
    {
      "badge-typed-methods.json" => badge("methods with a type", typed && say(typed, :share), "blue"),
      "badge-false-lines.json" => badge("false findings", false_lines&.to_s, false_lines&.zero? ? "brightgreen" : "orange"),
      "badge-rename.json" => badge("rename (free names)", rename && say(rename, :share), rename && rename >= 0.9 ? "brightgreen" : "orange"),
      "badge-theorems.json" => badge("Lean theorems", theorems&.to_s, "blue")
    }
  end

  # The value of the first target that has it, in the last run that did
  # not fail for that target.
  def self.find(runs, targets, value, shared: false)
    targets.each do |target|
      run = runs.reverse.find { (row = _1.targets[target]) && _1.official? && (shared || row["status"].to_i.zero?) }
      found = run && value.call(run.targets[target]["kpi"] || {}).first
      return found unless found.nil?
    end
    nil
  end

  def self.badge(label, message, color)
    { "schemaVersion" => 1, "label" => label, "message" => message || "not measured", "color" => message ? color : "lightgrey" }
  end

  def self.nice(max)
    return 1 if max <= 0

    step = 10**Math.log10(max).floor
    [1, 2, 2.5, 5, 10].map { _1 * step }.find { _1 >= max }
  end

  def self.say(value, format)
    case format
    when :share then "#{trim(value * 100)}%"
    when :points then "#{trim(value * 100)} pt"
    when :seconds then value >= 120 ? "#{(value / 60.0).round(1)} min" : "#{value.round} s"
    else value.is_a?(Float) && value != value.round ? value.round(1).to_s : value.round.to_s
    end
  end

  def self.said(point, format) = point.counts ? "#{say(point.value, format)} (#{point.counts.join(' of ')})" : say(point.value, format)

  def self.trim(number) = number.round(1).then { _1 == _1.round ? _1.round.to_s : _1.to_s }

  def self.day(time) = time.utc.strftime("%m-%d %H:%M UTC")

  ESCAPES = { "&" => "&amp;", "<" => "&lt;", ">" => "&gt;", '"' => "&quot;", "'" => "&#39;" }.freeze

  def self.h(text) = text.to_s.gsub(/[&<>"']/, ESCAPES)

  # Text in backticks as code, the rest escaped.
  def self.code(text) = h(text).gsub(/`([^`]+)`/, '<code>\1</code>')

  # Slots 1 to 4 of a validated categorical palette, a step for each mode.
  STYLE = <<~CSS
    .viz-root { color-scheme: light; --surface-1: #ffffff; --text-primary: #191919; --text-secondary: #666666; --grid: #ececec;
      --s1: #257de0; --s2: #f47230; --s3: #00b894; --s4: #f2a600; --bad: #c62828; }
    @media (prefers-color-scheme: dark) { .viz-root { color-scheme: dark; --surface-1: #191919; --text-primary: #efefef;
      --text-secondary: #9c9c9c; --grid: #2c2c2c; --s1: #338ced; --s2: #e76624; --s3: #00a888; --s4: #d28e05; --bad: #ef6c6c; } }
    html, body { margin: 0; }
    body { background: var(--surface-1, #fff); }
    .viz-root { background: var(--surface-1); color: var(--text-primary); max-width: 1040px; margin: 0 auto; padding: 16px;
      font: 15px/1.5 system-ui, -apple-system, "Segoe UI", sans-serif; }
    h1 { font-size: 1.6rem; margin: 0 0 8px; }
    h2 { font-size: 1.25rem; margin: 0; }
    section, details.fold { margin-top: 32px; }
    a { color: inherit; }
    a.plain { text-decoration: none; }
    code { font-size: 0.9em; }
    .note, .dim, .axis, .what { color: var(--text-secondary); }
    .note { margin: 4px 0 0; }
    .charts { display: grid; grid-template-columns: repeat(auto-fill, minmax(min(100%, 460px), 1fr)); gap: 8px 32px; }
    figure { margin: 16px 0 8px; min-width: 0; }
    figcaption strong { display: block; }
    .what { display: block; font-size: 0.85rem; min-height: 2.6em; }
    svg { display: block; width: 100%; height: auto; margin-top: 6px; }
    .grid { stroke: var(--grid); stroke-width: 1; }
    .day { stroke: var(--grid); stroke-width: 1; stroke-dasharray: 2 3; }
    .goal { stroke: var(--text-secondary); stroke-width: 1.5; stroke-dasharray: 6 4; }
    .axis { font-size: 14px; fill: var(--text-secondary); }
    .line { fill: none; stroke-width: 2; stroke-linejoin: round; stroke-linecap: round; }
    .dot { stroke: var(--surface-1); stroke-width: 2; }
    .run rect { fill: transparent; }
    .run line { stroke: var(--text-secondary); stroke-width: 1; visibility: hidden; }
    .run:hover line { visibility: visible; }
    .line.s0 { stroke: var(--text-primary); } .dot.s0 { fill: var(--text-primary); } .swatch.s0 { background: var(--text-primary); }
    .line.s1 { stroke: var(--s1); } .dot.s1 { fill: var(--s1); }
    .line.s2 { stroke: var(--s2); } .dot.s2 { fill: var(--s2); }
    .line.s3 { stroke: var(--s3); } .dot.s3 { fill: var(--s3); }
    .line.s4 { stroke: var(--s4); } .dot.s4 { fill: var(--s4); }
    .swatch { display: inline-block; width: 12px; height: 12px; border-radius: 2px; margin-right: 6px; vertical-align: -1px; }
    .swatch.s1 { background: var(--s1); } .swatch.s2 { background: var(--s2); } .swatch.s3 { background: var(--s3); } .swatch.s4 { background: var(--s4); }
    .legend { list-style: none; padding: 0; margin: 12px 0; display: flex; flex-wrap: wrap; gap: 4px 16px; }
    table { border-collapse: collapse; width: 100%; font-size: 0.9rem; margin-top: 4px; }
    th, td { text-align: left; padding: 3px 6px; border-bottom: 1px solid var(--grid); vertical-align: top; }
    thead th { color: var(--text-secondary); font-weight: normal; font-size: 0.8rem; }
    .num { text-align: right; font-variant-numeric: tabular-nums; white-space: nowrap; }
    .why { color: var(--text-secondary); font-size: 0.85rem; }
    .bad { color: var(--bad); }
    .empty { color: var(--text-secondary); padding: 12px 0; }
    .wide { overflow-x: auto; }
    .wide table { font-size: 0.85rem; }
    th[scope=row] { white-space: nowrap; font-weight: normal; }
    summary { cursor: pointer; }
    summary h2 { display: inline; }
    .heroes { display: grid; grid-template-columns: repeat(auto-fill, minmax(min(100%, 460px), 1fr)); gap: 8px 32px; }
    .hero { margin: 12px 0; }
    .tile { display: flex; justify-content: space-between; align-items: baseline; gap: 12px; padding: 4px 0;
      border-bottom: 1px solid var(--grid); }
    .tile .name { white-space: nowrap; }
    .tile .why { text-align: right; }
    .big { font-size: 1.8rem; font-weight: 600; font-variant-numeric: tabular-nums; }
    .big a { text-decoration: none; }
    .related { padding-left: 20px; margin: 8px 0 0; }
    .related li { margin: 4px 0; }
    td.stack { width: 50%; vertical-align: middle; }
    td.stack div { display: flex; } td.stack span { flex: none; height: 10px; }
    .sure { background: var(--text-secondary); border-radius: 0; }
    .assumed { background: transparent; box-shadow: inset 0 0 0 1.5px var(--text-secondary); border-radius: 0 4px 4px 0; }
    td.stack .sure + .assumed { border-left: 2px solid var(--surface-1); }
    td.stack.whole div { background: var(--grid); border-radius: 0 4px 4px 0; }
    .key { display: inline-block; width: 12px; height: 10px; margin: 0 4px 0 8px; vertical-align: -1px; }
    .key.sure { margin-left: 0; }
    .parts { margin-top: 8px; }
    .parts summary { font-size: 0.9rem; }
    .parts th[scope=row] { width: 40%; }
    th.cause { white-space: normal; min-width: 14em; }
    .foot { margin: 56px auto 8px; text-align: center; }
    .foot .rule { display: flex; align-items: center; gap: 10px; width: 80%; margin: 0 auto 18px; color: var(--text-secondary); }
    .foot .line { flex: 1; height: 1px; background: linear-gradient(90deg, transparent, currentColor 75%); }
    .foot .gem ~ .line { background: linear-gradient(90deg, currentColor 25%, transparent); }
    .foot .dot { flex: none; width: 5px; height: 5px; border-radius: 50%; background: currentColor; }
    .foot .gem { flex: none; width: 9px; height: 9px; margin: 0 4px; border: 1px solid currentColor; transform: rotate(45deg); }
    .foot p { margin: 0; font-size: 0.85rem; letter-spacing: 0.08em; }
    .foot a { color: var(--text-secondary); text-decoration: none; }
    .foot a:hover, .foot a:focus-visible { color: var(--text-primary); text-decoration: underline; text-underline-offset: 3px; }
    .line.early { stroke-dasharray: 4 4; }
    .dot.early { fill: var(--surface-1); stroke-width: 2; }
    .dot.early.s1 { stroke: var(--s1); } .dot.early.s2 { stroke: var(--s2); } .dot.early.s3 { stroke: var(--s3); } .dot.early.s4 { stroke: var(--s4); }
    .dot.early.s0 { stroke: var(--text-primary); }
    .early-value { display: block; font-size: 0.75rem; font-weight: normal; color: var(--text-secondary); }
    .about-open { font: inherit; color: inherit; background: none; border: 0; padding: 0; cursor: pointer; text-align: left;
      text-decoration: underline dotted var(--text-secondary); text-underline-offset: 3px; }
    .about-open .info { display: inline-grid; place-items: center; width: 1.1em; height: 1.1em; margin-left: 6px; border-radius: 50%;
      font-size: 0.75em; font-style: italic; font-weight: 600; color: var(--surface-1); background: var(--text-secondary); vertical-align: 1px; }
    .about-open:hover .info, .about-open:focus-visible .info { background: var(--text-primary); }
    .about { width: min(92vw, 440px); margin: auto; padding: 16px 20px; border: 1px solid var(--grid); border-radius: 12px;
      background: var(--surface-1); color: var(--text-primary); box-shadow: 0 12px 40px rgb(0 0 0 / 0.22); font-size: 0.9rem; line-height: 1.5;
      white-space: normal; font-weight: normal; }
    .about::backdrop { background: rgb(0 0 0 / 0.25); backdrop-filter: blur(2px); }
    .about:popover-open { animation: about-in 140ms ease-out; }
    @keyframes about-in { from { opacity: 0; transform: translateY(6px) scale(0.98); } }
    .about-head { display: flex; justify-content: space-between; align-items: baseline; gap: 12px; font-size: 1rem; }
    .about-close { font: inherit; font-size: 1.3rem; line-height: 1; color: var(--text-secondary); background: none; border: 0; cursor: pointer; padding: 0 2px; }
    .about ul { padding-left: 18px; margin: 8px 0; } .about li { margin: 4px 0; } .about p { margin: 8px 0 0; }
    .about:not(:popover-open) { display: none; }
    .parts tr.kind > * { padding-top: 12px; font-weight: 600; border-bottom: 1px solid var(--grid); }
    td.bar { width: 50%; vertical-align: middle; }
    td.bar span { display: block; height: 10px; min-width: 2px; border-radius: 0 4px 4px 0; background: var(--text-secondary); }
  CSS
end

if $PROGRAM_NAME == __FILE__
  history, folder, reviews = ARGV
  abort "usage: dashboard.rb <kpi.jsonl> <folder> [<bin/review-pending --json --all>]" unless history && folder
  # The pages workflow always names the list, and a list it names but
  # cannot read stops the build, so no run awaiting review shows as
  # official. Run by hand without it, every run is official.
  pending = reviews && JSON.parse(File.read(reviews)).fetch("pending")
  Dashboard.build(File.read(history, encoding: "UTF-8"), folder, pending:)
end
