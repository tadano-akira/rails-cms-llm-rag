# Rails CMS LLM-RAG — CLAUDE.md

後から参加する開発者向けの引き継ぎドキュメントです。  
詳細は [docs/](docs/) 以下の各ガイドを参照してください。

---

## プロジェクト概要

Ruby on Rails + Dify（LLM/RAG）を使ったブログ向け CMS の PoC。  
編集者がキーワード・文体・参照資料を指定すると、RAG を活用した高品質な記事下書きを AI が生成する。

- **進捗**: Day 8/14 完了（2026-05-21 時点）
- **目標**: 1人開発・2週間で動くものを作り切る（本番デプロイまで）
- **詳細仕様**: [docs/Rails-CMS-LLM-RAG_system_design.md](docs/Rails-CMS-LLM-RAG_system_design.md)
- **進捗サマリー**: [docs/Rails-CMS-LLM-RAG_project_summary.md](docs/Rails-CMS-LLM-RAG_project_summary.md)

---

## 技術スタック

| 項目 | 内容 |
|---|---|
| 言語 | Ruby 3.3.x |
| フレームワーク | Rails 7.2.3.1 |
| DB | PostgreSQL 16（Rails用）/ PostgreSQL 15（Dify用） |
| 認証 | Devise |
| 管理画面 | Active Admin 3.5.1 |
| 全文検索 | pg_search |
| エディタ | TOAST UI Editor（CDN: uicdn.toast.com） |
| LLM/RAG | Dify 1.14.1（セルフホスト Docker） |
| LLM モデル | OpenAI gpt-4o（Dify 管理画面で切り替え可） |
| 埋め込みモデル | text-embedding-3-small（OpenAI） |
| HTTP クライアント | Faraday（Rails → Dify API 呼び出し） |
| フロントエンド JS | Stimulus.js（Hotwire） |
| コンテナ | Docker Compose |
| OS（開発） | Windows 11 / Git Bash |

---

## 環境の起動方法

```bash
# 1. Docker Desktop を起動（タスクバーのクジラが Running になるまで待つ）

# 2. Dify を先に起動（Rails より先でないと dify_net が存在しない）
cd dify/docker
docker compose up -d
cd ../..

# 3. Rails を起動
docker compose up -d
```

### アクセス URL

| URL | 内容 |
|---|---|
| http://localhost:3000 | 公開サイト |
| http://localhost:3000/users/sign_in | 編集者ログイン |
| http://localhost:3000/cms/articles | CMS 記事一覧 |
| http://localhost:3000/admin | Active Admin 管理画面 |
| http://localhost:3000/admin/knowledge_documents | ナレッジ管理 |
| http://localhost:81 | Dify 管理画面 |

### テストユーザー

| 項目 | 値 |
|---|---|
| メール | admin@example.com |
| パスワード | password123 |
| ロール | admin |

---

## 環境変数（`.env`）

`.env.example` をコピーして `.env` を作成し、以下を設定する。

```dotenv
POSTGRES_PASSWORD=cms_password_dev
POSTGRES_DB=rails_cms_development
DIFY_API_KEY=             # Dify アプリの API キー
DIFY_DATASET_API_KEY=     # Dify ナレッジの Service API キー
SECRET_KEY_BASE=
```

> **DIFY_DATASET_API_KEY の取得場所**:  
> Dify 管理画面 → 左メニュー「ナレッジ」一覧ページ → 右上「Service API」→「API Key」

---

## ディレクトリ構成（主要ファイルのみ）

```
rails-cms/
├── app/
│   ├── admin/
│   │   ├── articles.rb
│   │   ├── knowledge_documents.rb   # ナレッジ管理（upload_file / delete_document）
│   │   ├── users.rb
│   │   ├── tags.rb
│   │   └── categories.rb
│   ├── controllers/
│   │   ├── cms/articles_controller.rb    # 編集者向け CRUD + generate_draft
│   │   └── public/articles_controller.rb # 公開サイト
│   ├── models/
│   │   ├── article.rb
│   │   ├── user.rb
│   │   ├── tag.rb / category.rb
│   │   ├── article_tag.rb / article_category.rb
│   │   └── knowledge_document.rb    # Dify ナレッジへの参照テーブル
│   ├── services/
│   │   └── dify_service.rb          # Dify API クライアント
│   └── views/
│       ├── cms/articles/
│       │   └── _form.html.erb       # ナレッジ選択 UI + AI下書き生成ボタン
│       └── admin/knowledge_documents/
│           └── upload_file.html.erb
├── config/
│   ├── routes.rb
│   └── initializers/active_admin.rb
├── dify/docker/                     # Dify 一式（docker-compose.yml 含む）
├── docs/                            # 要件定義書・サマリー
└── docker-compose.yml               # Rails + DB（dify_net を外部ネットワークとして参照）
```

---

## 重要な実装上の注意点

### Turbo（Hotwire）と DOMContentLoaded

Rails 7 + Hotwire 環境では **`DOMContentLoaded` ではなく `turbo:load`** を使う。

```javascript
// ❌ 誤り — ページ遷移後に発火しない
document.addEventListener("DOMContentLoaded", function() { ... })

// ✅ 正しい
document.addEventListener("turbo:load", function() { ... })
```

対象ファイル: `_form.html.erb`, `show.html.erb`（CMS・公開両方）

### TOAST UI Editor の読み込み

importmap 経由では動作しない。CDN から直接 script タグで読み込む。

```erb
<link rel="stylesheet" href="https://uicdn.toast.com/editor/latest/toastui-editor.min.css">
<script src="https://uicdn.toast.com/editor/latest/toastui-editor-all.min.js"></script>
```

### Docker ネットワーク

- Rails: `rails-cms_default`
- Dify: `docker_default`
- Rails の `docker-compose.yml` に `dify_net` として `docker_default` を **外部ネットワーク** として追加済み
- Dify の API URL: `http://docker-nginx-1/v1`（コンテナ内からの名前解決）

### tailwindcss-rails は使用しない

sprockets との相性問題があるため除外済み。CSS は現状最小限のスタイルのみ。  
デザイン整備が必要な場合は Tailwind CDN を使う。

---

## DifyService の主要メソッド

`app/services/dify_service.rb` に実装済み。

| メソッド | 用途 |
|---|---|
| `generate_draft(keywords:, style:, dataset_ids:)` | キーワード・文体・ナレッジID を受け取り下書き生成 |
| `list_datasets` | Dify のナレッジ一覧取得 |
| `upload_document(dataset_id:, file:)` | ナレッジへのファイルアップロード（multipart/form-data） |
| `delete_document(dataset_id:, document_id:)` | ナレッジからのドキュメント削除 |

タイムアウト: `timeout: 120秒` / `open_timeout: 10秒`

---

## 下書き生成のリクエストフロー

```
編集者がフォームに入力（キーワード・文体・ナレッジ選択）
  ▼
_form.html.erb（fetch API で POST）
  ▼
Cms::ArticlesController#generate_draft
  ▼
DifyService.generate_draft（Faraday）
  ▼
Dify API（POST /v1/chat-messages）
  ├─ RAG: Weaviate でナレッジから関連チャンク取得
  └─ LLM: gpt-4o で下書き生成
  ▼
Rails → JSON でブラウザへ返却
  ▼
TOAST UI Editor に下書きを挿入（Stimulus）
```

---

## 現在の実装状況（Day 1〜8 完了）

| Day | 内容 | 状態 |
|---|---|---|
| Day 1 | Docker 環境構築（Rails + PostgreSQL + Dify） | ✅ |
| Day 2 | Rails 初期化・DB 設計・Devise・Active Admin | ✅ |
| Day 3 | 記事 CRUD・公開制御 | ✅ |
| Day 4 | TOAST UI Editor 導入 | ✅ |
| Day 5 | Active Admin 整備・Ransack 設定 | ✅ |
| Day 6 | Dify LLM 連携・下書き生成 UI・文体プリセット | ✅ |
| Day 7 | Dify RAG ナレッジ連携 | ✅ |
| Day 8 | Active Admin ナレッジ管理・複数ナレッジ選択 UI | ✅ |

---

## 残タスク（Day 9〜）

| Day | 内容 |
|---|---|
| Day 9 | 公開サイトのデザイン整備（Tailwind CDN）・CMS UI 改善・Mermaid 表示（余裕があれば） |
| Day 10 | Xserver VPS（メモリ 12GB / Ubuntu 24.04 LTS）へのデプロイ・Nginx + Let's Encrypt |

### 積み残し事項

| 項目 | 優先度 | 内容 |
|---|---|---|
| CSS/デザイン | 中 | Tailwind CDN での整備が未対応 |
| 本番デプロイ | 中 | Xserver VPS へのデプロイが未実施 |
| Mermaid 表示 | 低 | TOAST UI Editor での Mermaid レンダリングが未対応 |
| 動的ナレッジ切り替え | 低 | リクエストごとに参照ナレッジを動的に切り替える機能（現状はアプリ側紐付け） |

---

## データモデル（概要）

```
users              — id, email, encrypted_password, role, name
articles           — id, user_id(FK), title, body, status(draft/published/archived), published_at
categories         — id, name, slug
article_categories — article_id, category_id
tags               — id, name, slug
article_tags       — article_id, tag_id
knowledge_documents — id, name, dify_knowledge_id, description  ← Dify ナレッジへの参照
```

---

## Dify の設定情報

| 項目 | 値 |
|---|---|
| アプリ名 | cms-draft-generator |
| アプリタイプ | チャットボット |
| LLM モデル | gpt-4o（開発推奨） |
| ナレッジ名 | cms-knowledge |
| ナレッジ Dataset ID | 374e9f1c-8f0b-468c-b37b-82872352b275 |
| 埋め込みモデル | text-embedding-3-small |
| 対応ナレッジ形式 | TXT / Markdown / PDF / Word |

---

## 参照ドキュメント

| ファイル | 内容 |
|---|---|
| [docs/Rails-CMS-LLM-RAG_system_design.md](docs/Rails-CMS-LLM-RAG_system_design.md) | システム要件定義書（v1.3.0） |
| [docs/Rails-CMS-LLM-RAG_project_summary.md](docs/Rails-CMS-LLM-RAG_project_summary.md) | Day 8 完了時点の進捗サマリー |
| [docs/Rails-CMS-LLM-RAG_complete_guide.md](docs/Rails-CMS-LLM-RAG_complete_guide.md) | Day 1〜8 の詳細実装ガイド |
