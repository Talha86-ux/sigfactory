# 生成される型定義と Rails の機能別対応

[sigfactory](../../README.ja.md)

## アプリ自身のクラス

### 基本のスケルトン

sigfactory は、アプリのオートローダーがアプリのルート配下から読み込むすべてのクラスとモジュールに対して、RBS のスケルトンを生成します。
スケルトンには、スーパークラス、`include`・`prepend`・`extend` で組み込むモジュール、定数、アプリ内のファイルで定義されたメソッドが含まれます。
メソッドの可視性と引数は Ruby から取得したとおりに出力します。
引数と戻り値はすべて `untyped`、`initialize` の戻り値は `void` となり、どのメソッドも省略可能なブロックを受け取ります。
引数の数が合わない呼び出し、受け取らないキーワード引数、存在しないメソッドの呼び出しはエラーになりますが、それ以外はエラーになりません。

Action Cable のチャネルでは、コネクションの識別子（`identified_by :current_user` の `current_user` など）も `untyped` として宣言します。
Action Cable はクライアントが購読した時点で初めてチャネルにそれらのメソッドを定義するためです。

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

ここでいうアプリ自身のコードとは、オートローダーがアプリのルート配下（`vendor/` や gem のインストール先を除く）から読み込むファイルです。
オートロードされるファイルはすべて facts の入力になります。
テスト、イニシャライザ、手動で `require` するファイルはオートロードされないため、起動したアプリからは取得されません。

### `Data`・`Struct` とジェネリックなスーパークラス

- `Data` クラスには、各メンバーのリーダーと、`initialize` が許す位置引数・キーワード引数両方の `new` と `[]` を生成します。
- `Struct` クラスには、各メンバーのライターと、`keyword_init` の設定に応じた `new` も生成します。
- `KeyError` のように RBS でジェネリックとして定義されているスーパークラスには、型引数にすべて `untyped` を渡します。
- モジュールを `prepend` しているクラスには、RBS でも `prepend` を出力します。

### モジュール、Concern、ライブラリへのミックスイン

- **共通スーパークラスの self 型**
  複数のクラスから `include` されるモジュールには、それらのクラスに共通する最も近いスーパークラスを self 型として設定します。
  `ActiveSupport::Concern` を `extend` するモジュールでは、`included` ブロック（`prepend` される場合は `prepended` ブロックも）がそのクラスを self として検査されます。
- **モデルの Concern**
  1 つのモデルだけから `include` されるモジュールには、self 型に `<Model>::_Record` も加わります。
  このインターフェースにはカラムや関連などのレコードメソッドに加え、モデルや他のモジュールが定義し sigfactory が `untyped` として出力する public メソッドも含まれるため、Concern 内から呼び出せます。
  そういうモジュールがないモデルは、レコードメソッドをモデル自身に宣言し、`_Record` を持ちません。
  呼び出しがクラスの宣言に届くので、リファクタリングの道具がたどれます。
  そういうモジュールがあるモデルでも、`_Record` に残すのはモジュールの本文が呼べるものだけで、ほかはモデル自身に宣言します。
  `included` ブロックではモデル自身が self になるため、そこで定義したスコープからクエリメソッドを呼べます。
  モジュールの他のメソッドでもモデルが self になるため、モデルの private メソッドも呼び出せます。
  複数のモデルだけから `include` されるモジュールでは、すべてのモデルで定義が一致するレコードメソッド（共通の関連など）を `<Module>::_Shared` にまとめて self 型に加え、`self.class` でもクラスメソッドを呼べるようにします。
- **interface の後ろに立つクラス**
  interface は構造的な型なので、interface を通る呼び出しをたどる道具(名前の変更など)は、そのメソッドを持つどのオブジェクトもレシーバーになりうると考えるしかありません。
  `<Module>::_Shared` を持つモジュールは、それを `include` したモデルのどれかの上で動きます。
  起動したアプリが、そのモデルだけがモジュールを組み込んでいると答えたときは、`sigfactory check` がモジュールの各 def の self をそれらのユニオンとして読みます(def の行の末尾に `# @type self: ::Coupon | ::Customer` を足すので、行はずれません)。
  そこでの呼び出しは、各モデル自身のメソッドに届きます。
  シグネチャだけでアプリのコードを読む道具にはこの書き足しが見えないので、interface にもモデルを `%a{implemented_by: ::Coupon, ::Customer}` という注釈で書き出します。
  行を保存する前のレコードの型 `<Model>::_Unsaved` には自分のクラスがないので、後ろに立つクラスを同じ注釈 `%a{implemented_by: ::Order}` で書き出します。
  どちらでも、レシーバーはどれも、書き出したクラスかそのサブクラスのオブジェクトです。
  一覧は正確なときだけ書き、ライブラリのクラスにもモジュールが組み込まれているときは、どちらも書きません。
  どちらも、保存済みのレコードやモデル自身のコードの検査は変えません。
- **ライブラリクラスへのミックスイン**
  `ActiveSupport.on_load(:active_record) { include M }` や `ActiveStorage::Attachment.include M`、`prepend` のように、アプリがライブラリの 1 つのクラスに組み込むモジュールでは、メソッドと `included` ブロックが組み込み先のクラスを self として検査されます。
  `ActiveRecord::Base.singleton_class.prepend M` のように 1 つのクラスを `extend` するモジュールでは、メソッドがそのクラス自身を self とします。
  イニシャライザが Active Storage のコントローラ群に `include` するモジュールのように、ソースのみに存在し複数のライブラリクラスに組み込まれるモジュールには、共通する最も近いスーパークラスを self 型にします。
- **ライブラリクラスへのメソッド追加**
  `ActiveSupport.on_load(:active_storage_blob) { def accessible_to?(user) ... }` のようにアプリのファイルがライブラリクラスに定義したメソッドは、既存の型定義がなければ `untyped` として宣言します。
  同様に、`ActiveSupport::CurrentAttributes` の `set` のようにライブラリ自身が定義する public メソッドも、そのクラスや組み込まれたモジュール・インターフェース・祖先に型定義がなければ `untyped` として宣言します（C 実装のメソッド、標準ライブラリのメソッド、`new` は RBS に任せます）。
  追加されたメソッド数は `sigfactory untyped` でクラスごとに確認できます。
- **名前空間**
  ディレクトリのみで構成される名前空間はモジュールとして扱います。
  アプリが `lib/active_search/` のように gem の名前空間を開いている場合、その名前空間は gem のメソッドを保持し、配下の gem のクラスやモジュールはアプリのファイルがメソッドを定義していない限り外部ライブラリとして読み取ります。

### ビューヘルパー

Rails がビューに組み込むヘルパーモジュールには、`ActionView::Base` とルートヘルパーを self 型に設定します。
さらに、そのモジュールを組み込むすべてのビューで利用できる他のアプリ内ヘルパーの public メソッド、型定義のない gem のヘルパー（`turbo_frame_tag` など）、`helper_method` のメソッドを `<Helper>::_View` インターフェースとして self 型に含めるため、ヘルパー同士を呼び出せます。
対象となるビューはアプリ自身のコントローラとメーラーに限られます（Rails は gem のコントローラにもアプリのヘルパーを組み込みますが、gem のテンプレートはそれらを呼び出さないためです）。

### 型定義のない gem のクラスとモジュール

アプリのコードが、読み込み済みのどの RBS にも宣言されていないクラスやモジュール（RBS コレクションにない gem など）を継承・`include`・`extend` している場合、sigfactory は起動したアプリからそのスケルトンも生成します。
メソッドは Ruby から取得した引数のまま出力し、スーパークラスやミックスインも分かる範囲で反映します。

名前解決に必要な外側の名前空間や、`Resque.enqueue`・`rescue SQLite3::Exception` のようにコード中で直接参照されている定数についても同様に生成します。
sigfactory は検査対象ファイル内で未解決の定数を収集し、それぞれの記述位置での解決先を起動したアプリに問い合わせます。
対象となったクラスやモジュールは、元の gem 名とともに `sigfactory untyped` で確認できます。

`Net::HTTP` のように RBS に型定義が同梱されている標準ライブラリのクラスにはスケルトンを生成せず、`sigfactory untyped` で `Steepfile` に `library "net-http"` を追加するよう案内します。
検査対象ファイルが新しい定数を参照し始めた場合は、自動的にアプリを再起動して facts を更新します。
なお、この機能は RBS コレクションがインストール済みの場合にのみ動作します（未インストール状態ではどのクラスに型定義があるか判別できないためです）。

### 確かめた型を持つライブラリのメソッド

読み込み済みの RBS に宣言がないことのあるライブラリのメソッドについて、sigfactory はいくつかの型を、確かめたときのメソッドの本体とともに同梱しています。
いまは `ActionController::StrongParameters#params` が `() -> ::ActionController::Parameters`、コントローラの `flash` が `() -> ::ActionDispatch::Flash::FlashHash`、`session` が `() -> (::ActionDispatch::Request::Session | ::Rack::Session::Abstract::SessionHash)`、`ActionController::Metal#request` が `() -> ::ActionDispatch::Request`、`ActionController::Metal#response` が `() -> ::ActionDispatch::Response`、`ActiveModel::Validations#errors` が `() -> ::ActiveModel::Errors` です。
セッションはリクエストの `Session` か、コントローラのテストの `ActionController::TestSession` で、後者は `SessionHash` のサブクラスです。
`ActionDispatch::TestProcess` と `ActionView::Helpers::ControllerHelper` の `flash` と `session` も同じ型です。テストではこの 2 つがコントローラより先にその名前を答えるためです。
起動したアプリは、そのメソッドのどの本体を持っているか、そしてクラスがその名前をその本体で答えるかを報告します。
両方が成り立つときだけ、スケルトンにその型を書きます。
そうでなければメソッドは `untyped` のままで、`sigfactory untyped` が何が違うかを示します。
本体が違うなら sigfactory を更新し、アプリや gem のモジュールが先にその名前を答えるならアプリ自身の RBS ファイルでメソッドを宣言してください。
RBS コレクションがそのメソッドを宣言しているアプリでは、コレクションの型をそのまま使います。

`request` と `response` は `@_request` と `@_response` を読む Ruby 自身のアクセサで、Action Pack がリクエストを振り分けるときにそこへ書きます。
型はそこに書かれたものの型なので、起動したアプリがそのメソッドをいまもそのアクセサだと答え、アプリの検査するコードのどのファイルもその変数に書かないとき(`=`、`||=`、名前をリテラルで渡す `instance_variable_set`)だけ、型を書きます。
渡されたものをそこへ書く Action Pack の公開メソッドを、どのファイルも呼ばないことも条件です。
`request` では `set_request!`、`request=`、`dispatch`、`response` では `set_response!`、`response=`、`dispatch` です(名前で、または名前をリテラルで渡す `send`、`public_send`、`__send__`、`method` で)。
コントローラとビューの `flash` と `session` はコントローラの request を読むので、書き込みや呼び出しで `request` が `untyped` になるところでは、これらも `untyped` になります。
`errors` は値を `@errors` にとっておくので、検査するコードのファイルが同じやり方で `@errors` に書くところでは `untyped` になります。
ただし、クラスの本体か def の中で self に書く値が、その変数を読むライブラリのクラスやモジュールのオブジェクトに届かないときは、どの変数でも数えません。
届かないのは、そのクラスとその下のどのクラスも、検査するコードで Object か、そこへ続くアプリのクラスのほかにスーパークラスを書かず、読む側へ続かないアプリのモジュールのほかは混ぜず、起動したアプリもそう答えるときです。
そのオブジェクトはライブラリのメソッドを答えないからです。
振り分けの前は `nil` を返すので、この型はコントローラがリクエストの中で request を読むことを前提にしています。
`sigfactory assumed` は、アプリが受け取るそういう型ごとに、その前提の文を出します。

メールボックスでは、`inbound_email` が `() -> ::ActionMailbox::InboundEmail`、`mail` が `() -> ::Mail::Message` です。
`inbound_email` は、メールボックスが `new` で受け取って持つ `@inbound_email` を読む Ruby 自身のアクセサです。
`mail` はそれに `mail` を呼ぶ `delegate` の行で、ソースを `Mail.new` で一度だけ解析します。
そのため、アプリの検査するコードのファイルが `@inbound_email` に書くときは、どちらも `untyped` になります。
別のクラスで同じ名前の変数に書き込む `show` を呼んでも、メールボックスの型は残ります。
`sigfactory assumed` は、Action Mailbox が振り分ける inbound email でメールボックスを作ること、アプリが inbound email の `@mail` に書かないことを前提として出します。

メーラーでは、`message` が `() -> ::Mail::Message`、`mail` が `(?untyped headers) ?{ (untyped) -> untyped } -> ::Mail::Message` です。
`message` は `@_message` を読む Ruby 自身のアクセサで、メーラーは `initialize` で作った `Mail.new` をそこに持ちます。
`mail` はそのメッセージを埋めて返します。
アプリの検査するコードのファイルが `@_message` に書くか、`process` か `message=` という名前のメソッドを呼ぶときは、どちらも `untyped` になります。
Action Mailer の `process` は、`mail` を呼ばなかったアクションのあとで `NullMail` をそこに書くからです。
`sigfactory assumed` は、アプリが `mail` と `message` をメーラーのアクションの中で読むことを前提として出します。
`deliver_now` と `deliver_later` は `untyped` のままです。
`rescue_from` のハンドラー、止められたコールバック、設定された配信のジョブが、それぞれの返す値を決めるからです。

`Rails.application` は `() -> ::Shop::Application` です。
これは起動したアプリが答える、アプリ自身の `Rails::Application` のサブクラスです。
Railties はそのインスタンスを `@application` に持ちます。
そのため、アプリの検査するコードのファイルが `Rails.application =` を呼ぶときや、`Rails` かもしれないオブジェクトの `@application` に書くときは、`untyped` になります。
そのクラスと `Rails::Application` には、起動したアプリが答えるメソッドを持つ `untyped` のスケルトンを書きます。
`sigfactory assumed` は、起動時に入れたアプリケーションがそのクラスのインスタンスのままであることを前提として出します。

### メソッドの本体から結果の型を書く

これは既定ではオフです。
`config/sigfactory.rb` に 1 行書くとオンになります。

```ruby
Sigfactory.types_from_bodies = true
```

オンにすると、`sigfactory rbs` と `sigfactory check` はスケルトンを書いたあと、アプリ自身のメソッドの本体と、インスタンス変数に書く値に型検査器がどの型をつけたかを聞きます。
その型を書いて、もう一度聞きます。
これを、型が変わらなくなるまで繰り返します。
こうして書いた型は、アプリが読む型定義のもとで型検査器がコードを受け入れた型です。
12 回で止め、最後の 2 回で同じだった型だけを残し、そのことを 1 行で知らせます。

```rbs
# sig/sigfactory/shelf_tag.rbs
class ::ShelfTag
  @size: ::Integer
  def first: () ?{ (?) -> untyped } -> ::String
  def second: () ?{ (?) -> untyped } -> ::String
  def size: () ?{ (?) -> untyped } -> ::Integer
  def third: () ?{ (?) -> untyped } -> ::String
end
```

- メソッドに型がつくのは、本体の最後と各 `return` に型があり、そのどれも全体が `untyped` や `self`・`instance`・`class`・`top`・`void`・`bot` でないときだけです。型はそれらの和です。
- アプリが読む型定義が宣言しているメソッドは、その宣言のままです。`initialize`、ライター(`name=`)、オーバーロードのあるメソッド、アプリのファイルが 2 回定義するメソッド、ブロックの中で定義するメソッド、型定義が宣言するメソッドを上書きするメソッドも同じです。
- アプリ自身のクラスやモジュールで互いに上書きし合う同じ名前のメソッドは、全部に 1 つの型がつくか、どれにもつきません。型検査器は上書きしたメソッドを上書きされたメソッドに合わせて確かめないためです。
- インスタンス変数には、そのクラスが書く値の型の和がつきます。`initialize` が書くか、読むメソッドへのどの入り口でも先に書く場合を除いて `nil` も加わります。モジュールが書く変数、インスタンスメソッドの外で書く変数、同じ継承の並びの別のクラスも書く変数は `untyped` のままです。
- 値の中の呼び出しが、型のない引数で複数のオーバーロードから 1 つを選んだ場合、その値は `untyped` です。型検査器はその引数が合う最初のオーバーロードを選ぶので、`value` に型がないと `Array(value)` は `Array(nil)` の空のタプルになってしまいます。
- 値が最後に取りうる値の 1 つが `untyped` なら、その値は `untyped` です。型検査器は `if x then y end` の `y` が `untyped` だと、`nil` とまとめて `nil` にしてしまいます。
- `nil?` の結果のような述語の型は `bool` と書きます。
- 結果の型を呼び出し側からつけることはありません。

同じ繰り返しで、アプリ自身の private メソッドと各 `initialize` の引数にも、届くすべての呼び出しから型をつけます。

```rbs
class ::Tally
  def initialize: (::Integer base, ?::Integer step) ?{ (?) -> untyped } -> void
  private def scaled: (::Integer | nil value, ::Integer by) ?{ (?) -> untyped } -> ::Integer
end
```

- Ruby では private メソッドを呼べるのはそのクラスのインスタンスだけなので、呼び出しはすべて型検査器が読む呼び出しです。`Tally.new(3, 2)` は引数を `initialize` に渡します。自分の `initialize` を持たないサブクラスの `new` も同じです。
- 引数の型は、すべての呼び出しが渡す値の型の和です。`nil` が加わるのは、`nil` か `nil` になりうる値を渡す呼び出しがあるときだけです。型のついた引数は本体の型づけに使われるので、次の回でさらに型がつくことがあります。
- 型のない値を渡す呼び出しや、引数を省いて既定値に任せる呼び出しが 1 つでもあれば、その引数は `untyped` のままです。スプラット・キーワードのスプラット・`...` で渡す呼び出しがあるとき、型検査器が読んだ呼び出しが 1 つもないとき、型検査器の知らない道で届きうるときは、そのメソッドの引数はすべて `untyped` のままです。知らない道とは、検査するコードのどこかにある名前のシンボルや文字列(`before_save :pack`)、そのクラスの中で名前がリテラルでない `send` や `method`、そのインスタンスかもしれない値への `send`、型検査器が解決できなかった同じ名前の呼び出し、上か下にある同じ名前のメソッドです。ヘルパーモジュールのメソッドは、テンプレートを検査しないあいだは `untyped` のままです。
- `new` の呼び出しを型検査器が解決しないまま作られうるクラスの `initialize` は `untyped` のままです。どこかにある型のない値への `new`、そのクラスの `Class.new`、`allocate`、モジュールや `Data`・`Struct` のクラスの `initialize`、ライブラリのクラス(モデル、コントローラ、ジョブ、例外など)を継承するクラス、自分で `new` を定義するクラス、`super` で届きうるサブクラスの `initialize` がそうです。
- 残りの引数(`*rest`・`**rest`)、ブロック引数、public メソッドの引数は `untyped` のままです。

`untyped` のまま残ったメソッドと変数は、`sigfactory untyped` が理由とともに示します。
型は `.sigfactory/results.json` に、それが依存するもの(facts、アプリ自身の型定義ファイル、`Steepfile`、コレクションのロック、検査対象の各ファイル、sigfactory 自身のコード)から作ったキーとともに保存します。
どれも変わっていなければ型検査器には何も聞かず、`sigfactory check --frozen` はファイルがコードと合わないときに止まります。
facts と一緒にコミットしてください。
1 回の繰り返しは、検査対象の全ファイルの型検査 1 回で、scarp で検査するアプリでも Steep を使います。
scarp はまだ `@x ||= value` の書き込みの型も、型のない引数がどのオーバーロードを選んだかも返さないためです。
オープンソースの Rails アプリ 2 つでは、34 秒(3 回)と 171 秒(5 回)かかりました。

### テストなどオートローダーが読み込まないコード

テストファイルや `autoload_lib(ignore: %w[ext])` で除外されたファイルなど、`Steepfile` の検査対象でありながらオートローダーが読み込まない Ruby ファイルについても、実行のたびに Prism でソースコードを解析してスケルトンを生成します。
facts には保存しないため、テストを編集してもアプリを再起動する必要はありません。
テストを型検査に含めるには、`Steepfile` の `check` に `test` を追加します。

```ruby
# Steepfile
target :app do
  signature "sig"
  check "app", "test"
end
```

`sigfactory init` は `check "app", "lib"` を生成し、`test` の追加はアプリの判断に任せています。

ソースコードからは、静的に確定できる情報のみを抽出します。

- スーパークラス、`include`・`extend` するモジュール（Ruby の定数探索と同様に内側から解決）、および定数
- `def`、`attr_reader`、`attr_writer`、`attr_accessor`、`alias`、`alias_method`、Active Support の `delegate`（周囲の可視性にかかわらず `private: true` がなければ public）で定義されたメソッドと、その可視性・引数
- `ActiveSupport.on_load`、`Rails.application.config.to_prepare`、`Rails.application.reloader.to_prepare`、`after_initialize` のブロック内で定義されたクラス・モジュール・定数（ブロックの外に書かれたものとして扱います。ブロック内のメソッドやマクロはフレームワークのクラス上で動くため読み取りません）
- リテラルのメンバーを持つ `Struct.new` と `Data.define`
- Action View のタグビルダーに対する `tag.lexxy_prompt` のような呼び出し（既存の型定義がなければ `untyped` メソッドとして出力します）

オートローダーも読み込むクラスは Ruby から取得した構造を維持し、ソースのみに定義されたメソッドや定数だけを追加します。
2 つのファイルで同じメソッドが異なる形で定義されている場合は、任意の引数を受け取る public メソッドとして扱います。
`define_method`、ブロックや条件分岐内の `def`、上記以外のブロック内のクラス、他のクラスやモジュール内に名前空間付きで書かれた `class Admin::Report`、`prepend` など、ソースだけでは確定できないものは出力しません。

Rails は `test`、`setup`、`teardown` のブロックをテストインスタンスを self として実行します。
Rails の RBS にはこれらのブロックの self 型がないため、そのままでは Steep がアサーションをクラスメソッド呼び出しとして誤認します。
アプリが `ActiveSupport::TestCase` を再オープンまたは継承している場合、sigfactory は `sig/sigfactory/active_support/test_case.rbs` に self 型付きで宣言します。

```rbs
class ::ActiveSupport::TestCase
  def self.test: (untyped name) ?{ () [self: instance] -> untyped } -> untyped
  def self.setup: (*untyped) ?{ () [self: instance] -> untyped } -> untyped
  def self.teardown: (*untyped) ?{ () [self: instance] -> untyped } -> untyped
  def regular: (?untyped name) ?{ (?) -> untyped } -> untyped
end
```

アプリ自身の RBS で宣言されているブロックメソッドはそちらを優先します。
サンプルアプリの `test/` は診断ゼロで通過し、テスト内のカラム名の打ち間違いも `app/` と同様に報告されます。

```
test/models/order_test.rb:16:29: [error] Order has no column staus. Did you mean status? (columns: id, customer_id, coupon_id, status, total, placed_at, note, created_at, updated_at)
```

RSpec はサンプルグループ(`describe`・`context` と、その `x`・`f` つきの形。`RSpec.` があってもなくても)のブロックを新しいクラスの上で動かし、その中の example・フック・`let` のブロックをそのクラスのインスタンスを self にして動かします。
オートローダーが読み込まないチェック対象のファイルでは、sigfactory はグループごとに 1 つのクラス `Sigfactory::Specs::<パス>L<行>` として読みます。
親は外側のグループで、いちばん外側では `RSpec::Core::ExampleGroup` です。
グループの中の `def` と、`let`・`let!`・`subject` の名前は、そのクラスの型なしのメソッドになるので、ヘルパー名の打ち間違いは書いた場所で報告されます。
sigfactory はグループの DSL をそのクラスの特異クラスに書き、`it`・`before`・`let` などのブロックの self をグループのインスタンスにします。
さらにグループのブロックを開く行に `# @implements` を足すので、Steep も scarp もそのブロックをクラスの本体として読みます。
ブロックを波かっこで書いたグループや `do` の後ろに同じ行で何かが続くグループ、`shared_examples` のブロック、ほかのブロックの中のグループは、これまでの self のままです。
チェック対象のファイルの一番外側の `RSpec.configure` ブロックで、`config.include FactoryBot::Syntax::Methods` のように `config.include` が定数だけを渡したモジュールは、一番外側の各グループに include されるので、どのグループもそのメソッドに答えます。
`config.include Helpers, type: :feature` のようにメタデータで選ぶモジュールは、一部のグループにしか届かないので include しません。
rspec-core は、アプリが別のフレームワークを選ばないかぎり、`RSpec::Matchers` と `RSpec::Mocks::ExampleMethods` もすべてのグループに混ぜます。
development での起動はふつうこれらを読み込みません。
そこで sigfactory は、`test/test_helper.rb`・`spec/spec_helper.rb`・`spec/rails_helper.rb` が文字列そのままで `require` するファイルと、そこから `test/` か `spec/` の下へ `require_relative` するファイルを、動かさずに読みます。
Reflect はほかの事実をすべて読んだあとで、そのうちアプリの bundle にある gem の lib のファイル(`rspec/rails` など)を require し、2 つのモジュールが答えるようになったら、アプリの外のクラスと同じように型なしで書きます。
アプリのファイルと Rails のファイルは require しません。`rails/test_help` は require するとテスト用データベースのスキーマを整えるからです。
facts の `test_libraries` には、ファイルごとに、それを書いたヘルパー、gem、require しなかった理由、require が例外を出したり終了したりしたときはその例外のクラスを残します。
一番外側の各グループはこれらのモジュールを include しますが、チェック対象のファイルが `config.expect_with` や `config.mock_with` に `:rspec` 以外を書いているときはしません。
チェック対象のコードが書く名前で、そのファイルを require してはじめて答えるクラスやモジュールも、同じように書きます。
たとえば `test/test_helper.rb` が `capybara/rails` を require して `ActionDispatch::IntegrationTest` に include する `Capybara::DSL` です。
Minitest のテストでも spec でも同じです。
`be_placed` のような、RSpec が `method_missing` で答える述語のマッチャーは、これまでどおり報告されます。

**テストで残りやすい診断**
読み込み済みの RBS に定義がないヘルパー（コレクションに型定義がないシステムテストの `visit` や `assert_text` など）の呼び出しは未定義メソッドのエラーになります。
`ActionDispatch::IntegrationTest` と `ActionDispatch::SystemTestCase` のサブクラスではルートヘルパーが利用できます。
スーパークラスの型定義がないテストクラスはスーパークラスなしで出力されるため、ブロック内の self がクラスのままになります。
これらは `sigfactory baseline` に記録しておくことで、新しく発生した問題だけを検出できます。

### アプリ自身の型定義が優先されます

アプリ自身の RBS ファイルとは、`sig/` 配下のうち `sig/sigfactory/` を除いた `.rbs` ファイル（`rbs-inline` が `sig/generated/` に出力するファイルを含む）を指します。
sigfactory は、これらで宣言されているメソッド、属性、エイリアス、定数、スーパークラスを出力から除外します（モデルについても同様です）。

```ruby
# app/services/payments/card_charge.rb
# rbs_inline: enabled

  #: () -> Money
  def amount = @order.total
```

`bundle exec rbs-inline --output=sig/generated app` のあとで `sigfactory rbs` を実行すると次のようになります。

```
$ bundle exec sigfactory rbs
removed sig/sigfactory/payments/card_charge.rbs
```

`rbs-inline` は有効化されたファイル内のすべてのメソッドを宣言するため、sigfactory のスケルトンに出力すべき内容がなくなり、ファイルが削除されます。
手書きの `.rbs` ファイルで 1 つのメソッドだけを宣言することもでき（例: `test/fixture/shop/sig/shipping_quote.rbs` の `ShippingQuote#price`）、その場合は宣言済みのメソッドだけを除いて残りのスケルトンを出力します。

sigfactory はクラス・モジュールごとに名前に対応するパスへ 1 ファイルずつ出力します（例: `Payments::CardCharge` は `sig/sigfactory/payments/card_charge.rbs`、モデルのスケルトンはモデルファイル内）。
そのため、1 クラスの変更は 1 ファイルの差分に収まり、削除されたクラスのファイルも自動で削除されます。

### ブロックの self 型、コントローラマクロ、`belongs_to` のデフォルト値

- **ブロック内で定義されたメソッド**
  Steep はブロック内の `def` を外側のクラスのメソッドとみなしますが、Ruby ではブロックのレシーバとなるクラスやモジュールに定義されます。
  sigfactory は検査器に渡すテキストのブロック開始行の末尾に `# @implements` や `# @type self` コメントを補います（アプリのファイル自体は書き換えず、行番号・列番号もずれません）。
  - `X = Data.define(...) do`、`Struct.new`、`Class.new`、`Module.new`: `# @implements ::X`
  - Concern の `class_methods do`: `# @implements ::Concern::ClassMethods` と、各 `def` 行に `# @type self: singleton(::Model)`（`module ClassMethods` 内の各 `def` にも同じ `@type self`）
  - `ActiveSupport.on_load(:active_storage_blob) do`: メソッド定義がある場合は `# @implements ::ActiveStorage::Blob`、ない場合は `# @type self: singleton(::ActiveStorage::Blob)`
  - `has_many :items do`: `# @implements ::Model::ItemsAssociationExtension` と、すべての関連が同じモデルを指す場合は各 `def` 行に `# @type self: ::Item::ActiveRecord_Associations_CollectionProxy & ::Model::ItemsAssociationExtension`
  - インスタンス上で実行されるコールバック（`before_action do`、`before_save do`、`rescue_from KeyError do`、`content_security_policy do |policy|` など）: `# @type self: ::Klass`（共有 Concern では `::ApplicationController & ::Concern`）
  - 対象の型定義がない場合、行末にすでにコメントがある場合、`class_methods` や関連拡張ブロック内の 1 行 `def` の場合は書き換えません。
    scarp を使う場合は、アプリのファイルへのリンクと書き換え後のファイルを置いた一時ディレクトリで実行します。
- **コントローラマクロのラムダ**
  `rate_limit`（`by:`、`with:`）、`protect_from_forgery`・`content_security_policy`・`allow_browser`（`if:`、`unless:`、`block:`）、`etag` のブロックやラムダがコントローラを self として検査されるよう、コントローラごとにオーバーロードを生成します（Symbol を渡す形式も別オーバーロードとして定義します）。
- **`belongs_to` のデフォルト値**
  `belongs_to :account, default: -> { board.account }` の `default:` ラムダがレコードを self として検査されるよう、その関連専用のオーバーロードを追加します。
- **private な定数**
  `private_constant` で非公開にされた定数は起動したアプリの一覧に現れないため、ソースコードから読み取り通常の定数として出力します（RBS に private 定数がないため、Steep 上ではクラス外からの参照も許可されます）。

### Steep が追えない記述

スケルトンで正確に構造を記述しても、Steep の仕様上、以下の記述では診断が出ることがあります。

- スコープのブロック内や、`class_methods`・関連ブロック内の 1 行 `def` など、sigfactory がコメントを補わないブロック内の `def`（外側のクラスのメソッドとみなされます）
- スコープ本体や `rescue_from ..., with: -> { ... }` のようにクラス本体に書いたラムダ（クラスが self になります）
- `new(*values)` や `new(**hash)` のように、必須引数へスプラット展開して渡す呼び出し

サンプルアプリではこのうち 3 件が出ます（最後の 2 行は `Order` のスコープブロックによるものです）。

```
app/models/concerns/labelled.rb:8:30: [error] Type `singleton(::ApplicationRecord)` does not have method `order`
app/models/concerns/labelled.rb:12:8: [warning] Method `::Labelled#label_prefix` is not declared in RBS
app/models/order.rb:21:8: [warning] Method `::Order#newest_first` is not declared in RBS
app/models/order.rb:21:23: [error] Type `::Order` does not have method `order`
```

## 機能別の処理内容

Rails の機能系統ごとに、sigfactory が生成する内容と、厳密に型が付くか `untyped` になるかをまとめた表です。
「正確」とは、誤った呼び出しを Steep がエラーにし、正しい呼び出しを受け入れることを意味します。

| 機能 | sigfactory が生成する内容 | 正確か untyped か |
|---|---|---|
| カラム | カラムごとのリーダー、ライター、`x?`、変更追跡メソッド | 正確。JSON・シリアライズカラムや未対応の型は `config/sigfactory.rb` で宣言するまで `untyped` |
| カラムのない属性（`attribute`） | 上記と同じメソッドと、`new`・`update`・`assign_attributes` のキーワード引数 | 正確。クエリ条件には含めない |
| `alias_attribute` | エイリアス名のメソッドと、各種クエリ条件・代入・カラムリテラルでのエイリアス | 正確 |
| クエリ条件（`where`、`find_by`、`exists?`、`rewhere`、`destroy_by`、`where.not`） | カラムおよびエイリアスごとの型付きキーワード引数 | 正確。生 SQL、ネストした条件、文字列キーは `untyped` |
| `first`、`last`、`take` | モデル、リレーション、コレクションプロキシ上のメソッド | 件数なしではレコードか nil、整数の件数ありではレコードの配列 |
| `find_signed` | モデル、リレーション、コレクションプロキシ上のメソッド | レコードか nil。署名付き ID は untyped のまま |
| カラム名指定（`order`、`pluck`、`pick`、`select`、`group`、`calculate`、`maximum`） | カラムおよびエイリアスごとのシンボル | 正確。文字列は検査しない |
| ライターを経由しない更新（`update_columns`、`update_column`、`increment!`、`toggle!`） | カラムごとのキーワード引数またはシンボル（`increment` と `toggle` は任意の属性を受け取る） | カラムは正確。未リリース版では Rails 8.1 以降の `update_column`・`update_columns` で `touch:`（`untyped`）にも対応 |
| `in_batches`（未リリース版） | モデル、リレーション、関連プロキシ上のメソッド | ブロックなしでは `BatchEnumerator` を返し、ブロックありではバッチごとにモデルのリレーションを渡す |
| `find_each`、`find_in_batches`（未リリース版） | モデル、リレーション、関連プロキシ上のメソッド | ブロックありではモデルのレコードを 1 件ずつ(`find_each`)、またはバッチごとにその配列(`find_in_batches`)を渡し、nil を返す。ブロックなしでは、ブロックが受け取るものの `Enumerator` を返す。アプリがどちらかを定義し直していれば `untyped` のまま |
| 関連 | リーダー、ライター、`build_x`、`create_x`、`x_ids` と、`includes`・`joins`・`where.missing`・`where.associated` のシンボル | 正確。ポリモーフィック関連は `untyped` |
| 関連拡張（`extend:` またはブロック） | プロキシと拡張モジュールの交差型を返すリーダー | リーダー上は正確。`where` などでチェーンしたリレーションでは拡張メソッドが引き継がれずエラーになる |
| enum | 述語メソッド、`!` メソッド、スコープ、カラム値としてのラベル | 正確 |
| スコープ | モデル・リレーション・プロキシ上のメソッドと、`_Scope_<name>` インターフェース経由のブロック内メソッド | 引数は `untyped`。スコープからチェーンしたリレーションではブロック内メソッドが引き継がれずエラーになる |
| Rails が生成するメソッド（`has_secure_password`、`has_secure_token`、`accepts_nested_attributes_for`、`delegated_type`、ストアアクセサ、添付、`thread_mattr_accessor` など） | Ruby から取得した引数を持つ各メソッド | 戻り値は `untyped` |
| `delegate_missing_to` | 単一モデルへの関連の場合、委譲先モデルの public メソッドのうちレコード自身が持たないもの | 戻り値は `untyped`。それ以外の委譲先は宣言せず、`sigfactory untyped` に表示 |
| リレーション・プロキシ上のモデルクラスメソッド | アプリのファイルが定義した public クラスメソッドと、`find_by_password_reset_token` など Rails がそのモデル専用に定義するメソッド | `untyped` |
| テーブルのないモデル | クエリメソッド | `untyped`（`sigfactory untyped` に表示） |
| ルートヘルパー | Rails が組み込む先、`Rails.application.routes.url_helpers`、結合・システムテストでの `_path`/`_url` ヘルパー、エンジンのコントローラを含む `main_app`、`polymorphic_url`/`polymorphic_path`（`edit_`・`new_` を含む） | 戻り値は `String`、引数は `untyped` |
| `ActionController::Base` などアプリが継承する Rails クラスに gem が組み込んだモジュール | 対象クラスへの `include`/`extend` と、型定義がない場合のモジュールスケルトン | モジュールのメソッドは `untyped` |
| `config.app_version = ...` などの `Rails.application.config` 設定 | Rails の RBS に宣言がない場合、`Rails::Application::Configuration` にリーダーとライターを追加 | `untyped` |
| メーラー | クラスメソッドおよび `with` 経由の各アクション | 戻り値は配送オブジェクトと `Mail::Message` の交差型、引数は `untyped` |
| `CurrentAttributes` | public インスタンスメソッドをクラスメソッドとして宣言 | `untyped` |
| アプリのその他のクラス・モジュール | スケルトン（スーパークラス、ミックスイン、定数、引数付きの各メソッド） | 構造は正確、型はすべて `untyped` |
| `record[:name]` と `read_attribute` | Rails の RBS に加えては生成しない | `untyped`（独自の `select` でスキーマ外の属性を取得できるため） |
| `Steepfile` の検査対象でオートローダーが読まないコード（テストなど） | ソースから生成したスケルトンと、テストを self とする `test`・`setup`・`teardown` ブロック | ソースで確定する範囲の構造は正確、型はすべて `untyped` |
| イニシャライザや `Steepfile` 対象外の手動 `require` ファイル | 生成しない | 読み取らない |
