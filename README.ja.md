# sigfactory

[![Methods with a type](https://img.shields.io/endpoint?url=https://meganemura.github.io/sigfactory/badge-typed-methods.json)](https://meganemura.github.io/sigfactory/)
[![False findings](https://img.shields.io/endpoint?url=https://meganemura.github.io/sigfactory/badge-false-lines.json)](https://meganemura.github.io/sigfactory/)
[![Lean theorems](https://img.shields.io/endpoint?url=https://meganemura.github.io/sigfactory/badge-theorems.json)](https://meganemura.github.io/sigfactory/)

バッジと[ダッシュボード](https://meganemura.github.io/sigfactory/)の数値は、コミットを固定した[対象アプリ](docs/goals.md#target-applications)で定期的に計測した結果です。
バッジは 1 つ目の対象アプリの CodeTriage の値です。
各指標の定義は [docs/metrics.md](docs/metrics.md) にあります。

sigfactory は、起動した Rails アプリからモデルを読み取り、カラムや関連の RBS シグネチャと JSON 形式のメタデータ（facts）を生成します。
生成された RBS を使うことで、標準の Steep でカラム名・関連名の打ち間違い、型の不一致、別テーブルの ID の誤用を検出できます。
`sigfactory check` は Steep を実行し、これらのエラーをモデルの用語で分かりやすく書き換えて報告します。

また、アプリ内のその他のクラスやモジュールについても、構造を正確に反映し型を `untyped` としたスケルトンを生成します。
そのため、独自の RBS がないアプリでも、初回からクラス未宣言のエラーに埋もれず、実行できない呼び出しを見つけられます。
Lean 4 の検証実験でも、これらの出力を使って Rails の型契約を検証しています。

## ドキュメント

- [コマンドリファレンス](docs/commands/README.ja.md): `init`、`rbs`、`check`、`baseline`、`unchecked`、`untyped`、`facts` の詳細
- [生成される型定義と Rails の機能別対応](docs/signatures/README.ja.md): スケルトン、Rails の各機能、テスト、ブロックの self 型
- [呼び出しの診断とアプリの RBS の修正](docs/diagnostics/README.ja.md): エラーメッセージの書き換えとアプリ自身の RBS の誤り検出
- [型付けの規則と制約](docs/rules/README.ja.md): 読み書きの型、独自型、`untyped` のまま残るもの

## 動作環境

Ruby 3.4 以上と Steep 2.1 が必要です。
Rails 8.1.4.1 と SQLite で動作を確認しています。

## クイックスタート

アプリの `Gemfile` に sigfactory を追加します。

```ruby
group :development do
  gem "sigfactory", require: false
end
```

`bundle install` のあと、`sigfactory init` を実行すると、初回の型検査までを 1 コマンドでセットアップできます。

```sh
bundle install
bundle exec sigfactory init
```

sigfactory は RBS コレクションなしでも動作します。
Rails や他の gem のシグネチャは、起動したアプリから構造を読み取って生成し、型が分からない箇所を `untyped` にします。
アプリに `rbs_collection.yaml` がある場合はそのまま活用し、コレクションに含まれない部分だけを sigfactory が補います。

手動でセットアップする場合は、`sig` を読み込む `Steepfile` を用意して `sigfactory rbs` と `sigfactory check` を実行します。

```ruby
# Steepfile
target :app do
  signature "sig"
  check "app"
end
```

```sh
bundle exec sigfactory rbs
bundle exec sigfactory check
```

クエリでカラム名を打ち間違えるとエラーになり、最も近いカラム名の候補が表示されます。

```ruby
Order.where(customer: @customer, staus: %w[paid shipped])
```

```
$ bundle exec sigfactory check
app/services/checkout.rb:17:37: [error] Order has no column staus. Did you mean status? (columns: id, customer_id, coupon_id, status, total, placed_at, note, created_at, updated_at)
1 diagnostic
```

サンプルアプリは `test/fixture/shop` にあります。

### 検査する範囲を選ぶ

5 つの設定はどれも既定でオフです。
たとえば `config/sigfactory.rb` に `Sigfactory.check_templates = true` と書いて、1 つずつ試せます。
今の検査範囲で型の付く呼び出しを増やすには、まず `types_from_bodies` を試します。
ほかのファイルも検査するには、そのファイルに対応する設定を選びます。

| 設定 | 変わること | 追加の秒数 | エラー | 警告 |
| --- | --- | ---: | ---: | ---: |
| すべてオフ | Steepfile で指定したファイルを検査する | 0 | 1 | 2 |
| `types_from_bodies` | メソッド本体、代入、呼び出しから戻り値、インスタンス変数、引数の型を推論し、生成する RBS に書く | 8.71 | 1 | 2 |
| `check_templates` | ビューとルートを Ruby に変換して検査し、元のファイルの行に問題を表示する | 5.31 | 1 | 3 |
| `check_tests` | テストを実行せずに `test/` と `spec/` の呼び出しを検査する | 4.90 | 1 | 2 |
| `check_db` | `db/` のマイグレーションとスキーマを読み、カラムを定義する呼び出しも検査する | 10.89 | 1 | 2 |
| `check_scripts` | 初期化ファイル、Rake タスク、スクリプトなど、ほかの Ruby ファイルも検査する | 11.46 | 5 | 4 |

例の shop で Ruby 4.0 と scarp 0.2.0 を使い、`sigfactory check --no-baseline --json` を実行しました。
この比較には実際のアプリ名もデータも載せていません。
既定の検査には 3.15 秒かかりました。
各設定だけをオンにし、毎回新しい shop のコピーで最初の検査を 3 回測った中央値を使いました。
追加の時間には設定変更後に保存済みの facts を更新する時間も含みます。
件数は表示されたエラーと警告の総数です。
shop のルートで `resources` が見つからないというエラーのように、型の不足で表示されるものもあります。

Steepfile を変えずにアプリのテストも検査するには、`config/sigfactory.rb` に `Sigfactory.check_tests = true` を書きます。
すると型検査器は、`app/` を検査するターゲットで `test/` と `spec/` も読みます。
これは Steepfile のテキストを読み替えるだけで、ファイルそのものは変えません。
`app/` を検査するターゲットがない、2 つ以上ある、または Steepfile のテキストにそのターゲットのブロックが名前つきで見えないときは、どのターゲットもテストを読まず、`sigfactory untyped` が理由を表示します。
sigfactory がまだ型をつけないヘルパーをテストが呼ぶので、既定ではオフです。
テストのヘルパーが require する gem は、前からあるクラスにメソッドを混ぜ込むことがあります。
たとえば Mocha は、すべてのオブジェクトに `stubs` と `expects` を混ぜ込みます。
これはテストのプロセスでだけ正しいので、sigfactory はそれを `sig/sigfactory/_tests/` に書きます。
そのときテストは専用のターゲットで検査されます。
これは `app/` を検査するターゲットの写しで、そのフォルダも読みます。
`app/` を検査するターゲットは、そのフォルダを読みません。
`sigfactory init` が書く Steepfile はそのフォルダを除くので、ふつうに `steep check` で `app/` を検査するときも読みません。

`Sigfactory.check_db = true` は、同じターゲットで `db/` のマイグレーションとスキーマのファイルも読ませます。
マイグレーションはスキーマの命令を `method_missing` 経由で呼び、それは接続に送られます。
どのデータベース設定も 1 つのアダプターを指し、マイグレーションの実行戦略が Active Record のものなら、sigfactory はアダプターのメソッドをマイグレーションに宣言します。
さらに `create_table` と `change_table` のブロックにアダプターが作るものの型を付け、`ActiveRecord::Schema[8.1].define` のブロックの self にも型を付けます。
そのため `t.strng` や `add_colum` は検査の行になります。
それ以外のアプリでは命令を宣言しないので、その 1 つずつが検査の行になります。
既定ではオフです。

`Sigfactory.check_tasks = true` で、アプリを検査するターゲットに `lib/tasks/**/*.rake` だけを追加できます。既定ではオフです。

`Sigfactory.check_scripts = true` は、同じターゲットでアプリのほかの Ruby ファイルも読ませます。

`Sigfactory.check_config = true` は、通常の検査に `config/` 以下の Ruby ファイルを加えます。
`routes.rb` と `sigfactory.rb` は除きます。両方を有効にしても各ファイルを読むのは一度です。
`check_config` を有効にして、起動したアプリが確認済みのメソッドを継承しているときは、
`Rails.application.configure` のブロックの self をアプリとして読みます。
初期化ファイル全体の self は変えません。既定では無効です。

Rake ファイルは Rake が動かすとおり、Rake の DSL を持つ Ruby の main オブジェクトの上で読むので、`task` や `namespace` はそこで self の呼び出しになります。
`config/`、`lib/`、Rake タスク、`Rakefile`、`config.ru`、そして `bin/` と `script/` にある Ruby のシバンで始まるスクリプトです。
これらのファイルは sigfactory がまだ型をつけないメソッドで Rails や Rake を呼ぶので、既定ではオフです。

ヘルパーが `rspec/rails` を読み込み、確認済みの設定が使われているとき、グループの `type:` に直接書いたシンボルに応じて request、controller、helper、routing、feature のモジュールを取り込みます。
ヘルパーで `config.infer_spec_type_from_file_location!` を直接呼ぶと、型の指定がないときだけフォルダ名から補います。
式で指定した型は推測しません。
モジュールを選べない理由は `sigfactory untyped` で確認できます。

### Rails アプリのない gem

`*.gemspec` がちょうど 1 つあり `bin/rails` がないフォルダでは、`init`、`rbs`、`check`、`untyped` がプロジェクトをテキストから読み、そのコードを一切実行しません。
Steepfile は Steep と同じように読みます。
sigfactory は検査するファイルが定義するクラスとモジュールごとに `untyped` の骨組みを書きます。
骨組みにはメソッドと定数が入り、メンバーをシンボルで書いた `Struct.new` や `Data.define` のクラスには読み出しのメソッドと `new` も入ります。
sigfactory 独自の型はまだ付きません。
`define_method`、ブロックの中の `def`、`method_missing` など、テキストから決まらないものは `sigfactory untyped` が一覧にします。
`config/sigfactory.rb` は書かれたとおりにスイッチだけを読み、どのスイッチも `true` か `false` を取ります。

## コマンド

どのコマンドもアプリのルートディレクトリで実行します。
オプションや終了コードの詳細は [コマンドリファレンス](docs/commands/README.ja.md) を参照してください。

| コマンド | 説明 |
| --- | --- |
| `sigfactory init` | `Steepfile`、`config/sigfactory.rb`、facts、RBS、`.sigfactory/baseline.json` をまとめて準備する |
| `sigfactory rbs` | facts とアプリ自身の RBS から `sig/sigfactory/` を生成する（入力が変わったときだけアプリを起動） |
| `sigfactory check [PATH ...]` | facts と RBS を更新し、Steep で型検査する（`--json`、`--frozen`、`--no-baseline`） |
| `sigfactory baseline` | 既存の診断と `untyped` 呼び出しを `.sigfactory/baseline.json` に記録する |
| `sigfactory unchecked [PATH ...]` | レシーバが `untyped` のため検査できないクエリ呼び出しと候補モデルを一覧表示する |
| `sigfactory untyped` | `untyped` のまま残した箇所、理由、対処方法を一覧表示する。シグネチャのない gem のクラスは gem ごとの数で出し、`--all` で 1 つずつ出す |
| `sigfactory untyped --roots` | レシーバーの型が最初に分からなくなった原因ごとに呼び出しを一度ずつ数え、多い順に表示します。型を一つ書けば直る件数の予測ではありません。`--json` で 1 行に 1 件を出します。 |
| `sigfactory assumed [PATH ...]` | `check` が前提を置いて通した箇所（モデルのメソッドは保存済みのレコードで実行される、など）と、出荷する型それぞれの前提を一覧表示する。アプリで成り立たない前提があれば、その文を `config/sigfactory.rb` に `Sigfactory.does_not_hold "..."` と書き写すと、それに立つ型は untyped のままになる |
| `sigfactory templates DIR` | アプリのテンプレートを、各行をテンプレートの同じ行に置いた Ruby として書き出す。型検査器が注釈をつけて読む Ruby ファイルも書き出し、型検査器が見つけた呼び出しを添える。リネームの道具が読む形（`templates.json`、コンパイルしたファイル、`noted/`、`calls.json`） |
| `DIR` 内のルート | Rails 8 以降では `templates.json` の `routes` に変換先を記録し、ルートの定義行にアクションの呼び出しを置きます。`unsettled_routes` に変換できない宛先と理由を、各ビューの `default_render` に既定で表示するアクションを記録します。`check_templates` でルートも検査します。 |
| `sigfactory checked [--frozen] DIR` | 同じものを書く。`--frozen` なら `check --frozen` と同じく記録済みの facts と署名を使う。ただしテンプレートは `check_templates` が on のときだけ。`check` がファイルの代わりに読むもの。Steepfile は検査に使うものに、アプリのすべての Ruby ファイル（テスト、`db/`、`config/`、Rake タスク、スクリプト）の検査を足したもので、リネームの道具がすべての呼び出しを見られる |

| `sigfactory facts [--json]` | アプリを起動してモデル情報を読み取り、`.sigfactory/facts.json` に書き出す |

## scarp による型検査

[scarp](https://rubygems.org/gems/scarp) は Rust で書かれた型検査器で、Steep 2.1 と同じ診断を出力します。
`scarp` gem が bundle に含まれ、対応プラットフォーム（Apple Silicon の macOS または glibc の Linux）のバイナリがある場合、`sigfactory check`、`baseline`、`unchecked`、`init` は自動的に scarp を使います。
サンプルアプリの検査時間は、Steep で 8.3 秒、scarp で 1.2 秒でした。

```ruby
group :development do
  gem "sigfactory", require: false
  gem "scarp", require: false
end
```

それ以外のプラットフォームや gem がない環境では Steep を使います。
`SIGFACTORY_CHECKER=steep` で Steep を強制でき、`SIGFACTORY_CHECKER=scarp` を指定すると scarp が使えない場合にエラーで停止します。
両者の結果が異なる場合は Steep が正となります。

## しくみ

`sigfactory facts` は、アプリ自身の bundle を使い、`bin/rails runner` 経由でアプリ内で `lib/sigfactory/reflect.rb` を実行します。
それ以外の処理は書き出された JSON を読むだけで、アプリを起動しません。

- `lib/sigfactory/declarations.rb`: アプリ自身の RBS ファイルとライブラリの型定義を読み込みます。
- `lib/sigfactory/outline.rb`: テストなど、オートローダーが読み込まない検査対象コードを Prism でソースから解析します。
- `lib/sigfactory/signatures.rb`: facts、型宣言、アウトラインから RBS を生成します。
- `lib/sigfactory/false_signatures.rb`: アプリ自身の RBS の宣言内容と、起動したアプリの実態を照合します。
- `lib/sigfactory/project.rb` と `lib/sigfactory/scarp_project.rb`: Steep および scarp との橋渡しを担います。
- `lib/sigfactory/results.rb`: `config/sigfactory.rb` でオンにしたとき、アプリ自身のメソッドの本体に型検査器がつけた型を、そのメソッドの結果の型にします(既定ではオフです。[メソッドの本体から結果の型を書く](docs/signatures/README.ja.md#メソッドの本体から結果の型を書く)を見てください)。

## 協力のお願い

sigfactory はまだ限られた公開アプリでしか検証できていません。
次の 3 つの協力が開発を前に進める力になります（どれもコーディングエージェントに任せられます）。

- **自分のアプリで試す**
  [自分のアプリで試す](docs/try-on-your-app.md) に、エージェント向けのプロンプトを用意しています。
  使い捨てのブランチで sigfactory を動かし、アプリ固有の名前を取り除いたうえで、送信前に issue の全文を確認できます。
- **Rails の機能に Lean の契約を追加する**
  [`verification/metrics/features/`](verification/metrics/features) のうち、モデルがない機能や対象アプリで未検証の機能がオープンな課題です。
  進め方は [CONTRIBUTING.md](CONTRIBUTING.md) を参照してください。
- **エージェントにキューの作業を任せる**
  [CONTRIBUTING.md](CONTRIBUTING.md#3-let-your-agent-work-a-queue) に、キューから issue を 1 つ取り、リポジトリのスキルで作業し、プルリクエストを開いて次の issue に進むプロンプトを用意しています。
  キューには、書くべき契約、足すべき型付け規則、検証すべきマージ済みの変更があります。

## ライセンス

MIT ライセンスです。
詳細は [LICENSE](LICENSE) を参照してください。
