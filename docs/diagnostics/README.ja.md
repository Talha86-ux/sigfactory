# 呼び出しの診断とアプリの RBS の修正

[sigfactory](../../README.ja.md)

## sigfactory がエラーメッセージを書き換えるケース

`sigfactory check` は、Steep がクエリメソッド（`where`、`find_by`、`order`、`pluck`、`includes`、`update!`、`create!` など `lib/sigfactory/registry.rb` に登録されているメソッド）の呼び出しをエラーにし、その理由を facts から説明できる場合に、診断メッセージを分かりやすく書き換えます。

```
app/services/checkout.rb:17:37: [error] Order has no column staus. Did you mean status? (columns: ...)
app/services/checkout.rb:22:38: [error] LineItem.order_id takes Order::Id, Integer, or String, not Customer::Id.
```

1 つ目はモデルに存在しないカラム名や関連名を指定した場合で、最も近い名前の候補を添えて報告します。
2 つ目はカラムが受け付けない型の値を渡した場合です。
それ以外の診断は Steep の出力をそのまま表示します。
なお、書き換えの対象になるのは Steep 上でレシーバがモデル・リレーション・関連プロキシの型になっている呼び出しに限られます。
レシーバが `untyped` の呼び出しは検査されず、`sigfactory unchecked` で一覧を確認できます。

## レコードを保存する前の読み取り

`NOT NULL` カラムと主キー、データベースが関連先の行を必ず持たせている `belongs_to` は、保存済みのレコードでは `nil` にならないものとして、まだ保存されていないかもしれないレコードでは「その型または `nil`」として型付けされます（[保存済みレコードの前提](../rules/README.ja.md#保存済みレコードの前提) を参照）。
こうした読み取りが `nil` になり得るために Steep がその先の呼び出しをエラーにした場合、`sigfactory check` はカラム名または関連名と、レコードが保存されていないかもしれない理由を表示します。

```
app/models/story.rb:12:41: [error] Story#title can be nil here. This validate block runs before the record is saved. nil has no method starts_with?.
app/models/story.rb:31:16: [error] Story#title can be nil here. check_title runs before the record is saved: a validate block calls it. nil has no method size.
app/models/story.rb:40:22: [error] Story#url can be nil here. tidy_url runs before the record is saved: it is a before_save callback. nil has no method strip.
app/models/story.rb:52:12: [error] Story#url can be nil here. The writer link= can run before the record is saved. nil has no method strip.
app/services/submit.rb:8:16: [error] Story#title can be nil on a record from Story.new until it is saved. nil has no method strip.
```

- 「here」は、行が書き込まれる前に Rails が実行するコードです。
  2 文目は、Rails が実行するもの（`validate` や `before_save` のようにモデルに書かれたコールバック、ライター、`initialize`）を示します。
  そこからこのコードまでに複数のメソッドを経る場合は、途中のメソッドも示します（例: `label runs before the record is saved: the before_save callback tidy calls it through shorten.`）。
- ライターは保存済みのレコードでも実行されるため、「保存前に実行され得る」（can run）と表示します。
- 「a record from Story.new」は、型の上でまだ保存されていないかもしれないレコードです。
  `new`、`build`、`find_or_initialize_by` が返したレコードと、それらのブロックが受け取るレコードが該当します。
  この文は「保存されていない」とは言いません。
  型検査は保存を追いかけないため、同じ変数は `save!` のあとでも同じように読まれます。
- `sigfactory assumed` は、Rails が書き込みの前に実行しないメソッドの中の同じ読み取りを「if」を使って表示します（例: `Story#score can be nil if gone? runs before the record is saved. nil has no method <.`）。
  アプリがそのメソッドを保存前のレコードで呼んだときだけ `nil` になるためです。
  `check` はこれを診断として出しません。
- 書き換えの対象は、読み取った値に対する呼び出しがエラーになった場合だけです。
  その値を引数に渡したり変数に入れたりした先の診断は、Steep の出力のまま表示します。

直すには、`nil` かどうかを確かめるか（`title&.strip`、`return if title.nil?`）、クエリが返したレコードからカラムを読みます。
これらの診断の kind は `unsaved_read` です。
上のクエリの診断と違い、ベースラインに入ります。
すでにあるコードに多く含まれることがあるためです。

## アプリ自身の RBS の誤り

アプリ自身の RBS ファイルに書かれた宣言は sigfactory の生成物より優先されるため、内容に誤りがあっても Steep はその宣言を正としてすべての呼び出し元を検査します。
Steep が RBS と照合するのは検査対象ソース内の `def` の引数の数だけで、可視性、`define_method`、`attr_*`、`module_function`、`private_class_method`、ライブラリが定義するメソッドなどは確認しません。

sigfactory はアプリ自身の RBS ファイルで宣言されたクラス・メソッド・定数を起動したアプリに問い合わせ、実際の定義と食い違う宣言を `Sigfactory::FalseSignature` エラーとして RBS 上の該当箇所に報告します。
サンプルアプリに `test/shop_test.rb` の RBS とコードを追加すると、次のように検出されます。

```
sig/stockroom.rbs:4:2: [error] The signature declares the constant Stockroom::AISLES, but the app does not define Stockroom::AISLES
sig/stockroom.rbs:5:2: [error] The signature declares Stockroom.open public, but the app's Stockroom.open is private
sig/stockroom.rbs:6:15: [error] The signature lets Stockroom#restock take (String sku), but the app's Stockroom#restock needs 2 positional arguments
sig/stockroom.rbs:13:2: [error] The signature declares Stocktake#tally public, but the app's Stocktake#tally is private
```

`Stockroom.open` は `private_class_method` で private に、`Stockroom#restock` は `define_method` で引数 2 つのブロックとして定義され、`Stocktake#tally` は `module_function` で private インスタンスメソッドになっています。

検査対象は `sig/sigfactory/` を除く `sig/**/*.rbs`（`rbs-inline` が出力する `sig/generated/` を含む）です。
sigfactory は次の誤りを報告します。

- アプリに定義されていないクラスやモジュール（最初の宣言箇所に 1 度だけ報告し、中身のメンバーについては報告しません）
- アプリではモジュールなのにクラスとして宣言されているもの、またはその逆
- アプリの最も近い名前付きスーパークラスと一致しないスーパークラス（`Data.define` が作る無名クラスなどは RBS に書けないため）
- RBS で `include` や `prepend` しているのにクラス・モジュールの祖先に含まれないモジュール、または `extend` しているのに特異クラスの祖先に含まれないモジュール
- そのクラス・モジュール自身および `Object` より下の祖先で定義されていない定数
- 宣言された側（インスタンス側または特異側）にアプリが持たないメソッド
- RBS では public なのにアプリでは private または protected なメソッド、および RBS では private なのにアプリでは public なメソッド
- 実際のメソッドが受け付けない呼び出しを許しているオーバーロード（必須位置引数の不足、位置引数の超過、存在しない可変長引数、受け取らないキーワード引数、必須キーワード引数の省略許可、存在しないキーワード可変長引数）。
  キーワード引数を受け取らないメソッドに渡したキーワードは 1 つの位置引数として渡されるため、そのように判定します。
  `new` は `initialize` と照合します。

一方で、起動したアプリから確実に判定できない次のケースは報告しません。

- クラス・モジュール自身または `Object` より下の祖先で `method_missing` が定義されており、応答できる可能性があるメソッド
- サブクラスや下位のモジュールで定義されるメソッド（抽象メソッドなど）
- アプリ内のどこからも `include`・`extend`・継承されていないモジュールのインスタンスメソッド（組み込み先から提供されるメソッドを参照し得るため）
- RBS では private、アプリでは protected なメソッド（RBS に protected がないため）
- 読み込み時に例外が発生したクラスやモジュール
- テストなど、`Steepfile` の検査対象でありながらオートローダーが読み込まないコードで定義されたクラスやモジュール（アプリはそのコードなしで起動するため）
- 参照先が未宣言またはクラスエイリアスになっているスーパークラスやミックスイン、および `use` 指令を含むファイル内のもの（`use` により名前の解決先が変わるため）
- メソッドが受け取るブロック、`(?)` で書かれたオーバーロード、C 実装のメソッドや `...` で転送するメソッドなど任意の引数を受け取るメソッド
- アプリに存在するがどの RBS にも宣言されていないメソッド（sigfactory のスケルトンが出力します）
- `sig/sigfactory/` 内の宣言

問い合わせ結果は facts の `answers` に名前ごとで保存されます。
RBS ファイルに未問い合わせの名前が追加された場合はアプリを再起動して再取得します（`check --frozen` の場合は再起動せず、該当箇所を表示して終了コード 2 で終了します）。
