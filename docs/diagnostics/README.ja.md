# 呼び出しの診断とアプリの RBS の修正

[sigfactory](../../README.ja.md)

## sigfactory が説明を補うエラー

`sigfactory check` が診断を言い直すのは、Steep がクエリのメソッド(`where`、`find_by`、`order`、`pluck`、`includes`、`update!`、`create!` ほか、`lib/sigfactory/registry.rb` にあるもの)の呼び出しを拒み、その理由を facts で説明できるときです。

```
app/services/checkout.rb:17:37: [error] Order has no column staus. Did you mean status? (columns: ...)
app/services/checkout.rb:22:38: [error] LineItem.order_id takes Order::Id, Integer, or String, not Customer::Id.
```

一つ目は、モデルが持たないカラムや関連の名前と、いちばん近い名前を言います。
二つ目は、カラムが受け取らない型の値を言います。
ほかの診断は Steep が書いたとおりに出します。
受け手は、Steep の型でモデル、そのリレーション、その関連のプロキシでなければなりません。
型の付いていない値への呼び出しは検査されません。
`sigfactory unchecked` がそれを一つずつ並べます。

## アプリ自身の RBS の誤り

アプリ自身の RBS ファイルが宣言するものは、sigfactory の書くものより優先されます。
そのため、正しくても誤っていても、Steep はすべての呼び出し元をそれに照らして検査します。
Steep が RBS と比べるのは、検査するソースにある `def` だけで、それも引数の数だけです。
可視性、`define_method`、`attr_*`、`module_function`、`private_class_method`、ライブラリが定義するものは見ません。
sigfactory は、それらのファイルが宣言するクラス、メソッド、定数を一つずつ、起動したアプリに問い合わせます。
`sigfactory check` は、アプリが否定する宣言を、ID が `Sigfactory::FalseSignature` のエラーとして、宣言が書かれた場所に出します。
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

比べるのはアプリ自身の RBS ファイル、つまり `sig/sigfactory/` の外の `sig/**/*.rbs` で、rbs-inline の `sig/generated/` も含みます。
sigfactory が出すのは次のものです。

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
  sigfactory の骨組みがそれを書きます。
- `sig/sigfactory/` が宣言するもの。

facts は答えを `answers` に、問い合わせた名前ごとに持ちます。
facts に問い合わせていない名前を RBS ファイルが書くと、sigfactory はアプリを読み直します。
`check --frozen` は読み直さず、2 で終わってその場所を出します。
