# 生成される型定義と Rails の機能別対応

[sigfactory](../../README.ja.md)

## アプリ自身のクラス

sigfactory は、アプリのオートローダーがアプリのルート配下から読み込むすべてのクラスとモジュールについて、RBS のひな形を生成します。
ひな形には、スーパークラス、`include`、`prepend`、`extend` で組み込むモジュール、定数、アプリ内で定義したメソッドが含まれます。
メソッドの可視性と引数は Ruby から取得したとおりに記載します。
引数と戻り値はすべて `untyped` で、`initialize` は `void` を返し、どのメソッドも省略できるブロックを受け取ります。
引数の数の違う呼び出し、メソッドが受け取らないキーワード、クラスが持たないメソッドはエラーになります。
それ以外はエラーになりません。
Action Cable のチャネルは、アプリのコネクションの識別子、たとえば `identified_by :current_user` の `current_user` にも untyped で答えます。
Action Cable はクライアントが購読したときにはじめて、そのメソッドをチャネルに定義するからです。

```rbs
# sig/sigfactory/shipping_quote.rbs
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
このインターフェースには、カラムや関連などのレコードのメソッドに加え、モデルや他のモジュールが定義し、sigfactory が untyped として出力する public メソッドも含まれます。
Concern からこれらのメソッドを呼び出せます。
`included` ブロックではモデル自身が self になるので、そこで定義した scope からモデルのクエリメソッドを呼び出せます。
モジュールの他のメソッドでもモデルが self になるため、モデルの private メソッドも呼び出せます。
複数のモデルだけが include するモジュールでは、すべてのモデルで定義が一致するレコードのメソッド（共通の関連など）を `<Module>::_Shared` にまとめ、self 型に加えます。
そのモジュールの `self.class` は、モジュール自身のクラスメソッドにも答えます。
`ActiveSupport.on_load(:active_record) { include M }` や `ActiveStorage::Attachment.include M`、`prepend` のように、アプリがライブラリ内の 1 つのクラスにモジュールを組み込む場合、そのモジュールのメソッドと `included` のブロックは組み込み先のクラスを self として実行されます。
`ActiveRecord::Base.singleton_class.prepend M` のように、アプリがライブラリの 1 つのクラスを extend するモジュールは、メソッドをそのクラス自身の上で実行します。
イニシャライザが Active Storage のコントローラ群に include するモジュールのように、ソースだけが定義し、アプリが複数のライブラリのクラスに組み込むモジュールは、それらのクラスに共通するいちばん近いクラスを self 型にします。
`ActiveSupport.on_load(:active_storage_blob) do def accessible_to?(user)` のように、アプリのファイルがライブラリのクラスにメソッドを定義した場合、シグネチャがなければそのクラスのメソッドとして untyped で宣言します。
Active Support が `ActiveSupport::CurrentAttributes` に定義する `set` のように、ライブラリが自分のクラスに定義する public メソッドも、シグネチャがそのクラスにも、シグネチャが include や extend するモジュールやインターフェースにも、クラスの祖先にも宣言していなければ、untyped で宣言します。
C で書いたメソッド、標準ライブラリのメソッド、`new` は RBS に任せます。
`sigfactory untyped` は、クラスごとにいくつのメソッドを足したかを出します。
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
テスト、イニシャライザ、アプリが自分で require するファイルはオートロードされないので、起動したアプリはそれらを sigfactory に見せません。

**シグネチャのない gem のクラスとモジュール。**
アプリのコードが、アプリの読むシグネチャのどれも宣言していないクラスやモジュールを継承、include、extend しているときは、sigfactory はそれにも骨組みを書きます。
たとえば RBS collection にシグネチャがない gem のクラスです。
骨組みは起動したアプリから読み、そのクラスが定義するメソッドを Ruby が教える引数のまま持ち、シグネチャが知っていればスーパークラスと mixin も持ちます。
名前が解決できるように、それを中に持つクラスとモジュールにも同じことをします。
`Resque.enqueue` や `rescue SQLite3::Exception` のように、コードが名前で直接使うものにも同じことをします。
sigfactory は、検査するファイルが使う定数のうち、sigfactory が読むものでは定義されていないものを集め、それぞれが書いた場所で何を指すかを、Ruby が探すのと同じやり方で起動したアプリに聞きます。
`sigfactory untyped` は、それぞれを元の gem の名前と一緒に出します。
`Net::HTTP` のように RBS がシグネチャを持つ標準ライブラリのクラスには骨組みを書かず、`sigfactory untyped` が Steepfile に `library "net-http"` を足すように言います。
検査するファイルが、まだアプリに聞いていない定数を使い始めると、たとえばテストが新しい gem を使い始めると、sigfactory はアプリを読み直します。
sigfactory がこれを読むのは RBS collection が入ってからです。
入る前は、どのクラスにシグネチャがあるかが分からないからです。

**オートローダーが読まないテストなどのコード。**
Steepfile が検査し、オートローダーが読まない Ruby ファイル、たとえばテストにも、ソースから読んだ骨組みが付きます。
`autoload_lib(ignore: %w[ext])` の `lib/ext` のように、オートロードするディレクトリの中でオートローダーが無視するファイルも同じです。
sigfactory はそれを実行のたびに Prism で読み、facts には残しません。
そのため、テストを変えてもアプリを読み直す必要はありません。
テストを型検査するには、check の行に `test` を足します。

```ruby
# Steepfile
target :app do
  signature "sig"
  check "app", "test"
end
```

`sigfactory init` は `check "app", "lib"` と書き、`test` を足すかどうかはアプリに任せます。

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
アプリのコードが `ActiveSupport::TestCase` を開き直すか継承するときは、sigfactory が `sig/sigfactory/active_support/test_case.rbs` にそのことを書きます。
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
これらは `sigfactory baseline` が預かるので、検査では新しく出たものだけを出します。

**アプリが宣言したものが勝ちます。**
アプリ自身の RBS ファイルは、`sig/` の下で `sig/sigfactory/` の外にある `.rbs` ファイルです。
rbs-inline が `sig/generated/` に書くファイルもここに入ります。
sigfactory は、それらが宣言するもの、つまりメソッド、属性、エイリアス、定数、スーパークラスを書きません。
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
$ bundle exec sigfactory rbs
removed sig/sigfactory/payments/card_charge.rbs
```

rbs-inline は、有効にしたファイルのメソッドをすべて宣言し、型の書いていないものは untyped にします。
そのため、sigfactory のそのクラスの骨組みには書くことが残らなくなりました。
手で書いた RBS ファイルなら、一つのメソッドだけを宣言できます。
`test/fixture/shop/sig/shipping_quote.rbs` は `ShippingQuote#price` を宣言していて、上の骨組みはそのメソッドを書かずに残りを書いています。
アプリのファイルがすべてを宣言したクラスには、sigfactory はファイルを書きません。
Steep は Steepfile が挙げるものしか読まないので、`signature "sig"` と書きます。

sigfactory はクラスやモジュールごとに、名前に対応するパスにファイルを一つ書きます。
`Payments::CardCharge` は `sig/sigfactory/payments/card_charge.rbs` になり、モデルの骨組みはモデルのファイルに入ります。
こうすると、一つのクラスの変更は一つのファイルの変更になり、無くなったクラスのファイルはいっしょに消えます。

**ブロックの中で定義したメソッド。**
Steep はブロックの中で定義したメソッドを、ブロックを囲むクラスのメソッドとして数えます。
けれども Ruby は、そのブロックを動かすクラスやモジュールにメソッドを定義します。
sigfactory は、ブロックが始まる行の行末にコメントを足して、検査器にそれがどれかを伝えます。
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
Steep には sigfactory が渡すテキストを読ませます。
scarp はファイルを読むので、アプリのファイルへのリンクと書き換えたファイルを置いた一時フォルダで動かします。

**コントローラのマクロのラムダ。**
Rails は `rate_limit` の `by:` と `with:`、`protect_from_forgery`、`content_security_policy`、`allow_browser` の `if:` と `unless:` のラムダ、`allow_browser` の `block:` のラムダ、`etag` のブロックを、リクエストを受けたコントローラの上で動かします。
しかし Rails のシグネチャはどれも untyped で受けるので、ラムダの self はクラスのままです。
sigfactory はコントローラごとに `rate_limit`、`protect_from_forgery`、`content_security_policy`、`allow_browser`、`etag` を書き、そのラムダとブロックの self をそのコントローラにします。
これで `with: -> { redirect_to root_path }` はコントローラの上で検査されます。
代わりに Symbol を渡す形は別のオーバーロードにします。
`ApplicationController` の Concern のように、一つのコントローラだけが include する Concern は、`included` のブロックとメソッドをそのコントローラの上で動かします。
これでそこに書いたラムダからも、コントローラと Concern の private メソッドを呼べます。

**belongs_to のデフォルト値**
Rails は `belongs_to :account, default: -> { board.account }` のラムダを、レコードを self として実行します。
sigfactory はモデルの `belongs_to` にその関連専用のオーバーロードを追加し、`default:` のラムダ内の self にモデルのインスタンス型を指定します。
これにより、`board` はレコードに対するメソッド呼び出しとして検査されます。

**private な定数。**
`private_constant` で private にした定数は、ふつうの定数として書きます。
RBS には private な定数がないからです。
Ruby は起動したアプリに private な定数を一覧で見せないので、sigfactory は定数を定義するファイルから読みます。
これでそのクラスの中のコードは定数を使えますが、Ruby が拒む外からの読み出しも Steep は通します。

**Steep が追えないもの。**
骨組みが正確に書いた Ruby でも、Steep が別の読み方をするために診断が出るものがあります。
Steep は、スコープのブロックの中や、`class_methods do ... end` や関連のブロックの中の一行の `def` のように、sigfactory が印を付けないブロックの中で定義したメソッドを、ブロックを囲むクラスのメソッドとして数えます。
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

表の一行が Rails の機能の一つの系統で、sigfactory がそれに書くものと、untyped のまま残るものを示します。
正確とは、Steep がまちがった呼び出しを拒み、正しい呼び出しを受け入れることです。

| 機能 | sigfactory が書くもの | 正確か untyped か |
|---|---|---|
| カラム | カラムごとの読み出し、書き込み、`x?`、変更追跡のメソッド | 正確。JSON やシリアライズしたカラムと、sigfactory の知らない型は、`config/sigfactory.rb` が宣言するまで untyped |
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
| `delegate_missing_to` | 一つのモデルへの関連なら、そのモデルの public なメソッドのうち、レコード自身が答えないもの | 戻り値は untyped。ほかの行き先には何も宣言せず、`sigfactory untyped` が並べます |
| リレーションやプロキシでの、モデルのクラスメソッド | アプリのファイルがモデルに与える public なクラスメソッドと、`has_secure_password` の `find_by_password_reset_token` のように Rails がそのモデルだけに定義するもの | untyped |
| テーブルのないモデル | クエリのメソッド | untyped。`sigfactory untyped` が並べます |
| ルートのヘルパー(含めるクラスがすべて持つモジュールでも) | Rails が取り込むところ、`Rails.application.routes.url_helpers` そのもの、結合テストとシステムテストでの `_path` と `_url` のヘルパー。エンジンのコントローラも含め、Rails が取り込むところの `main_app` と、それが答える同じヘルパー。`_url` のヘルパーのあるところの `polymorphic_url` と `polymorphic_path`、その `edit_` と `new_` の形 | 戻り値は `String`、引数は untyped |
| `ActionController::Base` など、アプリが継承する Rails のクラスに gem が混ぜたモジュール | そのクラスへの include や extend と、シグネチャが無ければモジュールの骨組み | モジュールのメソッドは untyped |
| `config.app_version = ...` のような `Rails.application.config` の設定 | Rails のシグネチャが宣言していなければ、`Rails::Application::Configuration` にそれぞれの読み書きのメソッド | untyped |
| メーラー | クラスメソッドとしての各アクションと、`with` のあとの各アクション | 戻り値は配送と `Mail::Message` をあわせた型、引数は untyped |
| `CurrentAttributes` | public なインスタンスメソッドを、クラスメソッドとして | untyped |
| アプリのほかのクラスとモジュール | 骨組み(スーパークラス、混ぜ込むモジュール、定数、引数付きの各メソッド) | 形は正確で、型はすべて untyped |
| `record[:name]` と `read_attribute` | Rails の RBS にあるもののほかは何も書きません | untyped。独自の `select` で読んだレコードは、スキーマにない名前にも答えるからです |
| Steepfile が検査し、オートローダーが読まないコード(テストなど) | ソースから読んだ骨組みと、テストを self とする `test`、`setup`、`teardown` のブロック | ソースで決まるところは形が正確で、型はすべて untyped |
| イニシャライザと、Steepfile が検査しない、アプリが自分で require するファイル | 何も書きません | 読みません |
