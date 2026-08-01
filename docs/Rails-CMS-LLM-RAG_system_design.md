# システム要件定義書

**プロジェクト名**: LLM-RAG連携 ブログCMS  
**バージョン**: 1.3.0  
**作成日**: 2026-05-14  
**更新日**: 2026-05-14  
**ステータス**: 確定版（第1次）

---

## 1. プロジェクト概要

### 1.1 目的

Ruby on Rails をベースに、LLM（大規模言語モデル）および RAG（Retrieval-Augmented Generation）を連携させたブログ向け CMS を構築する。編集者が記事を効率よく執筆できる環境を提供しつつ、社内の非公開資料を参照した高品質なコンテンツ生成を支援することを目的とする。

### 1.2 LLM・RAG基盤

| 項目              | 内容                                              |
| --------------- | ----------------------------------------------- |
| LLM/RAG フレームワーク | **Dify** (セルフホスト)                               |
| 連携方法            | Dify API（REST）                                  |
| 使用モデル（優先）       | OpenAI: `gpt-4o` / Anthropic: `claude-sonnet-4` |
| モデル切り替え         | Dify 管理画面から変更可能。API キーは `.env` で管理              |
| 埋め込みモデル（RAG）    | `text-embedding-3-small`（OpenAI）を想定             |

### 1.3 対象ユーザー

| ロール | 説明                          |
| --- | --------------------------- |
| 管理者 | ユーザー管理・システム設定（Active Admin） |
| 編集者 | 記事の作成・編集・公開                 |
| 読者  | 公開記事の閲覧・検索（登録不要）            |

---

## 2. システム構成

### 2.1 全体アーキテクチャ

```
┌─────────────────────────────────────────────────────┐
│                    Docker 環境                        │
│                                                       │
│  ┌─────────────┐   ┌─────────────┐  ┌─────────────┐ │
│  │   Rails App  │   │  PostgreSQL │  │    Dify     │ │
│  │  (CMS + Web) │──▶│     DB      │  │  (LLM/RAG)  │ │
│  └──────┬──────┘   └─────────────┘  └──────▲──────┘ │
│         │  REST API                         │        │
│         └──────────────────────────────────┘        │
└─────────────────────────────────────────────────────┘
```

### 2.2 主要コンポーネント

| コンポーネント     | 技術                        | 役割                    |
| ----------- | ------------------------- | --------------------- |
| Web フレームワーク | Ruby on Rails 7.x         | CMS・公開サイト統合           |
| データベース      | PostgreSQL                | 記事・ユーザーデータ管理          |
| 全文検索        | pg_search（PostgreSQL FTS） | 記事検索（初期）              |
| 管理画面        | Active Admin              | ユーザー・マスタ管理            |
| LLM/RAG 基盤  | Dify（Docker コンテナ）         | 下書き生成・RAG処理           |
| リッチテキスト     | Action Text + カスタム拡張      | Markdown / Mermaid 対応 |
| 認証          | Devise                    | 編集者ログイン               |
| コンテナ管理      | Docker Compose            | 開発環境一括管理              |

### 2.3 Docker Compose 構成（開発環境）

```yaml
services:
  app:       # Rails アプリケーション
  db:        # PostgreSQL
  dify:      # Dify API サーバー
  dify_db:   # Dify 用 PostgreSQL
  dify_redis: # Dify 用 Redis
  dify_worker: # Dify Celery ワーカー
  dify_nginx: # Dify フロントエンド
```

---

## 3. 機能要件

### 3.1 CMS（編集者向け機能）

#### 3.1.1 記事管理

| 機能    | 詳細                        |
| ----- | ------------------------- |
| 記事一覧  | 自分の記事・全記事の一覧表示、ステータスフィルター |
| 記事作成  | タイトル・本文・タグ・カテゴリ・公開日時の設定   |
| 記事編集  | 投稿済み記事の修正・再公開             |
| 記事削除  | 論理削除（ゴミ箱機能）               |
| 公開制御  | 下書き / 公開 / 非公開 のステータス管理   |
| プレビュー | 公開前の表示確認                  |

#### 3.1.2 エディタ仕様

エディタは **TOAST UI Editor**（`@toast-ui/editor`）を採用する。カスタム実装を最小化し、ライブラリをそのまま導入して利用する。

| 記法       | 対応内容                                                                                |
| -------- | ----------------------------------------------------------------------------------- |
| HTML タグ  | WYSIWYG モードで HTML 直接入力・レンダリング                                                       |
| Markdown | CommonMark + GFM 準拠。TOAST UI Editor ネイティブ対応                                         |
| Mermaid  | コードブロック ` ```mermaid ` で描画。公式プラグイン `@toast-ui/editor-plugin-uml` + `mermaid.js` を利用 |

**TOAST UI Editor 採用理由**:

- Markdown / WYSIWYG の切り替えをノーカスタマイズで提供
- ライブプレビュー（サイドバイサイド）標準搭載
- Mermaid 対応プラグインが公式提供されており追加設定不要
- npm パッケージとして Rails の importmap または Sprockets に追加するだけで導入完了
- ツールバー・日本語 UI（i18n）も標準対応

**導入方法（Rails）**:

```
# package.json に追加
@toast-ui/editor: latest
@toast-ui/editor-plugin-uml: latest
mermaid: latest
```

#### 3.1.3 AI 下書き生成機能（LLM連携）

| 項目      | 詳細                                   |
| ------- | ------------------------------------ |
| 入力      | キーワード、テーマ（必須）、文体（必須）、参照資料（任意）        |
| 文体プリセット | くだけた口調 / ビジネス向け / テック解説 / （カスタム追加可能） |
| 参照資料    | サーバー内の非公開資料ファイル一覧から選択（複数可）           |
| 出力      | 本文エリアへの下書きテキスト挿入                     |
| UI      | 記事編集画面内のサイドパネルまたはモーダルダイアログ           |

**処理フロー**:

```
編集者
  │
  ├─[キーワード・テーマ・文体・参照資料を入力]
  │
  ▼
Rails Controller
  │
  ├─[Dify API リクエスト構築]
  │   - プロンプト組み立て（文体指示 + キーワード）
  │   - 参照資料の Knowledge ID を指定
  │
  ▼
Dify API（/v1/chat-messages または /v1/completion-messages）
  │
  ├─[RAG: 指定 Knowledge から関連チャンク取得]
  ├─[LLM: 文体 + コンテキストで下書き生成]
  │
  ▼
Rails Controller
  │
  └─[生成テキストをレスポンスで返却 → エディタへ挿入]
```

#### 3.1.4 参照資料管理（RAG ナレッジ）

| 機能   | 詳細                                     |
| ---- | -------------------------------------- |
| 資料登録 | 管理者が Dify の Knowledge ベースへファイルをアップロード  |
| 資料一覧 | Rails 管理画面上で登録済み資料の一覧・削除               |
| 資料選択 | 下書き生成時に編集者がプルダウンで資料を複数選択               |
| 対応形式 | PDF, TXT, Markdown, Word（Dify 対応形式に依存） |
| 公開設定 | 全資料は非公開（読者からはアクセス不可）                   |

### 3.2 公開サイト（読者向け機能）

| 機能          | 詳細                                      |
| ----------- | --------------------------------------- |
| 記事一覧        | 公開記事の一覧表示（ページネーション）                     |
| 記事詳細        | HTML / Markdown / Mermaid レンダリング済みの記事表示 |
| カテゴリ・タグ絞り込み | カテゴリ・タグによるフィルター                         |
| 全文検索        | キーワード検索（PostgreSQL FTS / `pg_search`）   |
| ユーザー登録      | **不要**（読者登録なし）                          |

### 3.3 管理画面（Active Admin）

| 機能     | 詳細                         |
| ------ | -------------------------- |
| ユーザー管理 | 編集者アカウントの作成・編集・削除・権限設定     |
| カテゴリ管理 | カテゴリの CRUD                 |
| タグ管理   | タグの CRUD                   |
| 参照資料管理 | Dify Knowledge へのファイル登録・削除 |
| 記事管理   | 全編集者の記事の確認・強制非公開           |

---

## 4. 非機能要件

### 4.1 パフォーマンス

| 項目      | 要件                                 |
| ------- | ---------------------------------- |
| 公開サイト応答 | 通常リクエストで 1 秒以内（記事数 数百程度）           |
| 検索      | PostgreSQL FTS で十分なスケール（初期想定：数百記事） |
| AI生成    | Dify API 応答待ちは非同期またはローディング表示で対応    |

### 4.2 スケーラビリティ

- 初期は単一 Docker ホストで稼働できる構成とする。
- 将来の大規模化（記事数万件・マルチテナント等）は別途再構築を前提とする。
- DB スキーマ・API インターフェースは拡張を妨げない設計とする。
- 検索は初期 `pg_search`、大規模化時に Elasticsearch 等への移行を想定しておく。

### 4.3 セキュリティ

| 項目          | 対策                                      |
| ----------- | --------------------------------------- |
| 認証          | Devise による編集者ログイン（公開サイト側は不要）            |
| 認可          | ロールベース（管理者 / 編集者）、Pundit 等を検討           |
| Dify API キー | Rails の credentials / 環境変数で管理、コードに直書き禁止 |
| 非公開資料       | Rails アプリから Dify Knowledge 経由でのみアクセス可能  |
| CSRF 保護     | Rails デフォルトの CSRF トークン対応                |

### 4.4 開発・運用環境

| 環境     | 構成                                                  |
| ------ | --------------------------------------------------- |
| 開発     | Docker Compose（Rails + PostgreSQL + Dify 一式をローカル起動） |
| 本番     | Xserver VPS（メモリ 12GB プラン）、Ubuntu 24.04 LTS          |
| 本番デプロイ | Docker Compose + Nginx（リバースプロキシ）                    |
| SSL    | Let's Encrypt（Certbot）で HTTPS 化                     |
| CI/CD  | 初期は任意（GitHub Actions 等、後から追加可）                      |

**Xserver VPS 12GB プランとリソース配分（目安）**:

| コンテナ / プロセス           | メモリ目安          |
| --------------------- | -------------- |
| Rails アプリ（Puma）       | 〜512MB         |
| PostgreSQL（Rails用）    | 〜512MB         |
| Dify API サーバー         | 〜1GB           |
| Dify Worker（Celery）   | 〜512MB         |
| Dify PostgreSQL       | 〜512MB         |
| Dify Redis            | 〜256MB         |
| Dify Weaviate（ベクトルDB） | 〜1GB           |
| Dify Web（Nginx）       | 〜128MB         |
| OS・その他                | 〜1GB           |
| **合計（目安）**            | **〜5.5〜6.5GB** |

> 12GB プランはメモリに余裕があり、Weaviate（ベクトルDB）やDifyワーカーの同時稼働も安定して運用可能。  
> スワップ（2GB 追加推奨）を設定しておくことで突発的なメモリ逼迫に対応する。

**本番ディレクトリ構成（案）**:

```
/opt/
├── rails-app/          # Rails アプリ（Docker Compose）
│   ├── docker-compose.yml
│   └── .env
├── dify/               # Dify（Docker Compose）
│   ├── docker-compose.yml
│   ├── .env
│   └── volumes/        # DB・ストレージ永続化
└── nginx/              # リバースプロキシ（ホスト Nginx）
    └── sites-available/
        ├── cms.example.com
        └── dify.example.com（内部アクセスのみ推奨）
```

---

## 5. データモデル（概要）

```
users
  - id, email, encrypted_password, role, name, created_at, updated_at

articles
  - id, user_id (FK), title, body (text), status (draft/published/archived)
  - published_at, created_at, updated_at

categories
  - id, name, slug

article_categories (中間テーブル)
  - article_id, category_id

tags
  - id, name, slug

article_tags (中間テーブル)
  - article_id, tag_id

knowledge_documents (Difyナレッジ参照テーブル)
  - id, name, dify_knowledge_id, description, created_at
```

---

## 6. 外部連携仕様（Dify API）

### 6.1 使用エンドポイント

| エンドポイント                                       | 用途           |
| --------------------------------------------- | ------------ |
| `POST /v1/chat-messages`                      | 下書き生成（会話型）   |
| `POST /v1/datasets/{id}/documents`            | ナレッジへのファイル登録 |
| `GET /v1/datasets`                            | ナレッジ一覧取得     |
| `DELETE /v1/datasets/{id}/documents/{doc_id}` | ナレッジのファイル削除  |

### 6.2 プロンプト設計（下書き生成）

```
あなたはブログ記事の執筆アシスタントです。
以下の条件でブログ記事の下書きを日本語で作成してください。

【文体】: {style}  ※ くだけた口調 / ビジネス向け / テック解説 など
【テーマ・キーワード】: {keywords}
【参考にすること】: 添付のナレッジドキュメントの関連情報を積極的に活用すること

出力は記事本文のみとし、見出しや段落を含む構造化された Markdown 形式で返してください。
```

---

## 7. 技術スタック一覧

| カテゴリ          | 技術・ライブラリ                                                  |
| ------------- | --------------------------------------------------------- |
| 言語            | Ruby 3.3.x                                                |
| フレームワーク       | Ruby on Rails 7.2.x                                       |
| DB            | PostgreSQL 16.x                                           |
| 認証            | Devise                                                    |
| 認可            | Pundit（予定）                                                |
| 管理画面          | Active Admin                                              |
| 全文検索          | pg_search                                                 |
| エディタ          | TOAST UI Editor（`@toast-ui/editor`）                       |
| Mermaid プラグイン | `@toast-ui/editor-plugin-uml` + `mermaid.js`              |
| LLM/RAG       | Dify（セルフホスト Docker）                                       |
| 使用 LLM        | OpenAI `gpt-4o` / Anthropic `claude-sonnet-4`（Dify 設定で切替） |
| 埋め込みモデル       | OpenAI `text-embedding-3-small`                           |
| HTTP クライアント   | Faraday（Dify API 呼び出し）                                    |
| コンテナ          | Docker / Docker Compose                                   |
| フロントエンド JS    | Stimulus.js（Hotwire）                                      |
| CSS           | Tailwind CSS（予定）                                          |
| 本番サーバー        | Xserver VPS メモリ 12GB / Ubuntu 24.04 LTS                   |
| リバースプロキシ      | Nginx（ホスト） + Let's Encrypt（SSL）                           |

---

## 8. 開発フェーズ（ロードマップ）

> **前提**: 技術検証・PoC目的。1人開発・2週間で動くものを作り切る。  
> 細かいUI作り込み・エラーハンドリング・テスト・セキュリティ強化は対象外とし、  
> **「一通り動く」** ことを最優先とする。

### Week 1：土台 ＋ CMS基本機能

| 日程      | 作業内容                                         | 成果物                          |
| ------- | -------------------------------------------- | ---------------------------- |
| Day 1   | Docker Compose 構築（Rails + PostgreSQL + Dify） | `docker compose up` で全サービス起動 |
| Day 2   | Rails プロジェクト初期化・DB設計・マイグレーション                | モデル・テーブル作成完了                 |
| Day 3   | Devise 認証 ＋ Active Admin 導入・ユーザー管理           | ログイン・管理画面が動く                 |
| Day 4   | 記事 CRUD（一覧・作成・編集・削除・公開制御）                    | 記事の基本操作が動く                   |
| Day 5   | TOAST UI Editor 導入（Markdown / Mermaid 表示確認）  | エディタで記事が書ける                  |
| Day 6–7 | 公開サイト（記事一覧・詳細・pg_search 検索）                  | 読者向け画面が動く                    |

### Week 2：Dify LLM/RAG 連携 ＋ 結合確認

| 日程     | 作業内容                                       | 成果物                  |
| ------ | ------------------------------------------ | -------------------- |
| Day 8  | Dify セットアップ・LLM API キー設定・動作確認              | Dify 管理画面からLLM応答確認   |
| Day 9  | Dify ナレッジ作成・サンプル資料アップロード・RAG動作確認           | RAG検索が機能する           |
| Day 10 | Rails ↔ Dify API 連携実装（Faraday で下書き生成）      | Rails から下書き生成リクエスト送信 |
| Day 11 | 文体プリセット UI ＋ 参照資料選択 UI の実装                 | 編集画面から下書き生成が動く       |
| Day 12 | Active Admin で参照資料管理（Dify Knowledge 登録・削除） | 管理画面から資料を登録できる       |
| Day 13 | 結合動作確認・主要バグ修正                              | 一通りの操作フローが通る         |
| Day 14 | PoC デモ環境整備・動作記録・次フェーズへのメモ作成                | デモ可能な状態で完了           |

### PoC完了の定義

- [ ] 編集者がログインして記事を作成・公開できる
- [ ] TOAST UI Editor で Markdown / Mermaid が表示される
- [ ] キーワード・文体・参照資料を指定して下書きが生成される
- [ ] 公開サイトで記事一覧・詳細・検索が動く
- [ ] 管理画面でユーザーと参照資料を管理できる

---

## 9. 制約・前提条件

- Dify はセルフホストで Docker Compose 内に同梱する。
- Dify が要求する LLM の API キー（OpenAI / Anthropic）は別途用意する。
- 使用 LLM は OpenAI `gpt-4o` または Anthropic `claude-sonnet-4` を初期想定とし、Dify 管理画面から切り替え可能とする。
- 読者向け画面にはユーザー認証機能を設けない。
- 初期の記事数は数百件を想定し、PostgreSQL FTS で検索を実装する。
- エディタは TOAST UI Editor をそのまま導入し、カスタム改造は最小限にとどめる。
- 本番サーバーは Xserver VPS メモリ 12GB プラン（Ubuntu 24.04 LTS）を前提とする。
- Dify の内部管理画面（デフォルトポート 80）は外部に公開せず、ホスト Nginx でアクセス制御する。
- 将来の大規模化対応（Elasticsearch 移行・マイクロサービス化等）は Phase 1 の設計時に考慮するが、実装は行わない。

---

## 10. 用語集

| 用語              | 説明                                                               |
| --------------- | ---------------------------------------------------------------- |
| RAG             | Retrieval-Augmented Generation。外部ドキュメントを検索してLLMの回答精度を高める手法       |
| Dify            | オープンソースの LLM アプリ開発プラットフォーム。RAG・ワークフロー・APIを統合                     |
| Knowledge（ナレッジ） | Dify 上で管理する参照ドキュメントの集合体                                          |
| 下書き生成           | LLM がキーワード・テーマ・文体・RAGコンテキストをもとに生成する記事の初稿                         |
| 編集者             | CMS にログインして記事を投稿・管理するユーザー                                        |
| 管理者             | Active Admin から編集者や設定を管理するスーパーユーザー                               |
| TOAST UI Editor | NHN Cloud 製のオープンソース Markdown/WYSIWYG エディタ。Mermaid プラグインあり        |
| Weaviate        | Dify が内部で使用するベクトルデータベース。RAG の埋め込み検索に使用                           |
| Xserver VPS     | エックスサーバー提供の VPS サービス。本番環境として 12GB プランを採用                         |
| GFM             | GitHub Flavored Markdown。CommonMark を拡張した仕様で TOAST UI Editor が準拠 |
