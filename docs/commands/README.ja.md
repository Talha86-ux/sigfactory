# コマンドリファレンス

[sigfactory](../../README.ja.md)

どのコマンドもアプリのルートディレクトリで実行します。

## `sigfactory init`

未設定のアプリで初回の型検査までを一度に準備します。
各ステップでは不足しているものだけを作成するため、2 回目の実行では何も書き込みません。
作成したファイルや既存のファイルは 1 件ずつ 1 行で表示します。
`bin/rails` がないディレクトリでは何も書き込みません。

1. **Steepfile の作成**
   `Steepfile` がなければ、`sig` を読み込み、`app` や `lib` のうちアプリに存在するディレクトリを検査するターゲットを 1 つ作成します。
   既存の `Steepfile` は変更しません。
   `sig/sigfactory` を読み込んでいない場合は、追加すべき行を表示します。
2. **RBS コレクションの確認**
   `rbs_collection.yaml` の作成やインストールは行わず、ネットワークにもアクセスしません。
   アプリに `rbs_collection.yaml` があるのに未インストールの場合は、`bundle exec rbs collection install` を案内して次のステップへ進みます。
3. **独自属性型の設定ファイル**
   `config/sigfactory.rb` がなければ、sigfactory が型を判別できない属性型ごとにコメントアウトされた `Sigfactory.attribute_type` 行を書き出します。
   必要な型を記入してコメントを外すと反映されます。
4. **facts と RBS の生成**
   `sigfactory rbs` と同様に facts と RBS を生成します。
   - 手順 1 で `Steepfile` を新規作成していた場合は、アプリに必要な標準ライブラリ（`library "net-http"` など）を `Steepfile` に追記し、その行を表示します。
     RBS コレクションがある場合は、RBS に型定義が同梱されていてコレクションには含まれず、アプリがクラスを参照しているライブラリ（`Net::HTTP` など）を追記します。
     コレクションがない場合は、起動したアプリから呼び出せる標準ライブラリをすべて追記するため、素の Steep でも sigfactory と同じライブラリを読み込めます（詳細は [`sigfactory rbs`](#sigfactory-rbs) を参照してください）。
   - 既存の `Steepfile` は変更しません。
     コレクションを使わないターゲットでは、素の Steep に必要な `library` 行を表示します。
     後からアプリが別の標準ライブラリを使うようになった場合も、再実行するとその行を表示します。
5. **ベースラインの作成**
   `.sigfactory/baseline.json` がなければ、`sigfactory baseline` と同様にベースラインを作成し、sigfactory が書き換えた診断と件数を表示します。
   すでにある場合は、`sigfactory check` と同じ結果を表示します。
   RBS コレクションが未インストールの場合や、`Steepfile` が `sig/sigfactory` を読み込んでいない場合は、ベースラインを作成せず理由を表示します。

最後に、コミットすべきファイルと次に使う 2 つのコマンドを案内します。
ベースラインを作成できなかった場合は終了コード 1、それ以外は 0 で終了します。

## `sigfactory facts [--json]`

アプリを起動してモデル情報を読み取り、`.sigfactory/facts.json` に書き出します。
`--json` を付けると標準出力にも JSON を出力します。
アプリが起動しない場合は、アプリ側のエラーと失敗した旨の 1 行を表示して終了コード 1 で終了します。

## `sigfactory rbs`

facts とアプリ自身の RBS ファイルから `sig/sigfactory/` を生成します。

### アプリを再起動する条件

アプリを再起動して facts を更新するのは、前回の生成以降に facts の入力ファイルが変更されたときだけです。
対象となるのは `db/schema.rb`（または `db/structure.sql`）、オートローダーが読み込む Ruby ファイル、`config/sigfactory.rb`、`config/application.rb`、`Gemfile.lock` です。

アプリ自身の RBS ファイル、`Steepfile`、`rbs_collection.lock.yaml` の変更では、アプリを起動せずに RBS だけを再生成します。
ただし、RBS ファイルに facts へまだ問い合わせていないクラス・メソッド・定数が新たに追加された場合は、実際のアプリに存在するか確認するためアプリを再起動します。
テストファイルなど、`Steepfile` の検査対象でありながらオートローダーが読み込まないファイルは実行のたびにソースコードから解析するため、変更してもアプリの再起動は不要です。

### 出力と管理範囲

`sig/sigfactory/` は sigfactory が管理します。
対応するクラスがなくなったファイルは自動的に削除され、変更がなければ 2 回目の実行では何も書き込みません。
アプリ自身の RBS ファイルに構文エラーがある場合は、ファイル名とパーサーのエラーを表示し、何も書き込まずに終了コード 1 で終了します。

### メソッドの本体から結果の型を書く

`config/sigfactory.rb` でオンにすると(`Sigfactory.types_from_bodies = true`)、`sigfactory rbs` は型定義を書いて検査対象のファイルを型検査し、アプリ自身のメソッドの本体とインスタンス変数に書く値に型検査器がつけた型と、private メソッドや `new` にすべての呼び出しが渡す値の型を書いて、もう一度検査します。
これを、型が変わらなくなるか 12 回になるまで繰り返します。
型をつけたメソッド・変数・引数の数と、繰り返した回数を 1 行で出力します。
型は `.sigfactory/results.json` に保存するので、何も変わっていなければ繰り返しません。
詳しくは[メソッドの本体から結果の型を書く](../signatures/README.ja.md#メソッドの本体から結果の型を書く)を見てください。

### ライブラリの型定義とキャッシュ

`sigfactory rbs` は `Steepfile` に記載されたライブラリの型定義を参照するため、`Steepfile` が必要です。

RBS コレクションを使わないターゲットでは、`Steepfile` に記載がなくても、起動したアプリから呼び出せる標準ライブラリの型定義（RBS 同梱のもの）を自動的に読み込みます。
対象は、`json` や `tmpdir` のようにアプリが読み込んだライブラリと、`bigdecimal` のように bundle に含まれる gem です。
ディスク上の `Steepfile` は変更せず、`sigfactory check` も同じライブラリを読み込みます。
これらのライブラリを宣言済みとしてアプリに問い合わせるため、コレクションがないアプリの初回実行時はアプリを 2 回起動します。
コレクションを使うターゲットでは、`rbs_collection.lock.yaml` が標準ライブラリを指定します。

ライブラリの RBS から読み取った宣言情報は `.sigfactory/cache/` にキャッシュされます。
キャッシュのキーには各 RBS ファイルのパスと内容を使うため、`rbs_collection.lock.yaml` の更新などでファイルが変わったときだけ再解析します。
パスにはマシン固有の場所が含まれるため、このディレクトリには専用の `.gitignore` を配置します。

## `sigfactory check [--json] [--frozen] [--no-baseline] [PATH ...]`

facts と RBS を最新の状態に更新してから、`Steepfile` を使って同一プロセス内で型検査を実行します。
エラーと警告を `path:line:column: [severity] message` 形式で出力し、最後に件数を標準エラー出力に表示します。
診断が 0 件なら終了コード 0、1 件以上なら 1 で終了します。
`PATH` を指定すると、そのファイルだけを検査します。

### ベースラインの扱い

`.sigfactory/baseline.json` がある場合、ベースラインに含まれる診断を非表示にし、非表示にした件数を併記します（例: `3 diagnostics (84 in the baseline)`）。

- sigfactory が書き換えた診断は、ベースラインに含まれず常に表示されます。
  ただし、レコードを保存する前の読み取り（kind は `unsaved_read`）はベースラインに入ります。
- 同じ診断がベースラインの件数より多く発生した場合は、ファイル内で後ろに出現した分から表示します。
- ベースラインにある診断が発生しなくなった、または件数が減った場合は、その件数と `run sigfactory baseline` を標準エラー出力に案内します（終了コードは失敗にしません）。
- `PATH` を指定した場合は、指定されたファイルの分だけをベースラインと比較します。

### 追加の検査項目

- **untyped なレシーバへの呼び出し（`Sigfactory::UntypedCall`）**
  ベースラインがある場合、Steep がレシーバを `untyped` と判定した呼び出しも警告として出力します（``path:line:column: [warning] Steep cannot check the call to `METHOD`: its receiver is untyped``）。
  こうした呼び出しはメソッド名も引数も Steep に検査されません。
  ベースラインにはファイルごと・メソッドごとの件数が記録されるため、新しいコードで未検査の呼び出しが気づかれずに増えるのを防げます。
  逆に型が付いて件数が減ると、ベースラインが古いことが分かります。
  集計対象は `steep stats` と同じく Steep が検査できないすべての呼び出しです（クエリ呼び出しだけに絞って理由を確認したい場合は `sigfactory unchecked` を使います）。
- **Steep が検査できなかったコード（`Sigfactory::NotChecked`、kind は `not_checked`）**
  `Steepfile` の設定にかかわらず常にエラーとして報告され、ベースラインには入りません。
  Steep はこれらを hint として扱うか出力しないため、実際には検査されていないのに問題なしと見えるのを防ぐためです。
  構文エラーのあるファイル、誤った `@type` 注釈などで Steep が途中で検査を止めたファイル、Steep が内部エラーを起こしたノードが該当します。
- **アプリ自身の RBS の誤り（`Sigfactory::FalseSignature`）**
  アプリ自身の RBS ファイルの宣言が起動したアプリの実態と食い違っている場合、RBS の該当箇所にエラーを出力します。
  検査内容の詳細は [アプリ自身の RBS の誤り](../diagnostics/README.ja.md#アプリ自身の-rbs-の誤り) を参照してください。
  kind を持たないため、書き換え対象外の診断と同様にベースラインに記録でき、RBS を修正するとベースラインが古いと分かります。
  RBS ファイルのパスを指定すると、そのファイルの分だけを出力します。

### check が置いている前提

行が書き込まれる前に Rails が実行しないモデルのメソッドは、保存済みのレコードのコードとして検査します（[保存済みレコードの前提](../rules/README.ja.md#保存済みレコードの前提) を参照）。
ただし、アプリがそのメソッドを `new` したレコードで呼ばないことは確かめられません。
そこで `check` は、この前提で通した読み取りの数を、件数のあとに標準エラー出力へ表示します。
例: `sigfactory: took 36 reads as reads of a saved record; sigfactory assumed lists them`

- この行は終了コードを変えません。
  これらの読み取りはベースラインにも入りません。
- そのために型検査をもう 1 回実行します。
  2 回目は、こうしたメソッドをすべて書き込みの前に実行されるコードとして読みます。
- `--json` のときは、この行も 2 回目の検査もありません。

### オプション

- `--no-baseline`
  すべての診断を表示します。
  ただし、`untyped` なレシーバへの呼び出しは導入直後のアプリに何百件もあるため除外します。
- `--json`
  テキスト出力と同じ診断を 1 件ずつ JSON オブジェクトで出力します。
  `path`、`line`、`column`、`severity`、`id`、`message` を含み、sigfactory が書き換えた診断には `model`、`kind`（`missing_column`、`missing_association`、`wrong_type`、`unsaved_read` のいずれか）、`name`、`suggestion` も付きます。
  Steep が検査できなかったコードは `kind` が `"not_checked"` になります。
- `--frozen`
  CI 向けのオプションで、アプリを起動しません。
  コミット済みの `.sigfactory/facts.json` と `sig/sigfactory/` を読み込み、どちらかが古い場合はファイル名（変更された入力ファイル名を含む）を表示して終了コード 2 で終了します。
  アプリ自身の RBS ファイルにコミット済み facts へ問い合わせていないクラス・メソッド・定数がある場合も、該当箇所を表示して終了コード 2 で終了します（例: `sigfactory: sig/order.rbs:3 names Order#total, which .sigfactory/facts.json does not answer; run sigfactory rbs`）。
  さらに、ベースラインにすでに解消された診断が残っている場合も終了コード 2 で終了するため、ベースラインが減る方向にしか進まないことを保証できます。
  `.sigfactory/facts.json`、`sig/sigfactory/`、`.sigfactory/baseline.json` の 3 つをコミットして使います。

## `sigfactory baseline`

型検査を実行し、`.sigfactory/baseline.json` を書き出します。
書き換え対象外の診断、レコードを保存する前の読み取り、`untyped` な呼び出しを、パス・ID・メッセージ・出現回数で記録します。
行番号は記録しないため、診断箇所より上を編集してもベースラインから外れません。

ベースラインに入らない診断（sigfactory が書き換えたそのほかの診断）と件数は、次回の `sigfactory check` と同様に表示されます。
変更がなければ 2 回目の実行では何も書き込みません。
旧バージョンの sigfactory が書いたベースライン（`untyped` 呼び出しを含まない形式 1）は読み込めないため、`sigfactory baseline` を再実行してください。
`Steepfile` が `sig/sigfactory` を読み込んでいない場合は、何も書き込まず終了コード 2 で終了します。

## `sigfactory unchecked [--json] [PATH ...]`

sigfactory が検査できなかったクエリ呼び出しと、その理由を確実に言える範囲で一覧表示します。

`Steepfile` の検査対象ファイルから、Active Record 固有のクエリメソッド（`where`、`find_by`、`pluck`、`order`、`includes` など、`lib/sigfactory/registry.rb` で一般的な Ruby のメソッド名とされていないもの）を引数 1 つ以上で呼び出している箇所を調べます。

- Steep 上でレシーバがモデル、リレーション、関連プロキシの型になっていれば検査済みとみなします。
- レシーバが `untyped` の場合は、`path:line:column: METHOD is not checked: RECEIVER is untyped` の形式で出力します。
  構文と Steep の情報から特定できる場合は、レシーバの正体（型宣言のないインスタンス変数、型のないメソッドやスケルトンしかないメソッドの引数、ローカル変数、メソッドの戻り値）も続けて表示します。
- その他の型のレシーバへの呼び出しはモデルへのクエリではないため出力しません。
- `untyped` なレシーバに対するメソッドチェーンは、起点まで遡って表示します。

標準エラー出力に検査できた件数（例: `checked 10 of 12 query calls`）を出力し、終了コード 0 で終了します。
`--json` を付けると 1 呼び出しにつき 1 オブジェクトを出力し、`path`、`line`、`column`、`method`、`receiver`、`kind`、`name`、`owner` に加えて、該当する場合は後述の `calls` と `models` を含みます。

### 候補モデルの提示

チェーンの起点が引数・ローカル変数・インスタンス変数の場合、その変数に対して直接呼ばれているメソッドをすべて持つモデルも併せて提示します。
引数とローカル変数はそのメソッド内、インスタンス変数は同じファイル内の同クラスのインスタンスメソッド内（テストでは `test`、`setup`、`teardown` ブロックも含む）の呼び出しを対象にします。

モデルが持つメソッドとして扱うのは、facts に記録されている属性・エイリアス・関連（Rails が生成するメソッドを含む）、enum の `x?`/`x!`、アクセサ、およびモデル・スーパークラス・include されたモジュールが定義するか Rails が生成する public インスタンスメソッドです。
サンプルアプリでは次のように出力されます。

```
test/support/receipt_printer.rb:6:64: where is not checked: customer.orders is untyped; customer is a parameter of ReceiptPrinter#heading, and sigfactory's skeleton leaves it untyped; Customer is the only model that answers email and orders
test/support/receipt_printer.rb:8:38: where is not checked: order.line_items is untyped; order is a parameter of ReceiptPrinter#lines, and sigfactory's skeleton leaves it untyped; LineItem and Order answer line_items and total
```

`LineItem` が `total` を持つのは、`delegate_missing_to` で注文（`Order`）に委譲しているためです。
一致するモデルが 0 件または 4 件以上の場合、変数に 2 回以上代入されている場合（引数の再代入を含む）、レコードにはない `order` のようなクエリメソッドを呼んでいる場合（クラスまたはリレーションを保持しているため）は候補を提示しません。
また、`save` のように Active Record がすべてのモデルに提供するメソッドは各モデルの facts に含まれないため、それが呼ばれている場合も候補は出しません。
ポリモーフィック関連への `delegate_missing_to` や独自の `method_missing` で委譲先を特定できないモデルも、facts に記録されたメソッドだけを対象にします。

これはモデルに関する参考情報であり、型推論ではありません。
実際には同じメソッドを持つ別のオブジェクトが渡される可能性もあるため、sigfactory はここから RBS を自動生成しません。
呼び出しを検査対象にするには、`sig/` 配下のアプリ自身の RBS ファイルに `def heading: (Customer customer) -> String` のように型を宣言してください。
`--json` ではメソッド名が `calls`、候補モデルが `models` に入ります。

## `sigfactory untyped [--json]`

sigfactory が `untyped` のまま残した箇所、その理由、アプリ側でできる対処をクラス・モジュールごとに一覧表示します。
`--json` を付けると 1 項目につき 1 オブジェクトを出力し、`owner`、`subject`、`reason`、`fix` を含みます。

## `sigfactory assumed [--json] [PATH ...]`

`check` が前提を置いて通した箇所を一覧表示します。
確かめられないまま通したものの一覧で、エラーではありません。

いま対象になる前提は 1 つです。
行が書き込まれる前に Rails が実行しないモデルのメソッドは、保存済みのレコードのコードとして検査するため、その中では `NOT NULL` カラムを `nil` にならないものとして読みます（[保存済みレコードの前提](../rules/README.ja.md#保存済みレコードの前提) を参照）。
しかし、どのメソッドも `new` したレコードで呼ぶことができます。
`assumed` は、そのときに `nil` になる読み取りを 1 件ずつ表示します。

```
app/models/story.rb:88:11: Story#score can be nil if gone? runs before the record is saved. nil has no method <.
```

- 型検査を 2 回実行します。
  1 回目は `check` と同じ読み方で、2 回目は対象のメソッドをすべて書き込みの前に実行されるコードとして読みます。
  2 回目だけに出る診断のうち、対象のメソッドの中にあるものを表示します。
- カラムや関連を読んだ値への呼び出しがエラーになる場合は、上のようにモデルの言葉で表示します。
  その値を引数に渡した場合などは、Steep の出力のまま表示します。
- 対象になるメソッドは、`check` が書き込みの前のコードとして読めるものと同じです。
  モデル自身のクラス本体に書かれた `def` のうち、中身が次の行から始まるものです。
  concern や親クラスのコードと、`def name = ...` の形の定義は一覧に入りません。
- `PATH` を指定すると、そのファイルの分だけを表示します。

標準エラー出力に件数（例: `36 reads taken as reads of a saved record`）を表示し、終了コード 0 で終了します。
`--json` を付けると 1 件につき 1 オブジェクトを出力します。
フィールドは `check` の診断と同じで、モデルの言葉で表示するものの kind は `unsaved_read` です。

モデルのメソッドを保存前のレコードで呼ぶコードを書く前や、検査がこの前提にどれだけ頼っているかを知りたいときに確認してください。
安全にするには、その箇所で `nil` かどうかを確かめます。

## `sigfactory templates DIR` と `sigfactory checked DIR`

型検査器がアプリのファイルの代わりに読む本文を `DIR` に書き出します。
メソッドをリネームする道具が、型検査器がファイルをそのまま読まない所で、呼び出しがどのメソッドに届くかを知るためのものです。
`DIR` の中のパスは、アプリのルートからのパスでファイルを指します。

- `templates.json`: `{"version": 1, "templates": [...], "forwards": {...}, "noted": [...]}`。
  各テンプレートには `path` と `handler` があり、ハンドラが作った Ruby のファイル `compiled`（`<path>.rb`）か、描画なしでは Ruby にならなかった理由 `reason` のどちらかがあります。
  `forwards` は、`helper_method` によってビューのクラスが持ち主の代わりに宣言するメソッドから、それに答える持ち主のメソッドへの対応です。
- コンパイルしたテンプレートごとに Ruby のファイルが 1 つあります。
  N 行目はテンプレートの N 行目です。
  1 行目では、テンプレート自身の 1 行目の前でビューのクラスとメソッドを開きます。
  最後の行のあとに、閉じる行が 1 行つきます。
- `noted` は、型検査器が注釈をつけて読むアプリの Ruby ファイルの一覧です。
  `path` はファイル、`text` は `DIR` の中の注釈つきの本文（`noted/<path>`）、`original` は sigfactory が読んだときのファイルの SHA-256、`digest` は本文の SHA-256 です。
  注釈は行の終わりのコメント（`@type self`、`@implements`、`@type var`、`@type ivar`）なので、本文はファイルの行と列とコードをそのまま保ちます。
  ファイルそのものに型検査器をかける道具は注釈を読まないので、注釈があって初めて解ける呼び出しが見えません。
  本文は、ファイルの SHA-256 が `original` のままのあいだだけ使ってください。
- `calls.json`: `{"version": 1, "files": [...]}`。
  `check` と同じシグネチャで、型検査器がコンパイルしたファイルと注釈つきの本文に見つけた呼び出しです。
  各呼び出しには場所と種類があり、型のついた呼び出しには届いた宣言があります。
  Steepfile が検査しないファイルの status は `unread` です。

`check` と同じように毎回アプリを読み直し、フォルダをまるごと書き直します。
リネームの道具は、ファイルを書き換えたあとにもう一度これを実行し、前後の呼び出しを比べます。
このコマンドが書いたもの以外のファイルがあるフォルダと、アプリのルートには書きません。
`templates` は `check_templates` が on でも off でもコンパイルしたテンプレートを書きます。
`checked` は、`check` と同じように、on のときだけ書きます。


