# sigfactory

[![CodeTriage calls typed](https://img.shields.io/endpoint?url=https://meganemura.github.io/sigfactory/badge-types.json)](https://meganemura.github.io/sigfactory/)
[![CodeTriage calls with a Lean model](https://img.shields.io/endpoint?url=https://meganemura.github.io/sigfactory/badge-features.json)](https://meganemura.github.io/sigfactory/)
[![Lean theorems](https://img.shields.io/endpoint?url=https://meganemura.github.io/sigfactory/badge-theorems.json)](https://meganemura.github.io/sigfactory/)

バッジの数字は、コミットを固定した CodeTriage で[毎日測った結果](https://meganemura.github.io/sigfactory/)です。
CodeTriage は[対象アプリ](docs/goals.md#target-applications)の 1 つ目で、ページには次のアプリの数も出ています。
それぞれが何を数えているかは [verification/metrics](verification/metrics/README.md) にあります。

sigfactory は Rails のモデルから RBS のシグネチャと JSON 形式の属性情報を生成します。
Steep は生成したシグネチャを使ってアプリを型検査します。
Lean 4 を使った実験では、この 2 つの出力を使って enum の型を検証します。

sigfactory は、起動済みの Rails アプリからモデルを読み取り、カラムや関連のシグネチャを生成します。
この RBS を使うと、標準の Steep でカラム名や関連名の打ち間違い、型が合わない値、別のテーブルの ID の使用を検出できます。
`sigfactory check` は Steep を実行し、各エラーをモデルで使われている用語で説明します。

アプリで定義したその他のクラスやモジュールについても、構造を正確に反映し、型は untyped とした RBS のひな形を生成します。
そのため、独自の RBS がないアプリでも、初回の検査からクラスの宣言漏れに煩わされず、実行できない呼び出しを見つけられます。

- [生成される型定義と Rails の機能別対応](docs/signatures/README.ja.md)
- [呼び出しの診断とアプリの RBS の修正](docs/diagnostics/README.ja.md)
- [型付けの規則と制約](docs/rules/README.ja.md)

## 動作環境

Ruby 3.4 以上と Steep 2.1 で動きます。
Rails 8.1.4.1 と SQLite で試しています。

## クイックスタート

アプリの Gemfile に sigfactory を足します。

```ruby
group :development do
  gem "sigfactory", require: false
end
```

`bundle install` のあと、`bundle exec sigfactory init` がアプリを最初の検査まで一度に進めます。
書くものは[コマンド](#コマンド)にあります。
下の手順は、同じことを手で行うものです。

sigfactory に RBS コレクションは要りません。
Rails とほかの gem の RBS は、起動したアプリから sigfactory が書きます。
形は正確で、sigfactory が型を持たないところは untyped です。
`rbs_collection.yaml` を持つアプリは、そのまま使えます。
そのとき sigfactory は、コレクションが持ってくる RBS の上に立ち、そこに無いものだけを書きます。
いまは [gem_rbs_collection](https://github.com/ruby/gem_rbs_collection) のほうが、sigfactory だけのときより Rails の呼び出しに多く型を付けます。
コレクションを足すことと入れることは、アプリの側で行います。
`sig/sigfactory` を読むターゲットを Steepfile に書きます。

```ruby
# Steepfile
target :app do
  signature "sig"
  check "app"
end
```

RBS を書き出します。
sigfactory は子プロセスでアプリを起動し、モデルとほかのクラスとモジュールを読み、それぞれにファイルを一つ書きます。

```
$ bundle exec sigfactory rbs
wrote sig/sigfactory/address.rbs
wrote sig/sigfactory/application_record.rbs
wrote sig/sigfactory/comment.rbs
wrote sig/sigfactory/coupon.rbs
wrote sig/sigfactory/customer.rbs
wrote sig/sigfactory/dimensions.rbs
wrote sig/sigfactory/gift_coupon.rbs
wrote sig/sigfactory/labelled.rbs
wrote sig/sigfactory/labelled/class_methods.rbs
wrote sig/sigfactory/line_item.rbs
wrote sig/sigfactory/order.rbs
wrote sig/sigfactory/parcel.rbs
wrote sig/sigfactory/payments.rbs
wrote sig/sigfactory/payments/card_charge.rbs
wrote sig/sigfactory/payments/declined.rbs
wrote sig/sigfactory/restock.rbs
wrote sig/sigfactory/shipping_quote.rbs
wrote sig/sigfactory/upcase_string.rbs
```

アプリを検査します。
クエリの中のカラム名の打ち間違いはエラーになり、モデルが実際に持つ名前が添えられます。

```ruby
Order.where(customer: @customer, staus: %w[paid shipped])
```

```
$ bundle exec sigfactory check
app/services/checkout.rb:17:37: [error] Order has no column staus. Did you mean status? (columns: id, customer_id, coupon_id, status, total, placed_at, note, created_at, updated_at)
1 diagnostic
```

この例のアプリは `test/fixture/shop` にあります。

## コマンド

どのコマンドもアプリのルートで動かします。

- `sigfactory init` は、未設定のアプリで初回の検査に必要な準備をします。
  各段階で不足しているものだけを作成するため、2 回目の実行では何も書き込みません。
  書いたもの、すでにあったものを、一つにつき一行で出します。
  `bin/rails` のないディレクトリでは何も書きません。
  1. `Steepfile` が無ければ、`sig` を読み、`app` と `lib` のうちアプリにあるものを検査するターゲットを一つ持つ Steepfile を書きます。
     すでにある Steepfile は変えません。
     それが `sig/sigfactory` の RBS を一つも読まないときは、足す一行を出します。
  2. `rbs_collection.yaml` は書かず、何もインストールしません。
     ネットワークには出ません。
     アプリが自分のコレクションを持っていて、それが入っていないときは、動かすコマンド `bundle exec rbs collection install` を出して、先へ進みます。
  3. `config/sigfactory.rb` が無ければ、sigfactory が知らない属性の型ごとに、コメントにした `Sigfactory.attribute_type` の行を持つファイルを書きます。
     アプリはクラスを二つ埋めて、コメントを外します。
  4. `sigfactory rbs` と同じように facts と RBS を書きます。
     手順 1 で Steepfile を書いていれば、アプリに要る標準ライブラリを `library "net-http"` のように Steepfile に足し、その一行を出します。
     RBS コレクションがあるときは、RBS がシグネチャを持つのにコレクションに無く、アプリがそのクラスを使っているライブラリ、たとえば `Net::HTTP` のものを足します。
     コレクションが無いときは、起動したアプリが呼べるライブラリをすべて足すので、素の Steep も sigfactory と同じものを読みます。
     くわしくは `sigfactory rbs` の説明を見てください。
     もとからあった Steepfile は変えません。
     コレクションを読まないターゲットには、素の Steep に要る `library` の行を出します。
     あとでアプリが別のライブラリを呼ぶようになったら、もう一度動かすと、その行をまた出します。
  5. `.sigfactory/baseline.json` が無ければ、`sigfactory baseline` と同じように書き、sigfactory が言い直した診断と数を出します。
     すでにあれば、`sigfactory check` が出すものを出します。
     アプリのコレクションが入っていないか、Steepfile が `sig/sigfactory` の RBS を一つも読まないときは、ベースラインを書かずに、その理由を出します。

  最後に、コミットするファイルと、ここから使う二つのコマンドを出します。
  ベースラインを書けなかったときは 1、そうでなければ 0 で終わります。
- `sigfactory facts [--json]` はアプリを起動してモデルを読み、`.sigfactory/facts.json` に書きます。
  `--json` を付けると画面にも出します。
  アプリが起動しないときは、アプリ自身のエラーと、そのことを言う一行を出し、1 で終わります。
- `sigfactory rbs` は facts とアプリ自身の RBS ファイルから `sig/sigfactory/` を書きます。
  アプリを読み直すのは、facts を書いたあとに、facts の元になるファイルが変わったときだけです。
  そのファイルは `db/schema.rb` か `db/structure.sql`、アプリのオートローダーが読む Ruby ファイル、`config/sigfactory.rb`、`config/application.rb`、`Gemfile.lock` です。
  アプリ自身の RBS ファイル、Steepfile、`rbs_collection.lock.yaml` が変わると、sigfactory の書くものは変わりますが、アプリの中身は変わりません。
  そのときはアプリを起動せずに書き直します。
  ただし、その RBS ファイルが、facts に問い合わせていないクラス、メソッド、定数の名前を新しく書いたときは、アプリを読み直します。
  アプリがそれを持つかどうかは、起動したアプリにしか分からないからです。
  Steepfile が検査し、オートローダーが読まないファイル、たとえばテストが変わったときも同じです。
  sigfactory はそれを実行のたびにソースから読みます。
  `sig/sigfactory/` は sigfactory のものです。
  もうどのクラスからも出てこないファイルは消し、二回目は何も書きません。
  Steepfile が名前を挙げるライブラリの RBS を読むので、Steepfile が要ります。
  RBS コレクションを読まないターゲットでは、起動したアプリが呼べる標準ライブラリの RBS も、Steepfile に名前が無くても読みます。
  RBS に同梱されているシグネチャです。
  対象は、`json` や `tmpdir` のようにアプリがファイルを読み込んだライブラリと、`bigdecimal` のようにアプリの bundle にある gem です。
  ディスク上の Steepfile は変えず、`sigfactory check` も同じライブラリを読みます。
  アプリにはそのライブラリを宣言済みとして問い合わせるので、コレクションの無いアプリを最初に読むときは、アプリを二回起動します。
  コレクションを読むターゲットでは、コレクションの lock が標準ライブラリの名前を挙げます。
  そのライブラリの RBS が宣言するものは、`.sigfactory/cache/` にキャッシュします。
  キャッシュのキーは、読んだライブラリの RBS ファイルそれぞれのパスと中身です。
  そのため、`rbs_collection.lock.yaml` を変えたときなど、どれかが変わったときだけ読み直します。
  キーはファイルをそのマシンの上の場所で指すので、このフォルダには専用の `.gitignore` を置きます。
  アプリの RBS ファイルが構文として読めないときは、そのファイルとパーサーのメッセージを出し、何も書かずに 1 で終わります。
- `sigfactory check [--json] [--frozen] [--no-baseline] [PATH ...]` は facts と RBS を最新にしてから、アプリの Steepfile で同じプロセスの中で型検査をします。
  エラーと警告を一つずつ `path:line:column: [severity] message` の形で出し、最後に数を stderr に出します。
  一つも出さなければ 0、出せば 1 で終わります。
  パスを渡すと、そのファイルだけを検査します。
  - `.sigfactory/baseline.json` があれば、そこにある診断を隠し、隠した数も出します(`3 diagnostics (84 in the baseline)`)。
    sigfactory が言い直した診断は、いつも出します。
    あるファイルに同じ診断がベースラインの数より多くあれば、ファイルの後ろの方にあるものを出します。
    ベースラインにある診断がもう出ないか、出る数が減ったときは、その数と `run sigfactory baseline` を stderr に出し、失敗にはしません。
    パスを渡したときは、そのファイルの分だけベースラインと比べます。
    検査しなかったファイルの診断がまだ出るかどうかは、その実行には分からないからです。
- ベースラインがあるときは、Steep が受け手を untyped と見る呼び出しも警告として出します(``path:line:column: [warning] Steep cannot check the call to `METHOD`: its receiver is untyped``、ID は `Sigfactory::UntypedCall`)。
  こうした呼び出しは、メソッドも引数も Steep が検査しません。
  ベースラインには、ファイルごと、メソッドごとの数を書きます。
  そのため、新しいコードが誰にも見えないまま増やすことはできず、型が付いて減ればベースラインが古いと分かります。
  数えるのは `steep stats` と同じ、Steep が検査できない呼び出しすべてです。
  `sigfactory unchecked` は、そのうちクエリの呼び出しだけを、理由と一緒に並べます。
- Steep が検査しなかったコードは、Steepfile の設定にかかわらずエラーとして出します(ID は `Sigfactory::NotChecked`、kind は `not_checked`)。
  ベースラインには入れません。
  Steep はこれを hint として出すか、まったく出さないので、何も検査していない所でも結果がきれいに見えるからです。
  構文として読めないファイル、Steep が途中でやめたファイル(`@type` の注釈が一つ間違っているだけで起きます)、Steep がエラーを起こしたノードがこれに当たります。
- アプリ自身の RBS ファイルが言うことを、起動したアプリが否定するときは、ID が `Sigfactory::FalseSignature` のエラーとして、RBS に書かれた場所に出します。
  何と比べるかは、[アプリ自身の RBS の誤り](docs/diagnostics/README.ja.md#アプリ自身の-rbs-の誤り)に書きます。
  kind がないので、sigfactory が言い直さなかったほかの診断と同じようにベースラインに入れられます。
  あとで RBS を直せば、ベースラインが古いと分かります。
  RBS ファイルのパスを渡すと、そのファイルの分だけを出します。
- `--no-baseline` はすべての診断を出します。
  untyped の呼び出しは出しません。
  アプリには最初から何百もあるからです。
  - `--json` は、テキストで出すはずの診断を、一つずつ一つのオブジェクトで出します。
    `path`、`line`、`column`、`severity`、`id`、`message` を持ち、言い直した診断は `model`、`kind`(`missing_column`、`missing_association`、`wrong_type` のどれか)、`name`、`suggestion` も持ちます。
    Steep が検査しなかったコードは、`kind` が `not_checked` です。
  - `--frozen` は CI のためのものです。
    アプリを起動しません。
    コミットされた `.sigfactory/facts.json` と `sig/sigfactory/` を読み、どちらかが古ければ、そのファイル名を出して 2 で終わります。
    アプリ自身の RBS ファイルのように、変わった入力があれば、その名前を出します。
    ベースラインにある診断がもう出ないときも 2 で終わるので、ベースラインは減る一方になります。
    アプリ自身の RBS ファイルが、コミットされた facts に問い合わせていないクラス、メソッド、定数の名前を書いているときも 2 で終わり、その場所を出します(`sigfactory: sig/order.rbs:3 names Order#total, which .sigfactory/facts.json does not answer; run sigfactory rbs`)。
    三つともコミットしておきます。
- `sigfactory baseline` は検査をして、`.sigfactory/baseline.json` を書きます。
  sigfactory が言い直さなかった診断と untyped の呼び出しを、パス、ID、メッセージ、出る回数で一つずつ書き、行番号は書きません。
  そのため、診断より上を編集しても、その診断はベースラインから外れません。
  ベースラインに入れなかった診断(sigfactory が言い直したもの)と数を、次の検査と同じように出します。
  何も変わっていなければ、二回目は何も書きません。
  前の sigfactory が書いたベースライン(形式 1、untyped の呼び出しなし)は読めないので、`sigfactory baseline` をもう一度実行します。
  Steepfile が `sig/sigfactory` の RBS を一つも読まないときは、何も書かずに 2 で終わります。
  sigfactory の RBS で説明できるものまでベースラインに入ってしまうからです。
- `sigfactory unchecked [--json] [PATH ...]` は、sigfactory が検査できなかったクエリの呼び出しと、その理由を、確かに言える範囲で並べます。
  Steepfile が検査するファイルの中から、Active Record だけが答える名前のクエリのメソッド(`where`、`find_by`、`pluck`、`order`、`includes` など、`lib/sigfactory/registry.rb` が Ruby によくある名前としていないもの)を、引数を一つ以上付けて呼んでいるものを読みます。
  受け手の型が、Steep の型でモデル、そのリレーション、その関連のプロキシなら、その呼び出しは検査されています。
  受け手の型が untyped なら、`path:line:column: METHOD is not checked: RECEIVER is untyped` の形で出します。
  構文と Steep から確かに言えるときは、受け手が何かを続けて書きます。
  クラスが型を宣言していないインスタンス変数、型のないメソッドか sigfactory の骨組みしかないメソッドの引数、ローカル変数、メソッドが返したもの、のどれかです。
  ほかの型の受け手への呼び出しはモデルへのクエリではないので、出しません。
  untyped の受け手に続く呼び出しの連なりは、連なりの始まりまでたどります。
  stderr には、検査した数を `checked 10 of 12 query calls` のように出し、0 で終わります。
  `--json` は一つの呼び出しを一つのオブジェクトで出し、`path`、`line`、`column`、`method`、`receiver`、`kind`、`name`、`owner` を持ちます。
  下で述べる `calls` と `models` も、あれば持ちます。

  連なりの始まりが引数、ローカル変数、インスタンス変数なら、コードがその変数に直接呼ぶメソッドのすべてに答えるモデルも言います。
  引数とローカル変数はそのメソッドの中の呼び出しを、インスタンス変数は同じファイルにあるそのクラスのインスタンスメソッドの中の呼び出しを見ます。
  テストでは、`test`、`setup`、`teardown` のブロックもインスタンスメソッドに数えます。
  モデルが答えるのは、facts がそのモデルに与えるものです。
  属性と別名と関連、それぞれに Rails が定義するメソッド、enum の `x?` と `x!`、アクセサ、そしてモデル、そのスーパークラス、それらが include するモジュールが定義するか Rails が生成する public なインスタンスメソッドです。
  例のアプリでは、次のようになります。

  ```
  test/support/receipt_printer.rb:6:64: where is not checked: customer.orders is untyped; customer is a parameter of ReceiptPrinter#heading, and sigfactory's skeleton leaves it untyped; Customer is the only model that answers email and orders
  test/support/receipt_printer.rb:8:38: where is not checked: order.line_items is untyped; order is a parameter of ReceiptPrinter#lines, and sigfactory's skeleton leaves it untyped; LineItem and Order answer line_items and total
  ```

  `LineItem` が `total` に答えるのは、自分が答えないものを `delegate_missing_to` で注文に渡すからです。
  答えるモデルがないか三つより多いとき、変数に二回以上代入するとき(代入し直す引数もそうです)、レコードが答えない `order` のようなクエリを変数に呼ぶときは、何も足しません。
  最後の場合、変数が持つのはクラスかリレーションだからです。
  `save` のように Active Record がすべてのモデルに与えるメソッドは、どのモデルの facts にもないので、それを呼ぶと何も言えなくなります。
  `delegate_missing_to` でポリモーフィックな関連に渡すか、自分の `method_missing` で、sigfactory が名前を言えないオブジェクトに知らないメソッドを渡すモデルも、facts が与えるものにしか答えません。
  これはモデルについての文で、型ではありません。
  値は同じ名前に答えるほかの何かかもしれず、sigfactory はこれから RBS を書きません。
  その呼び出しを検査させるには、`sig/` の下のファイルに `def heading: (Customer customer) -> String` のように、アプリ自身の RBS で型を宣言します。
  `--json` は、名前を `calls` に、モデルを `models` に入れます。
- `sigfactory untyped [--json]` は、sigfactory が untyped のまま残したもの、その理由、アプリでできることを、それが属するクラスやモジュールごとに並べます。
  `--json` は一つの項目を一つのオブジェクトで出し、`owner`、`subject`、`reason`、`fix` を持ちます。

## scarp で検査する

[scarp](https://rubygems.org/gems/scarp) は Rust で書かれた型検査器で、Steep 2.1 と同じ診断を出します。
scarp の gem がバンドルにあり、そのプラットフォーム用のバイナリを持っていれば、`sigfactory check`、`sigfactory baseline`、`sigfactory unchecked`、`sigfactory init` は scarp で型検査します。
出力は Steep のときと同じです。
例のアプリの検査は、Steep で 8.3 秒、scarp で 1.2 秒でした。
sigfactory の隣に gem を足します。

```ruby
group :development do
  gem "sigfactory", require: false
  gem "scarp", require: false
end
```

scarp のバイナリがあるのは、Apple シリコンの macOS と、glibc の Linux です。
ほかのプラットフォームや、gem がないときは、sigfactory は Steep で検査します。
Steep は sigfactory の依存のままです。
`SIGFACTORY_CHECKER=steep` は、何が入っていても Steep で検査します。
`SIGFACTORY_CHECKER=scarp` は、scarp が動かないときに止まります。
scarp は自分を実験だと言っています。
2 つの結果が違うときは、Steep が正しいです。

## しくみ

`sigfactory facts` は、アプリ自身のバンドルで、`bin/rails runner` を通してアプリの中で `lib/sigfactory/reflect.rb` を動かします。
ほかはすべて、それが書いた JSON を読むだけで、アプリを起動しません。
`lib/sigfactory/declarations.rb` がアプリ自身の RBS ファイルとライブラリの RBS が宣言するものを読みます。
`lib/sigfactory/outline.rb` が、検査するコードのうちオートローダーが読まないもののクラスとモジュールを、ソースから読みます。
`lib/sigfactory/signatures.rb` が facts とその宣言と読んだクラスから RBS を書きます。
Steep に触れるのは `lib/sigfactory/project.rb` だけで、scarp を読むのは `lib/sigfactory/scarp_project.rb` だけです。
Reflect は、アプリ自身の RBS ファイルが宣言するクラス、メソッド、定数にも答えます。
sigfactory はその名前を、ただの名前を並べたファイルにして渡します。
`lib/sigfactory/false_signatures.rb` が、それらのファイルの宣言とアプリの答えを比べます。

## 協力のお願い

sigfactory は、まだいくつかの公開アプリでしか確かめていません。
次の 2 つの協力が、前に進める力になります。
どちらもコーディングエージェントに任せられます。

- **自分のアプリで試す。**
  [自分のアプリで試す](docs/try-on-your-app.md) に、エージェントに渡すプロンプトがあります。
  使い捨てのブランチで sigfactory を動かし、アプリの名前を消して、送る前に issue の全文を見せます。
- **Rails の機能に Lean の契約を足す。**
  [`verification/metrics/features/`](verification/metrics/features) の機能のうち、モデルがないものや、対象アプリでまだ確かめていないものが、空いている課題です。
  取り方は [CONTRIBUTING.md](CONTRIBUTING.md) にあります。

## ライセンス

MIT です。
[LICENSE](LICENSE) を見てください。
