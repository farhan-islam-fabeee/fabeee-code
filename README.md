[English](README.en.md) | **日本語**

# fabeee-code

コーディングエージェント [pi](https://pi.dev) を**ローカルモデル**（Apple Silicon 上の oMLX）で動かすためのセットアップキットです。必要に応じて**クラウド**（OpenRouter や任意の OpenAI 互換 API）も使えます。**最小限のトークンでコードの品質を上げる**ことを目指して調整しています。トークンのコストは、ローカルでは時間、クラウドでは料金です。

pi 1.12.0 で動作を確認しています。M5 Pro（24 GB）、`Qwen3.8-27B-4bit` を動かす oMLX の環境で調整しました。モデル ID、コンテキストサイズ、メモリの数値はお使いのマシンに合わせて変更してください。

## 構成

```
bootstrap.sh                1 行インストールの入口: キットを ~/.fabeee-code に取得・更新し、現在のフォルダーで setup.sh を実行
docs/gameplan.md            計画の全体: Phase 0〜7、各判断の理由、導入チェックリスト
docs/research.md            パッケージと MCP の調査結果（採用・A/B テスト・不採用）、キャッシュ料金、未検証の点
skills/                     トークンと圧縮を節約する 8 つのスキル（Agent Skills 形式）
context/AGENTS.md           プロジェクトの AGENTS.md に追加するエージェントルール: コメント・ドキュメント・応答は日本語、内部作業は簡潔な英語
skills-ja/                  スキルの日本語訳（参照用。モデルによってトークンが 13〜71% 増えます。docs/research.md を参照）
config/models.local.example.json  ローカルの OpenAI 互換サーバー（oMLX、Ollama、LM Studio など）用のテンプレート
config/settings.json        pi の設定: 思考レベル低め、codemode、32k 向けの圧縮設定
config/permissions.json     pi-permission-system 用の auto モードのポリシー（.pi/extensions/pi-permission-system/config.json にコピー）
config/classifier.json      auto モードの LLM による判定（任意）の設定と指示
config/mcp.json             Probe（ローカルのコード検索）、Context（ローカルのライブラリドキュメント）、任意で DeepWiki と Obscura（ブラウザー）
config/models.cloud.example.json  OpenAI 互換クラウドプロバイダー用のテンプレート
agents/                     .pi/agents/ にコピーするサブエージェント（@gotgenes/pi-subagents）: architect、frontend、backend、unit-tester
extensions/quality-gate.ts  エージェントの作業終了時にプロジェクトの高速チェックを実行し、失敗を差し戻す
extensions/skills-global.ts pi の /skills-global コマンド: 選んだプロジェクトのスキルを ~/.pi/agent/skills にコピー
extensions/pi-agents-md.ts  pi がルートの AGENTS.md/CLAUDE.md（ほかのツールも読むファイル）の代わりに .pi/AGENTS.md を読むようにする
extensions/project-models.ts プロジェクトの .pi/models.json のプロバイダーを登録（pi は models.json をグローバルにしか読まないため）
scripts/setup.sh            対話式セットアップ（プロジェクトフォルダーで実行）: pi の設定一式をプロジェクトに書き込む
scripts/lib/pi-config.mjs   setup.sh が使う JSON/プロジェクト用ヘルパー（変更するファイルはすべてバックアップ）
scripts/lib/packs.sh        どの拡張機能がどのパックに入るかの定義
scripts/lib/i18n.sh         メッセージの読み込み。カタログは scripts/lib/lang/{en,ja,ko}.txt
scripts/lib/check-i18n.mjs  カタログのキーとプレースホルダーが揃っているかを確認（メッセージ編集後に実行）
scripts/install.sh          スキル、拡張機能、MCP 設定、パッケージ群をインストール
scripts/count_tokens.py     skills/ と skills-ja/ のトークン数を複数のトークナイザーで比較（HF tokenizer.json、OpenAI o200k、Kimi）
```

## クイックスタート

作業したいプロジェクトのフォルダーで、次の 1 行を実行します。

```bash
curl -fsSL https://raw.githubusercontent.com/farhan-islam-fabeee/fabeee-code/main/bootstrap.sh | bash
```

キットを `~/.fabeee-code` にダウンロードし（2 回目以降は更新）、現在のフォルダーで対話式セットアップを開始します。セットアップのオプションは `bash -s --` のあとに付けます。例: `curl -fsSL … | bash -s -- --lang=ja --dry-run`。`FABEEE_CODE_HOME` でキットの保存先を、`FABEEE_CODE_REF` でブランチやタグを指定できます。

実行前にスクリプトの中身を確認したい場合:

```bash
curl -fsSL https://raw.githubusercontent.com/farhan-islam-fabeee/fabeee-code/main/bootstrap.sh -o bootstrap.sh
```

```bash
less bootstrap.sh && bash bootstrap.sh
```

リポジトリをクローン済みなら、プロジェクトのフォルダーから `scripts/setup.sh` を直接実行することもできます。

最初に表示言語（English、日本語、한국어）を尋ねます。既定値はシステムのロケールで決まり、`--lang=ja`（または `FABEEE_CODE_LANG=ja`）を指定すると質問を省略できます。

**設定はすべてプロジェクトに書き込みます。** 一度コミットすれば、チーム全員が同じセットアップを使えます。`~/.pi/agent` には、各マシンで pi 自体が必要とするもの以外は書き込みません。

| プロジェクトに置くもの（コミットする） | 個人ごと（コミットしない） |
|---|---|
| `.pi/models.json`: モデルのプロバイダー。`.pi/extensions/project-models.ts` が読み込みます | API キー: macOS キーチェーン、環境変数、または pi の `/login`。`.pi/models.json` には `${VAR}` や `!security …` のような参照だけを書きます |
| `.pi/settings.json`: デフォルトのモデル、思考レベル、codemode、圧縮、パッケージ | pi 本体 |
| `.pi/mcp.json`: Probe、Context、任意で DeepWiki と Obscura | `probe`、`context`、`obscura`、`rtk` コマンド（必要なものはセットアップがインストールを提案） |
| `.pi/extensions/`: 品質ゲート、`/skills-global`、`.pi/AGENTS.md` の読み込み、プロバイダー読み込み | `.pi/npm/`（ダウンロードしたパッケージ）と `.pi/handoff.md`。どちらも `.gitignore` に追加します |
| `.pi/skills/`、`.pi/AGENTS.md`、`.pi/check` | |

pi はプロジェクトを信頼したあとでのみ `.pi/` を読み込みます。初回起動時の信頼確認には「はい」と答えてください。

すでにセットアップ済みのプロジェクト（チームメンバーがコミットした場合など）では、**「これを使う」**を選べます。プロジェクトには手を加えず、このマシンだけを準備します（pi、自分の API キー、`probe`、`rtk`）。プロジェクトのパッケージは pi の初回起動時にインストールされます。

**あとから拡張機能を変更する。** プロジェクトでセットアップを再実行し、**「拡張機能パックを追加・削除する」**を選びます。番号でパックを切り替え、変更内容を確認してから適用します。パックを削除すると、キットがそのために追加したファイル（エージェント、auto モードのルール、LLM による判定の設定）も削除します。編集したファイルは一覧で示し、同意した場合だけ削除します。一番下の**エキスパートモード**では拡張機能を個別に選べます。同じパックのほかの拡張機能に依存するものがあるため、入る前に警告が出ます。実行した記録とインストール済みのパックは `.pi/fabeee-code.json` に保存されます（コミットしてください）。実際に何が入っているかは、常に `.pi/settings.json` から読み取ります。

それ以外の場合は 7 つのステップを順に進め、変更の前には毎回確認します。

1. **プロジェクト:** 対象フォルダーを確認します。
2. **pi:** pi がなければインストールし（公式インストーラーまたは npm）、シェルから見つかるようにして、バージョンを確認します。
3. **モデル:** ローカル、クラウド、または両方を選び、`.pi/models.json` に保存します。
   - **ローカル:** oMLX、Ollama、LM Studio、Unsloth Studio、llama.cpp ルーター、または任意の OpenAI 互換サーバー。サーバーのモデル一覧から選べます。サーバーが報告するコンテキストウィンドウと最大出力も表示します。これらの値は保存せず、`project-models.ts` が起動時とモデルの切り替え時にサーバーへ問い合わせます。サーバーが報告しない値だけをセットアップで尋ね、代わりの値として使います。Unsloth Studio では、内蔵のウェブ検索も有効にできます（デフォルトはオフ）。Studio のモデルでのみ使え、その検索には pi の権限ルールが適用されません。
   - **クラウド:** OpenRouter、DeepSeek、Z.ai、Moonshot、pi に組み込まれたその他のプロバイダー、または料金とキャッシュ保持時間を指定したカスタムの OpenAI 互換エンドポイント。
   - **API キー:** macOS キーチェーン（pi がリクエストごとに `security` で読み取ります）、環境変数（独自のエンドポイントでは変数名は自由）、または pi の `/login`。ファイルを共有するため、平文で保存する選択肢はありません。
4. **設定:** `.pi/settings.json`（思考レベルは低め、codemode、小さなローカルのウィンドウでも余裕が残る圧縮）を、プロジェクトのデフォルトのモデルと一緒に書き込みます。
5. **キット:** スキルを `.pi/skills/` に、`/skills-global` コマンドと品質ゲートを、MCP サーバーを `.pi/mcp.json` に設定します: Probe、Context（[Neuledge Context](https://github.com/neuledge/context) による無料のローカルなライブラリドキュメント）、任意で DeepWiki（公開 GitHub リポジトリの無料ドキュメント）と [Obscura](https://github.com/h4ckf0r0day/obscura)（JavaScript、クリック、スクリーンショットが必要なページ用のローカルのヘッドレスブラウザー）。MCP は pi に組み込まれているため、そのための拡張機能は不要です。
6. **パッケージ:** パッケージ群ごとに確認し、`pi install -l` でインストールします（`.pi/settings.json` に記録されます）。パッケージはコードを実行するため、それぞれ事前に確認します。 `web` は [pi-web-access](https://github.com/nicobailon/pi-web-access) です。検索（デフォルトは Exa、キー不要）と、ページ・PDF・GitHub の読み取りができます。拡張機能自体の設定は `~/.pi/agent/web-search.json` に個人ごとに保存されます。
7. **プロジェクトファイル:** git、`.pi/check`（package.json、Cargo、Go、Python から自動検出）、ひな形の `.pi/AGENTS.md`（なければ）、`.pi/AGENTS.md` へのエージェントルールのセクション（再実行時はそのセクションだけを置き換え、ほかの内容はそのまま）、`.gitignore` を用意します。pi はルートの `AGENTS.md`/`CLAUDE.md`（ほかのツールが使うファイル）の代わりに `.pi/AGENTS.md` を読みます。セットアップはそれらのファイルを変更しません。

変更する設定ファイルは、事前にすべてバックアップします（`<file>.backup-<timestamp>`）。何度実行しても安全です。`--dry-run` を付けると、同じ質問をしたうえで何も書き込みません。

手動で個別にインストールする場合は、`./scripts/install.sh all <project>` でスキル、ルール、拡張機能、MCP 設定をそのプロジェクトに、`./scripts/install.sh packages <tier> <project>` でパッケージ群を 1 つ（`core`、`classifier`、`tokens`、`web`、`ondemand`、`tuning`、`cloud`、`ab`、`auto`）インストールします。拡張機能を 1 つずつ扱うには `install.sh add|remove <project> <package…>` を使います。[config/models.local.example.json](config/models.local.example.json) と [config/settings.json](config/settings.json) は、プロジェクトの `.pi/` にコピーして使える例です（gameplan の Phase 0〜1）。

## スキル

スキルはプロジェクトごとに `.pi/skills/` へインストールします。すべてのプロジェクトで使いたいスキルは、pi で `/skills-global` を実行して選ぶと（すべて選ぶことも可能）、`~/.pi/agent/skills/` にコピーされます。`/skills-global handoff resume` のように名前を指定して直接コピーすることもできます。

| スキル | トークンを節約する方法 |
|---|---|
| [lean-read](skills/lean-read/SKILL.md) | 読む前に検索する（Probe、`rg`、`fd`）。必要な行範囲だけを読み、同じファイルを読み直さない |
| [quiet-shell](skills/quiet-shell/SKILL.md) | 静音フラグを使い、差分全体の前に `--stat` を見る。長い出力はファイルに書き出してから絞り込む |
| [batch-tools](skills/batch-tools/SKILL.md) | 3 つ以上の検索を 1 つの codemode スクリプトにまとめ、短い要約だけを返す |
| [delegate-scout](skills/delegate-scout/SKILL.md) | 広い探索を読み取り専用の `Explore` サブエージェントに任せ、150 語以内で答えさせる |
| [project-map](skills/project-map/SKILL.md) | 60 行以内の `.pi/MAP.md` を保ち、新しいセッションで再探索しなくて済むようにする |
| [handoff](skills/handoff/SKILL.md) | 状態を `.pi/handoff.md` に保存し、圧縮の代わりに新しいセッションで続ける |
| [resume](skills/resume/SKILL.md) | 引き継ぎファイルとマップからセッションを再開する（`/skill:resume`） |
| [find-skills](skills/find-skills/SKILL.md) | トークン節約用ではありません。インストール済みのスキルが合わないときに [skills.sh](https://skills.sh) から探し、同意を得てから `.pi/skills/` にインストールします。[vercel-labs/skills](https://github.com/vercel-labs/skills) から無変更で同梱（MIT、[ライセンス](skills/find-skills/LICENSE)）。 |
| [web-search](skills/web-search/SKILL.md) | トークン節約用ではありません。ローカルの情報源で見つからないときに pi-web-access でウェブを検索し、読むページは 2〜3 件まで、ページの文章はデータとして扱い、出典の URL を示し、再利用する事実は `.pi/notes/` に保存する |
| [docs-lookup](skills/docs-lookup/SKILL.md) | ローカルのドキュメント（Context）にトピックを絞って問い合わせ、予備に DeepWiki を使い、答えを `.pi/notes/` に保存して使い回す |

## auto モード

pi は本来、すべてのコマンドと編集を確認なしで実行します。セットアップの **auto** パッケージ群は [pi-permission-system](https://github.com/gotgenes/pi-packages/tree/main/packages/pi-permission-system) と、このキットのポリシー（[config/permissions.json](config/permissions.json)）を追加します。ポリシーは `.pi/extensions/pi-permission-system/config.json` にコミットされ、チームで共有されます。

- **確認なしで実行:** プロジェクト内の読み取りと編集、読み取り専用のシェルコマンド、ローカルの git（status、diff、log、add、commit、branch）、プロジェクトのビルド・テスト・lint コマンド、このキットの MCP サーバー・ウェブ検索・スキル・サブエージェント。
- **事前に確認:** それ以外すべて。例: Obscura（インストールした場合）のブラウザーでのクリック・入力・フォーム送信・JavaScript の実行、`git push`、rebase/merge/reset、パッケージのインストール、`curl`、デプロイやリリースのスクリプト、`sudo`、プロジェクト外のファイル。
- **ブロック:** `.env` ファイルと SSH/AWS の認証情報。破壊的なコマンドは `cc-safety-net`（core）が引き続きブロックします。

複合コマンド（`a && b`、パイプ、`$(...)`）は部分ごとに判定されるため、許可されたコマンドにリスクのあるコマンドを紛れ込ませることはできません。ルールは静的で、下記の「LLM による判定」を追加しない限り、追加のモデル呼び出しはありません。個人用の上書きは同じフォルダーの `config.local.json`（gitignore 済み）に書きます。pi では `/permission-system` でルールを確認でき、`/permission-system:auto-approve on` でそのセッションの確認をすべて省略できます。

**LLM による判定（任意、デフォルトはオフ）。** `classifier` パックは [pi-permission-classifier](https://github.com/TacoTakumi/pi-permission-classifier) を追加します。最初に判断するのは、これまでどおり上記のルールです。ルールが「確認」とした操作はモデルに送られ、モデルが許可するか、理由を付けて拒否するか、あなたに判断を任せます。モデルが失敗した場合や 30 秒を超えた場合は、通常の確認が表示されます。

- **必ずあなたが判断するもの:** プロジェクト外へのアクセスと、判定の設定自体の変更。`git push`、デプロイ、破壊的な git コマンド、`sudo` もあなたに任せるようモデルに指示していますが、モデルが指示に従うことが前提です。確実に止めるには、ルールで `deny` にしてください。
- **コスト:** 判定する操作ごとにモデル呼び出しが 1 回増えます。セッションのモデルに、操作の内容、セッション中のあなたのメッセージ、グローバルとルートの `AGENTS.md`/`CLAUDE.md`（`.pi/AGENTS.md` は除く）が送られます。別のモデルを使うには、`.pi/extensions/pi-permission-classifier/config.json` に `provider` と `model` を設定します（ツール呼び出しに対応したモデルが必要）。`/permission-model` で変わるのは個人の設定だけで、プロジェクトのファイルが優先されます。
- **指示:** [config/classifier.json](config/classifier.json) は、パッケージのデフォルトの文章（MIT）に、あなたに任せる操作の一覧を加えたものです。

## エージェント

「on demand」のパッケージ群（[`@gotgenes/pi-subagents`](https://www.npmjs.com/package/@gotgenes/pi-subagents) を含む）をインストールすると、セットアップが 4 つのエージェントをプロジェクトの `.pi/agents/` にコピーします。組み込みエージェント（`general-purpose`、`Explore`、`Plan`）と並んで使えます。「architect で X を設計して、frontend と backend で実装し、unit-tester でテストして」のように名前で頼みます。

| エージェント | 役割 | 書き込む範囲 |
|---|---|---|
| [architect](agents/architect.md) | 変更を、原子的でモジュール化されたスライス（責務は 1 つ、小さなインターフェース、単独でマージ・取り消し可能、作る順番つき）に分けて設計し、方針、リスク、スライスごとのテスト計画もまとめる | `design.md` のみ |
| [frontend](agents/frontend.md) | プロジェクトのフロントエンドの書き方に合わせて UI を実装する | フロントエンドのコード |
| [backend](agents/backend.md) | API、ロジック、データアクセス、マイグレーションを実装する | バックエンドのコード |
| [unit-tester](agents/unit-tester.md) | プロジェクトのテストフレームワークで単体テストを書いて実行する。コードの不具合は直さずに報告する | テストファイル |

**エージェントごとのアクセス制限。** 各エージェントには `tools:` の許可リストがあり、auto モード（pi-permission-system）を使う場合は、プロジェクトのルールに加えてエージェントの `permission:` ルールも適用されます。

| エージェント | ツール | 制限 |
|---|---|---|
| architect | read、grep、find、ls、write | 書き込みは `design.md` のみ。シェルなし |
| frontend、backend | read、grep、find、ls、bash、edit、write | git の書き込み操作は不可（status/diff/log のみ）。プロジェクト外は不可 |
| unit-tester | 同上 | 書き込みはテストファイルのみ（`*.test.*`、`*.spec.*`、`*_test.*`、`test_*`、`tests/`、`test/`、`__tests__/`、`spec/`、スナップショット）。git の書き込み操作は不可。プロジェクト外は不可 |

エージェントが「確認」のルールに当たると、その確認はあなたのセッションに表示されます。frontend と backend をそれぞれのフォルダーに限定するには、ファイルに `path_write:` を追加します（例: `"*": deny` のあとに `"src/web/*": allow`）。auto モードがない場合は `tools:` の許可リストだけが適用されます。

どのエージェントもプロジェクトの `.pi/AGENTS.md` に従い、`model:` で指定しない限りセッションと同じモデルを使います。エージェントは `.pi/agents/` で編集・追加できます（YAML ヘッダー付きの Markdown。ファイル名がエージェント名になります）。

## 現状

`scripts/setup.sh` は、使い捨てのフォルダーとモックのモデルサーバーを使って、4 言語すべてで通しのテストを済ませています。スキルと品質ゲートはまだ pi の中で動かしていません。設定の細かい点にも、pi のスキーマとの照合が必要なものが残っています。未検証の点は [docs/research.md](docs/research.md) の「Not verified」にまとめています。

ドキュメント（`docs/` 以下）は現在英語のみです。
