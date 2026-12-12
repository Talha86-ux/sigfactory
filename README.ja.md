# railscan

railscan は、起動済みの Rails アプリからモデルを読み取り、すべてのカラム名と関連名を含む RBS を生成します。
この RBS を使うと、標準の Steep でカラム名や関連名の打ち間違い、型が合わない値、別のテーブルの ID の使用を検出できます。
`railscan check` は Steep を実行し、各エラーをモデルで使われている用語で説明します。

アプリで定義したその他のクラスやモジュールについても、構造を正確に反映し、型は untyped とした RBS のひな形を生成します。
そのため、独自の RBS がないアプリでも、初回の検査からクラスの宣言漏れに煩わされず、実行できない呼び出しを見つけられます。

## クイックスタート

アプリの Gemfile に railscan を足します。

```ruby
group :development do
  gem "railscan", require: false
end
```

`bundle install` のあと、`bundle exec railscan init` がアプリを最初の検査まで一度に進めます。
書くものは[コマンド](#コマンド)にあります。
下の手順は、同じことを手で行うものです。

railscan の RBS は [gem_rbs_collection](https://github.com/ruby/gem_rbs_collection) の Rails の RBS の上に立ちます。
最初に一度、`bundle exec rbs collection init` と `bundle exec rbs collection install` で入れます。
次に、`sig/railscan` を読むターゲットを Steepfile に書きます。

```ruby
# Steepfile
target :app do
  signature "sig"
  check "app"
end
```

RBS を書き出します。
railscan は子プロセスでアプリを起動し、モデルとほかのクラスとモジュールを読み、それぞれにファイルを一つ書きます。

```
$ bundle exec railscan rbs
wrote sig/railscan/address.rbs
wrote sig/railscan/application_record.rbs
wrote sig/railscan/comment.rbs
wrote sig/railscan/coupon.rbs
wrote sig/railscan/customer.rbs
wrote sig/railscan/dimensions.rbs
wrote sig/railscan/gift_coupon.rbs
wrote sig/railscan/labelled.rbs
wrote sig/railscan/labelled/class_methods.rbs
wrote sig/railscan/line_item.rbs
wrote sig/railscan/order.rbs
wrote sig/railscan/parcel.rbs
wrote sig/railscan/payments.rbs
wrote sig/railscan/payments/card_charge.rbs
wrote sig/railscan/payments/declined.rbs
wrote sig/railscan/restock.rbs
wrote sig/railscan/shipping_quote.rbs
wrote sig/railscan/upcase_string.rbs
```

アプリを検査します。
クエリの中のカラム名の打ち間違いはエラーになり、モデルが実際に持つ名前が添えられます。

```ruby
Order.where(customer: @customer, staus: %w[paid shipped])
```

```
$ bundle exec railscan check
app/services/checkout.rb:17:37: [error] Order has no column staus. Did you mean status? (columns: id, customer_id, coupon_id, status, total, placed_at, note, created_at, updated_at)
1 diagnostic
```

この例のアプリは `test/fixture/shop` にあります。

## コマンド

どのコマンドもアプリのルートで動かします。

- `railscan init` は、未設定のアプリで初回の検査に必要な準備をします。
  各段階で不足しているものだけを作成するため、2 回目の実行では何も書き込みません。
  書いたもの、すでにあったものを、一つにつき一行で出します。
  `bin/rails` のないディレクトリでは何も書きません。
  1. `Steepfile` が無ければ、`sig` を読み、`app` と `lib` のうちアプリにあるものを検査するターゲットを一つ持つ Steepfile を書きます。
     すでにある Steepfile は変えません。
     それが `sig/railscan` の RBS を一つも読まないときは、足す一行を出します。
  2. `rbs_collection.yaml` が無ければ、`rbs collection init` が書くものと同じものを書きます。
     コレクションが入っていなければ、railscan が動いているバンドルで `rbs collection install` を動かします。
     アプリの Gemfile が railscan を挙げていれば、それはアプリ自身のバンドルです。
     入れるのに失敗したら、その出力と、手で動かすコマンドを出して、先へ進みます。
  3. `config/railscan.rb` が無ければ、railscan が知らない属性の型ごとに、コメントにした `Railscan.attribute_type` の行を持つファイルを書きます。
     アプリはクラスを二つ埋めて、コメントを外します。
  4. `railscan rbs` と同じように facts と RBS を書きます。
     手順 1 で Steepfile を書いていて、アプリが `Net::HTTP` のような、RBS がシグネチャを持つ標準ライブラリのクラスを使っていれば、そのライブラリを `library "net-http"` のように Steepfile に足し、その一行を出します。
  5. `.railscan/baseline.json` が無ければ、`railscan baseline` と同じように書き、railscan が言い直した診断と数を出します。
     すでにあれば、`railscan check` が出すものを出します。
     コレクションが入っていないか、Steepfile が `sig/railscan` の RBS を一つも読まないときは、ベースラインを書かずに、その理由を出します。

  最後に、コミットするファイル、`.gitignore` に足す `.gem_rbs_collection/`、ここから使う二つのコマンドを出します。
  ベースラインを書けなかったときは 1、そうでなければ 0 で終わります。
- `railscan facts [--json]` はアプリを起動してモデルを読み、`.railscan/facts.json` に書きます。
  `--json` を付けると画面にも出します。
  アプリが起動しないときは、アプリ自身のエラーと、そのことを言う一行を出し、1 で終わります。
- `railscan rbs` は facts とアプリ自身の RBS ファイルから `sig/railscan/` を書きます。
  アプリを読み直すのは、facts を書いたあとに、facts の元になるファイルが変わったときだけです。
  そのファイルは `db/schema.rb` か `db/structure.sql`、アプリのオートローダーが読む Ruby ファイル、`config/railscan.rb`、`config/application.rb`、`Gemfile.lock` です。
  アプリ自身の RBS ファイル、Steepfile、`rbs_collection.lock.yaml` が変わると、railscan の書くものは変わりますが、アプリの中身は変わりません。
  そのときはアプリを起動せずに書き直します。
  ただし、その RBS ファイルが、facts に問い合わせていないクラス、メソッド、定数の名前を新しく書いたときは、アプリを読み直します。
  アプリがそれを持つかどうかは、起動したアプリにしか分からないからです。
  Steepfile が検査し、オートローダーが読まないファイル、たとえばテストが変わったときも同じです。
  railscan はそれを実行のたびにソースから読みます。
  `sig/railscan/` は railscan のものです。
  もうどのクラスからも出てこないファイルは消し、二回目は何も書きません。
  Steepfile が名前を挙げるライブラリの RBS を読むので、Steepfile が要ります。
  そのライブラリの RBS が宣言するものは、`.railscan/cache/` にキャッシュします。
  キャッシュのキーは、読んだライブラリの RBS ファイルそれぞれのパスと中身です。
  そのため、`rbs_collection.lock.yaml` を変えたときなど、どれかが変わったときだけ読み直します。
  キーはファイルをそのマシンの上の場所で指すので、このフォルダには専用の `.gitignore` を置きます。
  アプリの RBS ファイルが構文として読めないときは、そのファイルとパーサーのメッセージを出し、何も書かずに 1 で終わります。
- `railscan check [--json] [--frozen] [--no-baseline] [PATH ...]` は facts と RBS を最新にしてから、アプリの Steepfile で同じプロセスの中で型検査をします。
  エラーと警告を一つずつ `path:line:column: [severity] message` の形で出し、最後に数を stderr に出します。
  一つも出さなければ 0、出せば 1 で終わります。
  パスを渡すと、そのファイルだけを検査します。
  - `.railscan/baseline.json` があれば、そこにある診断を隠し、隠した数も出します(`3 diagnostics (84 in the baseline)`)。
    railscan が言い直した診断は、いつも出します。
    あるファイルに同じ診断がベースラインの数より多くあれば、ファイルの後ろの方にあるものを出します。
    ベースラインにある診断がもう出ないか、出る数が減ったときは、その数と `run railscan baseline` を stderr に出し、失敗にはしません。
    パスを渡したときは、そのファイルの分だけベースラインと比べます。
    検査しなかったファイルの診断がまだ出るかどうかは、その実行には分からないからです。
- ベースラインがあるときは、Steep が受け手を untyped と見る呼び出しも警告として出します(``path:line:column: [warning] Steep cannot check the call to `METHOD`: its receiver is untyped``、ID は `Railscan::UntypedCall`)。
  こうした呼び出しは、メソッドも引数も Steep が検査しません。
  ベースラインには、ファイルごと、メソッドごとの数を書きます。
  そのため、新しいコードが誰にも見えないまま増やすことはできず、型が付いて減ればベースラインが古いと分かります。
  数えるのは `steep stats` と同じ、Steep が検査できない呼び出しすべてです。
  `railscan unchecked` は、そのうちクエリの呼び出しだけを、理由と一緒に並べます。
- Steep が検査しなかったコードは、Steepfile の設定にかかわらずエラーとして出します(ID は `Railscan::NotChecked`、kind は `not_checked`)。
  ベースラインには入れません。
  Steep はこれを hint として出すか、まったく出さないので、何も検査していない所でも結果がきれいに見えるからです。
  構文として読めないファイル、Steep が途中でやめたファイル(`@type` の注釈が一つ間違っているだけで起きます)、Steep がエラーを起こしたノードがこれに当たります。
- アプリ自身の RBS ファイルが言うことを、起動したアプリが否定するときは、ID が `Railscan::FalseSignature` のエラーとして、RBS に書かれた場所に出します。
  何と比べるかは、[アプリ自身の RBS の誤り](#アプリ自身の-rbs-の誤り)に書きます。
  kind がないので、railscan が言い直さなかったほかの診断と同じようにベースラインに入れられます。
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
    コミットされた `.railscan/facts.json` と `sig/railscan/` を読み、どちらかが古ければ、そのファイル名を出して 2 で終わります。
    アプリ自身の RBS ファイルのように、変わった入力があれば、その名前を出します。
    ベースラインにある診断がもう出ないときも 2 で終わるので、ベースラインは減る一方になります。
    アプリ自身の RBS ファイルが、コミットされた facts に問い合わせていないクラス、メソッド、定数の名前を書いているときも 2 で終わり、その場所を出します(`railscan: sig/order.rbs:3 names Order#total, which .railscan/facts.json does not answer; run railscan rbs`)。
    三つともコミットしておきます。
- `railscan baseline` は検査をして、`.railscan/baseline.json` を書きます。
  railscan が言い直さなかった診断と untyped の呼び出しを、パス、ID、メッセージ、出る回数で一つずつ書き、行番号は書きません。
  そのため、診断より上を編集しても、その診断はベースラインから外れません。
  ベースラインに入れなかった診断(railscan が言い直したもの)と数を、次の検査と同じように出します。
  何も変わっていなければ、二回目は何も書きません。
  前の railscan が書いたベースライン(形式 1、untyped の呼び出しなし)は読めないので、`railscan baseline` をもう一度実行します。
  Steepfile が `sig/railscan` の RBS を一つも読まないときは、何も書かずに 2 で終わります。
  railscan の RBS で説明できるものまでベースラインに入ってしまうからです。
- `railscan unchecked [--json] [PATH ...]` は、railscan が検査できなかったクエリの呼び出しと、その理由を、確かに言える範囲で並べます。
  Steepfile が検査するファイルの中から、Active Record だけが答える名前のクエリのメソッド(`where`、`find_by`、`pluck`、`order`、`includes` など、`lib/railscan/registry.rb` が Ruby によくある名前としていないもの)を、引数を一つ以上付けて呼んでいるものを読みます。
  受け手の型が、Steep の型でモデル、そのリレーション、その関連のプロキシなら、その呼び出しは検査されています。
  受け手の型が untyped なら、`path:line:column: METHOD is not checked: RECEIVER is untyped` の形で出します。
  構文と Steep から確かに言えるときは、受け手が何かを続けて書きます。
  クラスが型を宣言していないインスタンス変数、型のないメソッドか railscan の骨組みしかないメソッドの引数、ローカル変数、メソッドが返したもの、のどれかです。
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
  test/support/receipt_printer.rb:6:64: where is not checked: customer.orders is untyped; customer is a parameter of ReceiptPrinter#heading, and railscan's skeleton leaves it untyped; Customer is the only model that answers email and orders
  test/support/receipt_printer.rb:8:38: where is not checked: order.line_items is untyped; order is a parameter of ReceiptPrinter#lines, and railscan's skeleton leaves it untyped; LineItem and Order answer line_items and total
  ```

  `LineItem` が `total` に答えるのは、自分が答えないものを `delegate_missing_to` で注文に渡すからです。
  答えるモデルがないか三つより多いとき、変数に二回以上代入するとき(代入し直す引数もそうです)、レコードが答えない `order` のようなクエリを変数に呼ぶときは、何も足しません。
  最後の場合、変数が持つのはクラスかリレーションだからです。
  `save` のように Active Record がすべてのモデルに与えるメソッドは、どのモデルの facts にもないので、それを呼ぶと何も言えなくなります。
  `delegate_missing_to` でポリモーフィックな関連に渡すか、自分の `method_missing` で、railscan が名前を言えないオブジェクトに知らないメソッドを渡すモデルも、facts が与えるものにしか答えません。
  これはモデルについての文で、型ではありません。
  値は同じ名前に答えるほかの何かかもしれず、railscan はこれから RBS を書きません。
  その呼び出しを検査させるには、`sig/` の下のファイルに `def heading: (Customer customer) -> String` のように、アプリ自身の RBS で型を宣言します。
  `--json` は、名前を `calls` に、モデルを `models` に入れます。
- `railscan untyped [--json]` は、railscan が untyped のまま残したもの、その理由、アプリでできることを、それが属するクラスやモジュールごとに並べます。
  `--json` は一つの項目を一つのオブジェクトで出し、`owner`、`subject`、`reason`、`fix` を持ちます。

## アプリ自身のクラス

アプリのオートローダーがアプリのルートの中から読むクラスとモジュールには、すべて骨組みが付きます。
骨組みは、スーパークラス、include と extend するモジュール、定数、そして自分のファイルが定義するメソッドを、Ruby が教える可視性と引数のまま持ちます。
引数と戻り値はすべて `untyped` で、`initialize` は `void` を返し、どのメソッドも省略できるブロックを受け取ります。
引数の数の違う呼び出し、メソッドが受け取らないキーワード、クラスが持たないメソッドはエラーになります。
それ以外はエラーになりません。
Action Cable のチャネルは、アプリのコネクションの識別子、たとえば `identified_by :current_user` の `current_user` にも untyped で答えます。
Action Cable はクライアントが購読したときにはじめて、そのメソッドをチャネルに定義するからです。

```rbs
# sig/railscan/shipping_quote.rbs
class ::ShippingQuote
  RATES: untyped
  def carrier: () ?{ (?) -> untyped } -> untyped
  def initialize: (untyped parcel, ?untyped carrier, ?express: untyped) ?{ (?) -> untyped } -> void
  private def rate: (untyped zone) ?{ (?) -> untyped } -> untyped
  def self.cheapest: (untyped parcel, ?untyped carriers) ?{ (?) -> untyped } -> untyped
end
```

`Data` のクラスには、メンバーごとの読み取りメソッドと、自分の `initialize` が許す形の `new` と `[]` を、位置引数とキーワード引数の両方で書きます。
`Struct` のクラスには、さらにメンバーごとの書き込みメソッドと、`keyword_init` が許す形の `new` を書きます。
`KeyError` のように RBS ではジェネリックなスーパークラスは、型引数をすべて `untyped` にします。
クラスが include するモジュールは、それらのクラスがみな継承するいちばん近いクラスを self 型に持ちます。
`ActiveSupport::Concern` を extend するモジュールは、`included` のブロックをそのクラスを self として動かします。
クラスが prepend する場合は、`prepended` のブロックも同じように動かします。
クラスが `prepend` するモジュールは、そのクラスに `prepend` として書きます。
1 つのモデルだけが include するモジュールの self 型には、`<Model>::_Record` も加わります。
このインターフェースには、カラムや関連などのレコードのメソッドに加え、モデルや他のモジュールが定義し、railscan が untyped として出力する public メソッドも含まれます。
Concern からこれらのメソッドを呼び出せます。
`included` ブロックではモデル自身が self になるので、そこで定義した scope からモデルのクエリメソッドを呼び出せます。
モジュールの他のメソッドでもモデルが self になるため、モデルの private メソッドも呼び出せます。
複数のモデルだけが include するモジュールでは、すべてのモデルで定義が一致するレコードのメソッド（共通の関連など）を `<Module>::_Shared` にまとめ、self 型に加えます。
そのモジュールの `self.class` は、モジュール自身のクラスメソッドにも答えます。
`ActiveSupport.on_load(:active_record) { include M }` や `ActiveStorage::Attachment.include M`、`prepend` のように、アプリがライブラリ内の 1 つのクラスにモジュールを組み込む場合、そのモジュールのメソッドと `included` のブロックは組み込み先のクラスを self として実行されます。
イニシャライザが Active Storage のコントローラ群に include するモジュールのように、ソースだけが定義し、アプリが複数のライブラリのクラスに組み込むモジュールは、それらのクラスに共通するいちばん近いクラスを self 型にします。
`ActiveSupport.on_load(:active_storage_blob) do def accessible_to?(user)` のように、アプリのファイルがライブラリのクラスにメソッドを定義した場合、シグネチャがなければそのクラスのメソッドとして untyped で宣言します。
Active Support が `ActiveSupport::CurrentAttributes` に定義する `set` のように、ライブラリが自分のクラスに定義する public メソッドも、シグネチャがそのクラスにも、シグネチャが include や extend するモジュールやインターフェースにも、クラスの祖先にも宣言していなければ、untyped で宣言します。
C で書いたメソッド、標準ライブラリのメソッド、`new` は RBS に任せます。
`railscan untyped` は、クラスごとにいくつのメソッドを足したかを出します。
Rails がビューに混ぜ込むヘルパーのモジュールは、`ActionView::Base` を self 型に持ち、ルートのヘルパーを含みます。
さらに、そのモジュールを混ぜ込むすべてのビューが持つ、アプリのほかのヘルパーのモジュールの public なメソッド、シグネチャのない gem のヘルパー(`turbo_frame_tag` など)のメソッド、`helper_method` のメソッドを、インターフェース `<Helper>::_View` として self 型に持ちます。
そのため、ヘルパーからほかのヘルパーを呼べます。
ビューはアプリ自身のコントローラとメーラーのものです。
Rails は gem のコントローラにもアプリのヘルパーを混ぜますが、gem のテンプレートはそれを呼ばないからです。
ディレクトリだけの名前空間はモジュールです。
アプリが自分の `lib/active_search/` ディレクトリなどで gem の名前空間を開いた場合、その名前空間は gem のメソッドを持ったままです。
その中の gem のクラスやモジュールは gem のものとして、外からメソッドごと読みます。
ただし、アプリのファイルがメソッドを定義しているものはアプリのものとして読みます。

アプリ自身のコードとは、オートローダーがアプリのルートの中のディレクトリから読むものです。
`vendor/` と、gem が入るディレクトリは除きます。
オートロードされるファイルは、どれも facts の入力です。
テスト、イニシャライザ、アプリが自分で require するファイルはオートロードされないので、起動したアプリはそれらを railscan に見せません。

**シグネチャのない gem のクラスとモジュール。**
アプリのコードが、アプリの読むシグネチャのどれも宣言していないクラスやモジュールを継承、include、extend しているときは、railscan はそれにも骨組みを書きます。
たとえば RBS collection にシグネチャがない gem のクラスです。
骨組みは起動したアプリから読み、そのクラスが定義するメソッドを Ruby が教える引数のまま持ち、シグネチャが知っていればスーパークラスと mixin も持ちます。
名前が解決できるように、それを中に持つクラスとモジュールにも同じことをします。
`Resque.enqueue` や `rescue SQLite3::Exception` のように、コードが名前で直接使うものにも同じことをします。
railscan は、検査するファイルが使う定数のうち、railscan が読むものでは定義されていないものを集め、それぞれが書いた場所で何を指すかを、Ruby が探すのと同じやり方で起動したアプリに聞きます。
`railscan untyped` は、それぞれを元の gem の名前と一緒に出します。
`Net::HTTP` のように RBS がシグネチャを持つ標準ライブラリのクラスには骨組みを書かず、`railscan untyped` が Steepfile に `library "net-http"` を足すように言います。
検査するファイルが、まだアプリに聞いていない定数を使い始めると、たとえばテストが新しい gem を使い始めると、railscan はアプリを読み直します。
railscan がこれを読むのは RBS collection が入ってからです。
入る前は、どのクラスにシグネチャがあるかが分からないからです。

**オートローダーが読まないテストなどのコード。**
Steepfile が検査し、オートローダーが読まない Ruby ファイル、たとえばテストにも、ソースから読んだ骨組みが付きます。
`autoload_lib(ignore: %w[ext])` の `lib/ext` のように、オートロードするディレクトリの中でオートローダーが無視するファイルも同じです。
railscan はそれを実行のたびに Prism で読み、facts には残しません。
そのため、テストを変えてもアプリを読み直す必要はありません。
テストを型検査するには、check の行に `test` を足します。

```ruby
# Steepfile
target :app do
  signature "sig"
  check "app", "test"
end
```

`railscan init` は `check "app", "lib"` と書き、`test` を足すかどうかはアプリに任せます。

ソースからは、クラスやモジュールごとに、テキストで決まるものを読みます。
スーパークラスと、include と extend するモジュールの名前は、それを書いたクラスやモジュールの内側から順に、Ruby が定数を探すのと同じように解決します。
ほかに、定数と、`def`、`attr_reader`、`attr_writer`、`attr_accessor`、`alias`、`alias_method`、Active Support の `delegate` で定義するメソッドを、可視性と、Ruby が示すはずの引数のまま読みます。
`delegate` のメソッドは、Active Support が定義するとおり、まわりの可視性にかかわらず `private: true` がなければ public です。
`ActiveSupport.on_load`、`Rails.application.config.to_prepare`、`Rails.application.reloader.to_prepare`、`after_initialize` のブロックの中のクラス、モジュール、定数は、ブロックの外に書いたものとして読みます。
Rails はフレームワークを読み込んだときやアプリの準備のときにそのブロックを動かし、ブロックは定数を書いた場所に定義するからです。
そのブロックの中のメソッドやマクロはフレームワークのクラスの上で動くので、読みません。
リテラルのメンバーを持つ `Struct.new` と `Data.define` は、`app/` と同じくレコードになります。
オートローダーも読むクラスは、Ruby が示した形をそのまま保ち、ソースだけが定義するメソッドと定数を足します。
二つのファイルが一つのメソッドを違う形で定義すると、そのメソッドはどんな引数も取り、public になります。
どのファイルが後に読まれるかは、テキストには書いていないからです。
テキストで決まらないものは書きません。
`define_method` で作るメソッド、ブロックや条件の中の `def`、ほかのブロックの中のクラス、ほかのクラスやモジュールの中に `class Admin::Report` のように名前空間付きで書いたクラス、`prepend` がそうです。
Action View のタグビルダーは、任意のメソッド名に対して同名の要素を返します。
そのため、検査対象のコードで `tag.lexxy_prompt` のように `tag` に対して呼び出すメソッドは、シグネチャで宣言済みのものを除いて untyped として出力します。

Rails は `test`、`setup`、`teardown` のブロックを、テストを self として動かします。
Rails の RBS はそれらのブロックに self を与えないので、Steep はブロックの中のアサーションをすべてクラスへの呼び出しとして読んでしまいます。
アプリのコードが `ActiveSupport::TestCase` を開き直すか継承するときは、railscan が `sig/railscan/active_support/test_case.rbs` にそのことを書きます。
例のアプリでは、`test/test_helper.rb` がヘルパー `regular` を足しています。

```rbs
class ::ActiveSupport::TestCase
  def self.test: (untyped name) ?{ () [self: instance] -> untyped } -> untyped
  def self.setup: (*untyped) ?{ () [self: instance] -> untyped } -> untyped
  def self.teardown: (*untyped) ?{ () [self: instance] -> untyped } -> untyped
  def regular: (?untyped name) ?{ (?) -> untyped } -> untyped
end
```

アプリの RBS ファイルが宣言するブロックのメソッドは、そのファイルに任せます。
例のアプリの `test/` は診断を一つも出さず、テストの中のカラムの書き間違いは `app/` と同じように名前を挙げて言います。

```
test/models/order_test.rb:16:29: [error] Order has no column stauts. Did you mean status? (columns: id, customer_id, coupon_id, status, total, placed_at, note, created_at, updated_at)
```

**テストに残る診断。**
アプリが読むどの RBS も宣言しないヘルパーの呼び出しは、メソッドがないという診断になります。
たとえば、システムテストの `visit` や `assert_text` は、その元のライブラリの RBS がコレクションに無ければそうなります。
スーパークラスが `ActionDispatch::IntegrationTest` か `ActionDispatch::SystemTestCase` のテストは、Rails がそうするとおりに、ルートのヘルパーに答えます。
どの RBS もスーパークラスを宣言しないテストのクラスは、スーパークラス無しで書くので、そのブロックはクラスを self として動きます。
これらは `railscan baseline` が預かるので、検査では新しく出たものだけを出します。

**アプリが宣言したものが勝ちます。**
アプリ自身の RBS ファイルは、`sig/` の下で `sig/railscan/` の外にある `.rbs` ファイルです。
rbs-inline が `sig/generated/` に書くファイルもここに入ります。
railscan は、それらが宣言するもの、つまりメソッド、属性、エイリアス、定数、スーパークラスを書きません。
モデルのメソッドも同じです。
rbs-inline の三行で、一つのメソッドに本当の型が付きます。

```ruby
# app/services/payments/card_charge.rb
# rbs_inline: enabled

  #: () -> Money
  def amount = @order.total
```

`bundle exec rbs-inline --output=sig/generated app` のあとで:

```
$ bundle exec railscan rbs
removed sig/railscan/payments/card_charge.rbs
```

rbs-inline は、有効にしたファイルのメソッドをすべて宣言し、型の書いていないものは untyped にします。
そのため、railscan のそのクラスの骨組みには書くことが残らなくなりました。
手で書いた RBS ファイルなら、一つのメソッドだけを宣言できます。
`test/fixture/shop/sig/shipping_quote.rbs` は `ShippingQuote#price` を宣言していて、上の骨組みはそのメソッドを書かずに残りを書いています。
アプリのファイルがすべてを宣言したクラスには、railscan はファイルを書きません。
Steep は Steepfile が挙げるものしか読まないので、`signature "sig"` と書きます。

railscan はクラスやモジュールごとに、名前に対応するパスにファイルを一つ書きます。
`Payments::CardCharge` は `sig/railscan/payments/card_charge.rbs` になり、モデルの骨組みはモデルのファイルに入ります。
こうすると、一つのクラスの変更は一つのファイルの変更になり、無くなったクラスのファイルはいっしょに消えます。

**ブロックの中で定義したメソッド。**
Steep はブロックの中で定義したメソッドを、ブロックを囲むクラスのメソッドとして数えます。
けれども Ruby は、そのブロックを動かすクラスやモジュールにメソッドを定義します。
railscan は、ブロックが始まる行の行末にコメントを足して、検査器にそれがどれかを伝えます。
コメントを足すのは検査器に渡すテキストだけで、アプリのファイルは変えません。
行末に足すだけなので、行と列は動きません。
`X = Data.define(...) do`、`Struct.new`、`Class.new`、`Module.new` には `# @implements ::X` を足します。
Concern の `class_methods do` には `# @implements ::Concern::ClassMethods` を足し、その中の各メソッドの `def` の行に `# @type self: singleton(::Model)` を足します。
このモデルは Concern を include する一つのモデル、なければ Concern の self 型で、メソッドはそのクラスの上で動きます。
Concern が自分で書いた `module ClassMethods` には `@implements` は要らず、その中のメソッドに同じ `@type self` を足します。
`ActiveSupport.on_load(:active_storage_blob) do` のブロック内でメソッドを定義している場合は、Rails がブロックを実行したクラスを示す `# @implements ::ActiveStorage::Blob` を追加します。
メソッドを定義していない場合は `# @type self: singleton(::ActiveStorage::Blob)` を追加します。
モデル内や Concern の `included do` 内にある `has_many :items do` のブロックには、Active Record がそのブロックから生成するモジュールを示す `# @implements ::Model::ItemsAssociationExtension` を追加します。
そのモジュールを extend するすべての関連が同じモデルを参照する場合は、各メソッドの `def` の行に `# @type self: ::Item::ActiveRecord_Associations_CollectionProxy & ::Model::ItemsAssociationExtension` を追加します。
これは、モジュールを extend したプロキシがメソッド実行時の self になるためです。
`before_action do`、`before_save do`、`rescue_from KeyError do`、`content_security_policy do |policy|` のように、Rails がインスタンスの上で動かすコールバックのブロックには、`# @type self: ::Klass` を足します。
クラスの本体でも、Concern の `included do` の中でも同じです。
Concern では、include するクラスが一つならそのクラス、そうでなければ `::ApplicationController & ::Concern` のように self 型と Concern を合わせた型にします。
これでブロックから Concern の private メソッドを呼べます。
シグネチャが名前を宣言していないとき、行がすでにコメントで終わるとき、`class_methods` や関連のブロックのメソッドに一行で書く `def` があるときは、ブロックをそのままにします。
一行の `def` には、self を書ける自分の行がないからです。
Steep には railscan が渡すテキストを読ませます。
scarp はファイルを読むので、アプリのファイルへのリンクと書き換えたファイルを置いた一時フォルダで動かします。

**コントローラのマクロのラムダ。**
Rails は `rate_limit` の `by:` と `with:`、`protect_from_forgery`、`content_security_policy`、`allow_browser` の `if:` と `unless:` のラムダ、`allow_browser` の `block:` のラムダ、`etag` のブロックを、リクエストを受けたコントローラの上で動かします。
しかし Rails のシグネチャはどれも untyped で受けるので、ラムダの self はクラスのままです。
railscan はコントローラごとに `rate_limit`、`protect_from_forgery`、`content_security_policy`、`allow_browser`、`etag` を書き、そのラムダとブロックの self をそのコントローラにします。
これで `with: -> { redirect_to root_path }` はコントローラの上で検査されます。
代わりに Symbol を渡す形は別のオーバーロードにします。
`ApplicationController` の Concern のように、一つのコントローラだけが include する Concern は、`included` のブロックとメソッドをそのコントローラの上で動かします。
これでそこに書いたラムダからも、コントローラと Concern の private メソッドを呼べます。

**belongs_to のデフォルト値**
Rails は `belongs_to :account, default: -> { board.account }` のラムダを、レコードを self として実行します。
railscan はモデルの `belongs_to` にその関連専用のオーバーロードを追加し、`default:` のラムダ内の self にモデルのインスタンス型を指定します。
これにより、`board` はレコードに対するメソッド呼び出しとして検査されます。

**private な定数。**
`private_constant` で private にした定数は、ふつうの定数として書きます。
RBS には private な定数がないからです。
Ruby は起動したアプリに private な定数を一覧で見せないので、railscan は定数を定義するファイルから読みます。
これでそのクラスの中のコードは定数を使えますが、Ruby が拒む外からの読み出しも Steep は通します。

**Steep が追えないもの。**
骨組みが正確に書いた Ruby でも、Steep が別の読み方をするために診断が出るものがあります。
Steep は、スコープのブロックの中や、`class_methods do ... end` や関連のブロックの中の一行の `def` のように、railscan が印を付けないブロックの中で定義したメソッドを、ブロックを囲むクラスのメソッドとして数えます。
スコープの本体や `rescue_from ..., with: -> { ... }` のように、クラスの本体に書いたラムダは、クラスを self として型を付けます。
`new(*values)` や `new(**hash)` のような展開を、必須の引数に渡すことを拒みます。
例のアプリでは、このうち三つが出ます。
最後の二行は、`Order` のスコープのブロックから出ます。

```
app/models/concerns/labelled.rb:8:30: [error] Type `singleton(::ApplicationRecord)` does not have method `order`
app/models/concerns/labelled.rb:12:8: [warning] Method `::Labelled#label_prefix` is not declared in RBS
app/models/order.rb:21:8: [warning] Method `::Order#newest_first` is not declared in RBS
app/models/order.rb:21:23: [error] Type `::Order` does not have method `order`
```

## 機能別の処理内容

表の一行が Rails の機能の一つの系統で、railscan がそれに書くものと、untyped のまま残るものを示します。
正確とは、Steep がまちがった呼び出しを拒み、正しい呼び出しを受け入れることです。

| 機能 | railscan が書くもの | 正確か untyped か |
|---|---|---|
| カラム | カラムごとの読み出し、書き込み、`x?`、変更追跡のメソッド | 正確。JSON やシリアライズしたカラムと、railscan の知らない型は、`config/railscan.rb` が宣言するまで untyped |
| カラムのない属性(`attribute`) | 同じメソッドと、`new`、`update`、`assign_attributes` のキーワード | 正確。クエリの条件には取りません |
| `alias_attribute` | 別名でのカラムのメソッドと、すべての条件、代入、カラムのリテラルでの別名 | 正確 |
| クエリの条件(`where`、`find_by`、`exists?`、`rewhere`、`destroy_by`、`where.not`) | カラムと別名ごとの、受け取る型付きのキーワード | 正確。生の SQL、入れ子の条件、文字列のキーは untyped |
| カラム名(`order`、`pluck`、`pick`、`select`、`group`、`calculate`、`maximum`) | カラムと別名ごとのシンボル | 正確。文字列は検査しません |
| セッターを経由しない更新(`update_columns`、`update_column`、`increment!`、`toggle!`) | カラムごとのキーワードかシンボル。`increment` と `toggle` はどの属性も取ります | カラムは正確に検査します。未リリース版では、Rails 8.1 以降で `update_column` と `update_columns` に `touch:` を指定できます。値の型は `untyped` です |
| `in_batches`（未リリース版） | モデル、リレーション、関連のプロキシで呼び出せます | ブロックなしでは `BatchEnumerator` を返します。ブロックを渡すと、バッチごとにそのモデルのリレーションをブロックに渡します |
| 関連 | 読み出し、書き込み、`build_x`、`create_x`、`x_ids` と、`includes`、`joins`、`where.missing`、`where.associated` のシンボル | 正確。ポリモーフィックな関連は untyped |
| 関連の拡張(`extend:` かブロック) | 読み出しが、プロキシとそのモジュールをあわせた型を返します | 読み出しでは正確。`where` などでつないだリレーションはそのメソッドに答えないので、Steep はその呼び出しを拒みます |
| enum | 述語、`!` の付いたメソッド、スコープと、カラムの値としてのラベル | 正確 |
| スコープ | モデル、リレーション、プロキシのメソッドと、インターフェース `_Scope_<name>` を通したスコープのブロックのメソッド | 引数は untyped。スコープからつないだリレーションはブロックのメソッドに答えないので、Steep はその呼び出しを拒みます |
| Rails が生成するメソッド(`has_secure_password`、`has_secure_token`、`accepts_nested_attributes_for`、`delegated_type`、ストアのアクセサ、添付、`thread_mattr_accessor` などのクラスメソッド) | Ruby が示す引数を持つ、それぞれのメソッド | 戻り値は untyped |
| `delegate_missing_to` | 一つのモデルへの関連なら、そのモデルの public なメソッドのうち、レコード自身が答えないもの | 戻り値は untyped。ほかの行き先には何も宣言せず、`railscan untyped` が並べます |
| リレーションやプロキシでの、モデルのクラスメソッド | アプリのファイルがモデルに与える public なクラスメソッドと、`has_secure_password` の `find_by_password_reset_token` のように Rails がそのモデルだけに定義するもの | untyped |
| テーブルのないモデル | クエリのメソッド | untyped。`railscan untyped` が並べます |
| ルートのヘルパー(含めるクラスがすべて持つモジュールでも) | Rails が取り込むところ、`Rails.application.routes.url_helpers` そのもの、結合テストとシステムテストでの `_path` と `_url` のヘルパー。エンジンのコントローラも含め、Rails が取り込むところの `main_app` と、それが答える同じヘルパー。`_url` のヘルパーのあるところの `polymorphic_url` と `polymorphic_path`、その `edit_` と `new_` の形 | 戻り値は `String`、引数は untyped |
| `ActionController::Base` など、アプリが継承する Rails のクラスに gem が混ぜたモジュール | そのクラスへの include や extend と、シグネチャが無ければモジュールの骨組み | モジュールのメソッドは untyped |
| `config.app_version = ...` のような `Rails.application.config` の設定 | Rails のシグネチャが宣言していなければ、`Rails::Application::Configuration` にそれぞれの読み書きのメソッド | untyped |
| メーラー | クラスメソッドとしての各アクションと、`with` のあとの各アクション | 戻り値は配送と `Mail::Message` をあわせた型、引数は untyped |
| `CurrentAttributes` | public なインスタンスメソッドを、クラスメソッドとして | untyped |
| アプリのほかのクラスとモジュール | 骨組み(スーパークラス、混ぜ込むモジュール、定数、引数付きの各メソッド) | 形は正確で、型はすべて untyped |
| `record[:name]` と `read_attribute` | Rails の RBS にあるもののほかは何も書きません | untyped。独自の `select` で読んだレコードは、スキーマにない名前にも答えるからです |
| Steepfile が検査し、オートローダーが読まないコード(テストなど) | ソースから読んだ骨組みと、テストを self とする `test`、`setup`、`teardown` のブロック | ソースで決まるところは形が正確で、型はすべて untyped |
| イニシャライザと、Steepfile が検査しない、アプリが自分で require するファイル | 何も書きません | 読みません |

## railscan が説明を補うエラー

`railscan check` が診断を言い直すのは、Steep がクエリのメソッド(`where`、`find_by`、`order`、`pluck`、`includes`、`update!`、`create!` ほか、`lib/railscan/registry.rb` にあるもの)の呼び出しを拒み、その理由を facts で説明できるときです。

```
app/services/checkout.rb:17:37: [error] Order has no column staus. Did you mean status? (columns: ...)
app/services/checkout.rb:22:38: [error] LineItem.order_id takes Order::Id, Integer, or String, not Customer::Id.
```

一つ目は、モデルが持たないカラムや関連の名前と、いちばん近い名前を言います。
二つ目は、カラムが受け取らない型の値を言います。
ほかの診断は Steep が書いたとおりに出します。
受け手は、Steep の型でモデル、そのリレーション、その関連のプロキシでなければなりません。
型の付いていない値への呼び出しは検査されません。
`railscan unchecked` がそれを一つずつ並べます。

## アプリ自身の RBS の誤り

アプリ自身の RBS ファイルが宣言するものは、railscan の書くものより優先されます。
そのため、正しくても誤っていても、Steep はすべての呼び出し元をそれに照らして検査します。
Steep が RBS と比べるのは、検査するソースにある `def` だけで、それも引数の数だけです。
可視性、`define_method`、`attr_*`、`module_function`、`private_class_method`、ライブラリが定義するものは見ません。
railscan は、それらのファイルが宣言するクラス、メソッド、定数を一つずつ、起動したアプリに問い合わせます。
`railscan check` は、アプリが否定する宣言を、ID が `Railscan::FalseSignature` のエラーとして、宣言が書かれた場所に出します。
例のアプリに、`test/shop_test.rb` が置く RBS ファイルとコードを足すと、次のように出ます。

```
sig/stockroom.rbs:4:2: [error] The signature declares the constant Stockroom::AISLES, but the app does not define Stockroom::AISLES
sig/stockroom.rbs:5:2: [error] The signature declares Stockroom.open public, but the app's Stockroom.open is private
sig/stockroom.rbs:6:15: [error] The signature lets Stockroom#restock take (String sku), but the app's Stockroom#restock needs 2 positional arguments
sig/stockroom.rbs:13:2: [error] The signature declares Stocktake#tally public, but the app's Stocktake#tally is private
```

`Stockroom.open` は `private_class_method` で private になっています。
`Stockroom#restock` は `define_method` に引数二つのブロックを渡して定義しています。
`Stocktake#tally` は `module_function` で private のインスタンスメソッドになっています。

比べるのはアプリ自身の RBS ファイル、つまり `sig/railscan/` の外の `sig/**/*.rbs` で、rbs-inline の `sig/generated/` も含みます。
railscan が出すのは次のものです。

- アプリが定義しないクラスやモジュール。
  最初に宣言された場所に一度だけ出し、その中身については何も出しません。
- アプリではモジュールのクラス、アプリではクラスのモジュール。
- アプリの、名前のあるいちばん近いスーパークラスと違うスーパークラス。
  `Data.define` が作るクラスのような名前のないクラスは、RBS には書けないからです。
- RBS が include や prepend するのに、クラスやモジュールの祖先にないモジュールと、extend するのに、特異クラスの祖先にないモジュール。
- クラスやモジュールが、自分でも、`Object` より下の祖先でも定義しない定数。
- アプリがインスタンス側か特異側のどちらか、宣言された側に持たないメソッド。
- RBS では public なのにアプリでは private か protected のメソッドと、RBS では private なのにアプリでは public のメソッド。
- メソッドが受け取らない呼び出しを許すオーバーロード。
  メソッドが求めるより少ない位置引数、受け取るより多い位置引数、メソッドにない可変長引数、受け取らないキーワード、必須なのに省略できるキーワード、メソッドにないキーワードの可変長引数のどれかです。
  キーワードを一つも受け取らないメソッドに渡したキーワードは、位置引数一つとして届くので、そのように数えます。
  `new` は `initialize` と比べます。

アプリが確かに言えないところでは、何も出しません。

- その側の `method_missing` が答えられるメソッド。
  クラスやモジュール自身か、`Object` より下の祖先が `method_missing` を定義しているときです。
- 下のクラスやモジュールが定義するメソッド。
  抽象メソッドがこれに当たります。
- アプリの中で何も include も extend もせず、継承もしていないモジュールのインスタンスメソッド。
  そのメソッドは、include する側から来ることがあるからです。
- RBS では private、アプリでは protected のメソッド。
  RBS には protected がないからです。
- 読み込むときにエラーになったクラスやモジュール。
- Steepfile が検査し、オートローダーが読まないコード、たとえばテストが定義するクラスやモジュール。
  アプリはそのコード無しで起動するからです。
- 書かれた名前が、宣言されたものを指さないか、クラスの別名を指すスーパークラスやモジュール。
  `use` 指令のあるファイルのものも出しません。
  `use` はそのファイルでの名前の意味を変えるからです。
- メソッドが受け取るブロック、`(?)` と書いたオーバーロード、C のメソッドや `...` で引数を渡すメソッドのように、何でも受け取るメソッド。
- アプリにあって、どの RBS も宣言しないメソッド。
  railscan の骨組みがそれを書きます。
- `sig/railscan/` が宣言するもの。

facts は答えを `answers` に、問い合わせた名前ごとに持ちます。
facts に問い合わせていない名前を RBS ファイルが書くと、railscan はアプリを読み直します。
`check --frozen` は読み直さず、2 で終わってその場所を出します。

## 決まりごと

**読む型と書く型。**
属性には型が二つあります。
読んだときに返る型と、代入やクエリの条件が受け取る型です。
enum はラベルを文字列で読み、シンボルでも受け取ります。
時刻は `ActiveSupport::TimeWithZone` で読み、`Time` も受け取ります。
decimal は `BigDecimal` で読み、`Integer` も受け取ります。
クエリの条件は、カラムが受け取るものに加えて、nil、その配列、その Set、その範囲も受け取ります。

**保存されたレコード。**
読み取りの型は、保存済みのレコードを前提にします。
主キーは値があるものとして読み、`NOT NULL` のカラムは nil でないものとして読み、必須の `belongs_to` は nil でなくそのレコードとして読みます。

**独自の型。**
アプリが定義した属性の型クラスは、`config/railscan.rb` が Ruby の型を宣言するまで untyped です。
クラスか RBS の型の文字列、またはその配列を渡します。
一つの型クラスを多くのカラムで使うときは、ブロックが型オブジェクトを受け取ります。

```ruby
# config/railscan.rb
Railscan.attribute_type "TypedId::Type" do |type|
  { reads: type.id_class, writes: [type.id_class, Integer, String] }
end
Railscan.attribute_type "Money::Type", reads: Money, writes: [Money, Integer]
```

そのクラス自体(ここでは `TypedId` と `Money`)の RBS は、アプリの他のクラスと同じく、アプリが用意します。

**untyped のまま残るもの。**
型は正確か `untyped` かのどちらかで、近いだけの型は書きません。
`railscan untyped` は、次のものを理由付きで並べます。

- JSON やシリアライズしたカラム。
  形が宣言されていないからです。
- railscan の知らない属性の型。
  アプリ自身の型やアダプタの型がそうで、`config/railscan.rb` で宣言するまで untyped です。
- テーブルのないモデル。
  クラスはクエリのメソッドに untyped で答え、レコードはどのカラムにも答えません。
- `delegate_missing_to` の行き先のうち、一つのモデルへの関連でないもの。
  モデルはそこへ渡すメソッドを一つも宣言しないので、RBS ファイルが宣言するまで、その呼び出しはエラーになります。
- RBS のインターフェース名の終わりにできない名前のスコープ。
  そのスコープが返すリレーションは、ブロックのメソッドに一つも答えません。
- ストアのキーと、Active Storage の添付。
  そのメソッドは `untyped` を受け取って返す形で書きます。
- ポリモーフィックな関連と、railscan が読まないモデルへの関連。
  抽象クラス、テーブルのないモデル、アプリが読むどのシグネチャも宣言していない gem のモデルがそうです。
- 複合主キーと、主キーのないテーブル。
- railscan が enum のオプションを読む前に読み込まれたモデルの enum。
  イニシャライザから読み込んだときがそうです。
- `first name` のように、RBS がキーワードとして書けない名前のカラム。
  条件と代入のキーワードから外します。
- アプリ自身のクラスのメソッドの、引数と戻り値。
  アプリの RBS ファイルが宣言するまで untyped です。
- アプリが読むどの RBS も宣言していないスーパークラス、混ぜ込むモジュール、self 型。
  骨組みはそれを書かずに書きます。
- protected のメソッド。
  RBS では書けないので、public として書きます。
- RBS が名前を書けないクラス、メソッド、定数。
  書かずに外します。
- Rails がモデルに生成するメソッドを、アプリのファイルが定義し直したもの。
  動くのはアプリが書いたほうなので、Rails の型ではなく、骨組みの untyped の型で書きます。

RBS が書けない順番で引数を並べたメソッド、たとえば省略できる引数のあとに必須の引数があるメソッドは、そこでどんな位置引数も受け取ります。
RBS が書けない名前のキーワードを持つメソッドは、どんなキーワードも受け取ります。

次のものも、作りとして untyped にしています。
`build_x` と `create_x` の属性、スコープの引数、関連やテーブルにかける入れ子の条件、生の SQL、`group`、`sum`、`average` の結果、二つ以上のカラムの `pluck`、enum の対応表の値です。

railscan はアプリ自身のファイルが定義するモデルを読みます。
`app/models` の下と、`vendor/` を除くルートの下のほかの場所です。
たとえば `lib/` でライブラリの名前空間に足したモデルです。
そのモデルは、railscan が読むか、シグネチャが宣言している一番近い親クラスの上に立ちます。
たとえば `ActionText::Record` です。
抽象クラスは飛ばし、テーブルのないモデルにはクエリのメソッドを untyped で書きます。
アプリが読み込むシグネチャで `ActiveStorage::Attachment` のようなライブラリのモデルが通常のクラスとして宣言されている場合、railscan はそのモデルも読み取ります。
アプリのモデルと同じ方法でシグネチャを生成し、宣言済みの項目は除きます。
これにより、クエリメソッドやアプリがそのテーブルに追加したカラムも型検査の対象になります。
ただし、ライブラリのシグネチャにそのモデルの `ActiveRecord_Relation` がすでに定義されている場合は、ライブラリ側の型定義をそのまま使います。

## scarp で検査する

[scarp](https://rubygems.org/gems/scarp) は Rust で書かれた型検査器で、Steep 2.1 と同じ診断を出します。
scarp の gem がバンドルにあり、そのプラットフォーム用のバイナリを持っていれば、`railscan check`、`railscan baseline`、`railscan unchecked`、`railscan init` は scarp で型検査します。
出力は Steep のときと同じです。
例のアプリの検査は、Steep で 8.3 秒、scarp で 1.2 秒でした。
railscan の隣に gem を足します。

```ruby
group :development do
  gem "railscan", require: false
  gem "scarp", require: false
end
```

scarp のバイナリがあるのは、Apple シリコンの macOS と、glibc の Linux です。
ほかのプラットフォームや、gem がないときは、railscan は Steep で検査します。
Steep は railscan の依存のままです。
`RAILSCAN_CHECKER=steep` は、何が入っていても Steep で検査します。
`RAILSCAN_CHECKER=scarp` は、scarp が動かないときに止まります。
scarp は自分を実験だと言っています。
2 つの結果が違うときは、Steep が正しいです。

## しくみ

`railscan facts` は、アプリ自身のバンドルで、`bin/rails runner` を通してアプリの中で `lib/railscan/reflect.rb` を動かします。
ほかはすべて、それが書いた JSON を読むだけで、アプリを起動しません。
`lib/railscan/declarations.rb` がアプリ自身の RBS ファイルとライブラリの RBS が宣言するものを読みます。
`lib/railscan/outline.rb` が、検査するコードのうちオートローダーが読まないもののクラスとモジュールを、ソースから読みます。
`lib/railscan/signatures.rb` が facts とその宣言と読んだクラスから RBS を書きます。
Steep に触れるのは `lib/railscan/project.rb` だけで、scarp を読むのは `lib/railscan/scarp_project.rb` だけです。
Reflect は、アプリ自身の RBS ファイルが宣言するクラス、メソッド、定数にも答えます。
railscan はその名前を、ただの名前を並べたファイルにして渡します。
`lib/railscan/false_signatures.rb` が、それらのファイルの宣言とアプリの答えを比べます。

## 動作環境

Ruby 3.3 以上と Steep 2.1 で動きます。
Rails 8.1.4.1 と SQLite で試しています。

## ライセンス

MIT です。
[LICENSE](LICENSE) を見てください。
