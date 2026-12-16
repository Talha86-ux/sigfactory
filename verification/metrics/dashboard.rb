# frozen_string_literal: true

# The dashboard of the KPIs that docs/metrics.md defines: kpi.jsonl from
# the targets branch in, one static page and the README's badges out.
#   ruby verification/metrics/dashboard.rb <kpi.jsonl> <folder>
# It reads nothing else and runs nothing, so the page is the same for the
# same file. The page is one column, for a phone first: one line chart per
# KPI, one line per target, the latest value of each target with its change
# from the run before and from a day before, and the reason where a number
# is missing. A failed run is a mark on the axis, never a zero. The charts
# are inline SVG, so the page loads nothing from anywhere else.

require "json"
require "time"
require "fileutils"

module Dashboard
  REPOSITORY = "https://github.com/meganemura/sigfactory"
  # Each target keeps its color on every chart, in the order of
  # docs/goals.md, so a color names one app wherever it is.
  TARGETS = %w[codetriage lobsters writebook campfire].freeze
  NAMES = { "codetriage" => "CodeTriage", "lobsters" => "Lobsters", "writebook" => "Writebook", "campfire" => "Campfire",
            "sigfactory" => "sigfactory" }.freeze
  DAY = 24 * 60 * 60

  # One chart: where its number is in a target's KPIs, and how to say it.
  Chart = Data.define(:id, :title, :label, :value, :format, :goal, :shared)

  def self.chart(id, title, label, value:, format: :count, goal: nil, shared: false) =
    Chart.new(id:, title:, label:, value:, format:, goal:, shared:)

  # The value of a group's key, or nil with the reason the KPIs give.
  def self.at(group, key)
    lambda do |kpi|
      found = kpi[group] || {}
      value = found[key]
      [value, value.nil? ? found.dig("reasons", key) || found.dig("reasons", "all") || "the run wrote no #{group}.#{key}" : nil]
    end
  end

  def self.part(group, whole, key)
    lambda do |kpi|
      found = kpi[group] || {}
      value = found.dig(whole, key)
      [value, value.nil? ? found.dig("reasons", whole) || "the run wrote no #{group}.#{whole}.#{key}" : nil]
    end
  end

  def self.ratio(group, part, whole)
    lambda do |kpi|
      found = kpi[group] || {}
      a = found[part]
      b = found[whole]
      next [a.to_f / b, nil] if a && b&.positive?

      [nil, found.dig("reasons", a.nil? ? part : whole) || "the run wrote no #{group}.#{part}"]
    end
  end

  def self.graded(group = "check")
    lambda do |kpi|
      found = kpi[group] || {}
      # The verdicts count places, which a repeated finding has several of.
      lines = found["places"]
      ungraded = found["ungraded"]
      next [(lines - ungraded).to_f / lines, nil] if lines&.positive? && ungraded

      [nil, found.dig("reasons", "false") || found.dig("reasons", "lines")]
    end
  end

  def self.lean_gaps
    lambda do |kpi|
      found = kpi["trust"] || {}
      sorry = found["lean_sorry"]
      axioms = found["lean_axioms"]
      sorry && axioms ? [sorry + axioms, nil] : [nil, found.dig("reasons", "all") || "the run wrote no Lean counts"]
    end
  end

  SECTIONS = [
    ["The goals", "ゴール", [
      chart("goal-rename", "Goal 2: renamable share of free names", "外から決まらない名前のうち rename できる割合", format: :share, goal: 0.9, value: at("rename", "share_of_free")),
      chart("goal-rename-all-on", "Goal 2 with everything on: types from bodies, templates, and tests", "型の推論・テンプレート・テストを全部入れたときの rename できる割合", format: :share, goal: 0.9, value: at("everything_on", "share_of_free")),
      chart("goal-false", "Goal 1: false check lines", "うその指摘の行数", goal: 0, value: at("check", "false")),
      chart("goal-graded", "Goal 1: share of check lines graded", "指摘のうち本物かうそかを決めた割合", format: :share, value: graded)
    ]],
    ["Rename", "rename", [
      chart("rename-all", "Renamable share of all methods", "全メソッドのうち rename できる割合", format: :share, value: at("rename", "share_of_all")),
      chart("rename-free", "Free names renamable", "rename できる自由な名前の数", value: at("rename", "free_renamable"))
    ]],
    ["Check lines", "check の行", [
      chart("check-off", "Check lines, every switch off", "スイッチを全部切ったときの行数", value: at("check", "switches_off")),
      chart("check-bodies", "Check lines, types from bodies on", "本文から型をつけたときの行数", value: at("check", "types_from_bodies")),
      chart("check-all", "Check lines, every switch on", "スイッチを全部入れたときの行数", value: at("check", "lines"))
    ]],
    # The tests stand apart from the app's lines until they are graded,
    # so the goals do not move with lines no one has read.
    ["Check lines in tests", "テストの check の行", [
      chart("tests-all", "Check lines in tests, every switch on", "テストも検査したときのテストの行数", value: at("check_tests", "lines")),
      chart("tests-false", "False check lines in tests", "テストのうその指摘の行数", value: at("check_tests", "false")),
      chart("tests-graded", "Share of check lines in tests graded", "テストの指摘のうち本物かうそかを決めた割合", format: :share, value: graded("check_tests"))
    ]],
    ["Types", "型", [
      chart("types-methods", "Own methods typed", "型がついた自分のメソッド", value: at("types", "methods_typed")),
      chart("types-ivars", "Instance variables typed", "型がついたインスタンス変数", value: at("types", "ivars_typed")),
      chart("types-untyped", "Untyped calls", "型のない呼び出し", value: at("types", "untyped_calls")),
      chart("hand-lines", "Hand-written signature lines", "手で書いたシグネチャの行数", value: at("hand_written", "signature_lines"))
    ]],
    ["What blocks rename", "rename を止めるもの", [
      chart("refused", "Refused methods", "断られたメソッド", value: at("refusals", "refused")),
      chart("refused-no-type", "Refused: no type", "断り: 型がない", value: part("refusals", "by_group", "no_type")),
      chart("refused-unchecked", "Refused: a file the checker did not read", "断り: 読まれないファイル", value: part("refusals", "by_group", "unchecked")),
      chart("freed-unread", "Freed if unread files went away", "読まれないファイルが無くなれば通る数", value: part("refusals", "freed_if_one_kind_went_away", "unread file")),
      chart("freed-no-type", "Freed if missing types went away", "型が無いのが無くなれば通る数", value: part("refusals", "freed_if_one_kind_went_away", "no type"))
    ]],
    ["What the checker reads", "検査器が読むもの", [
      chart("read-ruby", "Share of Ruby files read", "読まれる Ruby ファイルの割合", format: :share, value: ratio("read", "ruby_files_read", "ruby_files")),
      chart("read-templates", "Templates compiled", "コンパイルされたテンプレート", value: at("read", "templates_compiled"))
    ]],
    ["Trust", "契約の裏づけ", [
      chart("trust-shipped", "Shipped contracts", "gem に入った契約", shared: true, value: at("trust", "shipped_contracts")),
      chart("trust-contracts", "Contracts in verification/", "verification/ の契約", shared: true, value: at("trust", "contracts")),
      chart("trust-theorems", "Lean theorems", "Lean の定理", shared: true, value: at("trust", "lean_theorems")),
      chart("trust-gaps", "Lean sorry and axioms", "Lean の sorry と axiom", goal: 0, shared: true, value: lean_gaps),
      chart("trust-markers", "Bare markers", "メソッド名のない印", shared: true, value: part("trust", "premises", "marker"))
    ]],
    ["Speed", "速さ", [
      chart("speed-job", "Seconds of the measure job", "計測ジョブの秒数", format: :seconds, value: at("speed", "job_seconds")),
      chart("speed-stages", "Seconds of the steps, summed", "段の秒数の合計", format: :seconds, value: at("speed", "stage_seconds")),
      chart("speed-check", "Seconds of sigfactory check", "sigfactory check の秒数", format: :seconds, value: at("speed", "check_seconds"))
    ]]
  ].freeze

  # A run of one line of kpi.jsonl.
  Run = Data.define(:name, :at, :sigfactory, :targets)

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
  # has none, and whether the run failed.
  Point = Data.define(:run, :value, :reason, :failed)

  def self.series(runs, chart, target)
    runs.filter_map do |run|
      row = run.targets[target] or next
      failed = !row["status"].to_i.zero?
      next Point.new(run:, value: nil, reason: "the run failed (exit #{row['status']})", failed: true) if failed

      value, reason = chart.value.call(row["kpi"] || {})
      Point.new(run:, value:, reason: value.nil? ? reason : nil, failed: false)
    end
  end

  # The numbers that are the same for every target, from the first target
  # of each run that has them.
  def self.shared_series(runs, chart, targets)
    runs.filter_map do |run|
      found = targets.filter_map { (row = run.targets[_1]) && row["kpi"] && chart.value.call(row["kpi"]) }
      value, = found.find { !_1.first.nil? }
      Point.new(run:, value:, reason: value.nil? ? found.first&.last || "no target of the run has it" : nil, failed: false)
    end
  end

  def self.build(text, folder)
    runs = runs(text)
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
             [summary(last), hero(runs, targets), SECTIONS.map { section(runs, targets, *_1) }.join, health(runs, targets)].join
           end
    <<~HTML
      <!DOCTYPE html>
      <html lang="en">
      <head>
      <meta charset="utf-8">
      <meta name="viewport" content="width=device-width, initial-scale=1">
      <title>sigfactory KPIs</title>
      <style>#{STYLE}</style>
      </head>
      <body>
      <main class="viz-root">
      <h1>sigfactory KPIs</h1>
      <p class="note">The numbers of each scheduled run of the Targets workflow on main, as <a href="#{REPOSITORY}/blob/main/docs/metrics.md">docs/metrics.md</a> defines them. A missing number says why; it is never a zero.</p>
      <p class="note" lang="ja">Targets の定期 run ごとの数値です。測っていない値は 0 ではなく、理由を出しています。</p>
      #{legend(targets)}
      #{body}
      </main>
      </body>
      </html>
    HTML
  end

  def self.summary(run)
    commit = run.sigfactory.to_s
    "<p class=\"note\">Latest run <a href=\"#{REPOSITORY}/tree/targets/runs/#{h(run.name)}\">#{h(run.name)}</a>, " \
      "sigfactory <a href=\"#{REPOSITORY}/commit/#{h(commit)}\">#{h(commit[0, 7])}</a>.</p>"
  end

  # The two goals as big numbers, one line per target.
  def self.hero(runs, targets)
    SECTIONS.first.last.first(2).map do |chart|
      rows = targets.map do |target|
        point = series(runs, chart, target).last
        number = if point.nil? then "<span class=\"dim\">–</span>"
                 elsif point.value.nil? then "<span class=\"why\">#{point.failed ? 'failed' : 'not measured'}: #{h(point.reason)}</span>"
                 else "<span class=\"big\">#{link(point, target, say(point.value, chart.format))}</span>"
                 end
        "<div class=\"tile\"><span class=\"name\"><span class=\"swatch s#{slot(targets, target)}\"></span>" \
          "#{h(NAMES.fetch(target, target))}</span>#{number}</div>"
      end
      "<div class=\"hero\"><strong>#{h(chart.title)}</strong> <span class=\"dim\">(goal #{h(say(chart.goal, chart.format))})</span>" \
        "<span class=\"ja\" lang=\"ja\">#{h(chart.label)}</span>#{rows.join}</div>"
    end.join
  end

  def self.legend(targets)
    items = targets.map { "<li><span class=\"swatch s#{slot(targets, _1)}\"></span>#{h(NAMES.fetch(_1, _1))}</li>" }
    "<ul class=\"legend\">#{items.join}</ul>"
  end

  def self.slot(targets, target) = targets.index(target) + 1

  def self.section(runs, targets, title, label, charts)
    "<section><h2>#{h(title)}</h2><p class=\"ja\" lang=\"ja\">#{h(label)}</p>#{charts.map { figure(runs, targets, _1) }.join}</section>"
  end

  def self.figure(runs, targets, chart)
    lines = if chart.shared
              { "sigfactory" => shared_series(runs, chart, targets) }
            else
              targets.to_h { [_1, series(runs, chart, _1)] }
            end
    "<figure id=\"#{chart.id}\"><figcaption><strong>#{h(chart.title)}</strong>" \
      "<span class=\"ja\" lang=\"ja\">#{h(chart.label)}</span></figcaption>" \
      "#{svg(runs, targets, chart, lines)}#{latest(runs, chart, lines)}</figure>"
  end

  WIDTH = 420
  HEIGHT = 240
  LEFT = 60
  RIGHT = 16
  TOP = 16
  BOTTOM = 36

  def self.svg(runs, targets, chart, lines)
    values = lines.values.flatten.filter_map(&:value)
    return "<p class=\"empty\">#{h(reason_of(lines) || 'No value yet.')}</p>" if values.empty?

    top = chart.format == :share ? 1.0 : nice([values.max, chart.goal || 0].max)
    first = runs.first.at
    span = [runs.last.at - first, 1].max
    x = ->(time) { LEFT + ((time - first) / span * (WIDTH - LEFT - RIGHT)) }
    y = ->(value) { TOP + ((1 - (value.to_f / top)) * (HEIGHT - TOP - BOTTOM)) }
    base = HEIGHT - BOTTOM
    parts = []
    [0, top / 2.0, top].each do |tick|
      parts << "<line class=\"grid\" x1=\"#{LEFT}\" x2=\"#{WIDTH - RIGHT}\" y1=\"#{y.(tick).round(1)}\" y2=\"#{y.(tick).round(1)}\"/>"
      parts << "<text class=\"axis\" x=\"#{LEFT - 6}\" y=\"#{(y.(tick) + 4).round(1)}\" text-anchor=\"end\">#{h(say(tick, chart.format))}</text>"
    end
    parts << "<text class=\"axis\" x=\"#{LEFT}\" y=\"#{HEIGHT - 10}\">#{h(day(runs.first.at))}</text>"
    parts << "<text class=\"axis\" x=\"#{WIDTH - RIGHT}\" y=\"#{HEIGHT - 10}\" text-anchor=\"end\">#{h(day(runs.last.at))}</text>"
    if chart.goal
      gy = y.(chart.goal).round(1)
      parts << "<line class=\"goal\" x1=\"#{LEFT}\" x2=\"#{WIDTH - RIGHT}\" y1=\"#{gy}\" y2=\"#{gy}\"/>"
      parts << "<text class=\"axis\" x=\"#{WIDTH - RIGHT}\" y=\"#{(gy - 6).round(1)}\" text-anchor=\"end\">goal #{h(say(chart.goal, chart.format))}</text>"
    end
    lines.each do |target, points|
      klass = target == "sigfactory" ? "s0" : "s#{slot(targets, target)}"
      points.chunk_while { |a, b| !a.value.nil? && !b.value.nil? }.each do |run|
        drawn = run.reject { _1.value.nil? }
        next if drawn.size < 2

        path = drawn.map { "#{x.(_1.run.at).round(1)},#{y.(_1.value).round(1)}" }.join(" ")
        parts << "<polyline class=\"line #{klass}\" points=\"#{path}\"/>"
      end
      points.each do |point|
        px = x.(point.run.at).round(1)
        name = NAMES.fetch(target, target)
        if point.failed
          parts << "<g class=\"failed #{klass}\"><title>#{h("#{name}, #{point.run.name}: #{point.reason}")}</title>" \
                   "<path d=\"M#{px - 5},#{base - 5} l10,10 m0,-10 l-10,10\"/></g>"
        elsif point.value
          parts << "<circle class=\"dot #{klass}\" cx=\"#{px}\" cy=\"#{y.(point.value).round(1)}\" r=\"4\">" \
                   "<title>#{h("#{name}, #{point.run.name}: #{say(point.value, chart.format)}")}</title></circle>"
        end
      end
    end
    "<svg viewBox=\"0 0 #{WIDTH} #{HEIGHT}\" role=\"img\" aria-label=\"#{h(chart.title)}\">#{parts.join}</svg>"
  end

  def self.reason_of(lines) = lines.values.flatten.reverse.find(&:reason)&.reason

  # The latest value of each line, with its change from the run before and
  # from a day before, or the reason it has none.
  def self.latest(runs, chart, lines)
    rows = lines.filter_map do |target, points|
      point = points.last or next
      name = NAMES.fetch(target, target)
      cell = if point.value.nil?
               "<td colspan=\"3\" class=\"why\">#{point.failed ? 'failed' : 'not measured'}: #{h(point.reason)}</td>"
             else
               before = points[0...-1].reverse.find(&:value)
               day = points.reverse.find { _1.run.at <= point.run.at - DAY && _1.value }
               "<td class=\"num\">#{link(point, target, say(point.value, chart.format))}</td>" \
                 "<td class=\"num\">#{change(point, before, chart.format)}</td><td class=\"num\">#{change(point, day, chart.format)}</td>"
             end
      "<tr><th scope=\"row\"><span class=\"swatch #{target == 'sigfactory' ? 's0' : "s#{slot(targets(runs), target)}"}\"></span>" \
        "#{h(name)}</th>#{cell}</tr>"
    end
    "<table><thead><tr><th></th><th>latest</th><th>vs last run</th><th>vs a day before</th></tr></thead><tbody>#{rows.join}</tbody></table>"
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
    "<section><h2>Health</h2><p class=\"ja\" lang=\"ja\">run ごとの成否(新しい順。時刻は UTC、failed のあとは終了コード)</p>" \
      "<div class=\"wide\"><table><thead><tr><th>run</th>#{head}</tr></thead><tbody>#{rows.join}</tbody></table></div></section>"
  end

  # The README's badges: the latest value of the first target that has it.
  def self.badges(runs)
    targets = targets(runs)
    last = runs.last
    rename = find(last, targets, at("rename", "share_of_free"))
    false_lines = find(last, targets, at("check", "false"))
    theorems = find(last, targets, at("trust", "lean_theorems"))
    {
      "badge-rename.json" => badge("rename (free names)", rename && say(rename, :share), rename && rename >= 0.9 ? "brightgreen" : "orange"),
      "badge-false-lines.json" => badge("false check lines", false_lines&.to_s, false_lines&.zero? ? "brightgreen" : "orange"),
      "badge-theorems.json" => badge("Lean theorems", theorems&.to_s, "blue")
    }
  end

  def self.find(run, targets, value)
    return nil unless run

    target = targets.find { (row = run.targets[_1]) && row["status"].to_i.zero? && !value.call(row["kpi"] || {}).first.nil? }
    target && value.call(run.targets[target]["kpi"]).first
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

  def self.trim(number) = number.round(1).then { _1 == _1.round ? _1.round.to_s : _1.to_s }

  def self.day(time) = time.utc.strftime("%m-%d %H:%M UTC")

  ESCAPES = { "&" => "&amp;", "<" => "&lt;", ">" => "&gt;", '"' => "&quot;", "'" => "&#39;" }.freeze

  def self.h(text) = text.to_s.gsub(/[&<>"']/, ESCAPES)

  # Slots 1 to 4 of a validated categorical palette, a step for each mode.
  STYLE = <<~CSS
    .viz-root { color-scheme: light; --surface-1: #ffffff; --text-primary: #191919; --text-secondary: #666666; --grid: #e4e4e4;
      --s1: #257de0; --s2: #f47230; --s3: #00b894; --s4: #f2a600; --bad: #c62828; }
    @media (prefers-color-scheme: dark) { .viz-root { color-scheme: dark; --surface-1: #191919; --text-primary: #efefef;
      --text-secondary: #9c9c9c; --grid: #333333; --s1: #338ced; --s2: #e76624; --s3: #00a888; --s4: #d28e05; --bad: #ef6c6c; } }
    html, body { margin: 0; }
    body { background: var(--surface-1, #fff); }
    .viz-root { background: var(--surface-1); color: var(--text-primary); max-width: 720px; margin: 0 auto; padding: 16px;
      font: 16px/1.5 system-ui, -apple-system, "Segoe UI", sans-serif; }
    h1 { font-size: 1.6rem; margin: 0 0 8px; }
    h2 { font-size: 1.3rem; margin: 32px 0 0; }
    a { color: inherit; }
    .note, .ja, .dim, .axis { color: var(--text-secondary); }
    .ja { display: block; font-size: 0.9rem; margin: 0; }
    figure { margin: 20px 0 28px; }
    figcaption strong { display: block; }
    svg { display: block; width: 100%; height: auto; margin-top: 8px; }
    .grid { stroke: var(--grid); stroke-width: 1; }
    .goal { stroke: var(--text-secondary); stroke-width: 1.5; stroke-dasharray: 6 4; }
    .axis { font-size: 15px; fill: var(--text-secondary); }
    .line { fill: none; stroke-width: 2; }
    .dot { stroke: var(--surface-1); stroke-width: 2; }
    .failed path { fill: none; stroke-width: 2.5; }
    .line.s0 { stroke: var(--text-primary); } .dot.s0 { fill: var(--text-primary); } .swatch.s0 { background: var(--text-primary); }
    .line.s1, .failed.s1 path { stroke: var(--s1); } .dot.s1 { fill: var(--s1); }
    .line.s2, .failed.s2 path { stroke: var(--s2); } .dot.s2 { fill: var(--s2); }
    .line.s3, .failed.s3 path { stroke: var(--s3); } .dot.s3 { fill: var(--s3); }
    .line.s4, .failed.s4 path { stroke: var(--s4); } .dot.s4 { fill: var(--s4); }
    .swatch { display: inline-block; width: 12px; height: 12px; border-radius: 2px; margin-right: 6px; vertical-align: -1px; }
    .swatch.s1 { background: var(--s1); } .swatch.s2 { background: var(--s2); } .swatch.s3 { background: var(--s3); } .swatch.s4 { background: var(--s4); }
    .legend { list-style: none; padding: 0; margin: 12px 0; display: flex; flex-wrap: wrap; gap: 4px 16px; }
    table { border-collapse: collapse; width: 100%; font-size: 0.95rem; margin-top: 6px; }
    th, td { text-align: left; padding: 4px 6px; border-bottom: 1px solid var(--grid); vertical-align: top; }
    thead th { color: var(--text-secondary); font-weight: normal; font-size: 0.85rem; }
    td.num { text-align: right; font-variant-numeric: tabular-nums; white-space: nowrap; }
    .why { color: var(--text-secondary); font-size: 0.9rem; }
    .bad { color: var(--bad); }
    .empty { color: var(--text-secondary); padding: 12px 0; }
    .wide { overflow-x: auto; }
    .wide table { font-size: 0.85rem; }
    th[scope=row] { white-space: nowrap; }
    .hero { margin: 20px 0; }
    .tile { display: flex; justify-content: space-between; align-items: baseline; gap: 12px; padding: 6px 0;
      border-bottom: 1px solid var(--grid); }
    .tile .name { white-space: nowrap; }
    .tile .why { text-align: right; font-size: 0.85rem; }
    .big { font-size: 2rem; font-weight: 600; font-variant-numeric: tabular-nums; }
    .big a { text-decoration: none; }
  CSS
end

if $PROGRAM_NAME == __FILE__
  history, folder = ARGV
  abort "usage: dashboard.rb <kpi.jsonl> <folder>" unless history && folder
  Dashboard.build(File.read(history, encoding: "UTF-8"), folder)
end
