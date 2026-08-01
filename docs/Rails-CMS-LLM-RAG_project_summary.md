# Rails CMS LLM-RAG プロジェクト サマリー

**作成日**: 2026-05-20  
**更新日**: 2026-05-22（Day 9 完了）  
**用途**: 次チャットへの引き継ぎ用

---

## 1. プロジェクト概要

Ruby on Rails + Dify（LLM/RAG）を使ったブログ CMS の PoC 開発。  
1人開発・2週間での完成を目標に進行中。

---

## 2. 技術スタック

| 項目          | 内容                                         |
| ----------- | ------------------------------------------ |
| 言語          | Ruby 3.3.x                                 |
| フレームワーク     | Rails 7.2.3.1                              |
| DB          | PostgreSQL 16（Rails用）・PostgreSQL 15（Dify用） |
| 認証          | Devise                                     |
| 管理画面        | Active Admin 3.5.1                         |
| 全文検索        | pg_search                                  |
| エディタ        | TOAST UI Editor（CDN: uicdn.toast.com）      |
| LLM/RAG     | Dify 1.14.1（セルフホスト Docker）                 |
| LLM モデル     | OpenAI gpt-4o（開発中は gpt-4o 推奨）              |
| 埋め込みモデル     | text-embedding-3-small（OpenAI）             |
| HTTP クライアント | Faraday                                    |
| ページネーション    | Kaminari                                   |
| CSS         | Tailwind CSS CDN（Day 9 追加）                 |
| コンテナ        | Docker Compose                             |
| OS          | Windows 11 / Git Bash                      |

---

## 3. 環境構成

### ディレクトリ構成

```
C:/works/rails-cms/
├── docker-compose.yml
├── .env
├── Dockerfile
├── Gemfile
├── app/
│   ├── controllers/
│   │   ├── cms/articles_controller.rb
│   │   └── public/articles_controller.rb
│   ├── models/
│   │   ├── article.rb
│   │   ├── user.rb
│   │   ├── tag.rb
│   │   ├── category.rb
│   │   ├── article_tag.rb
│   │   ├── article_category.rb
│   │   └── knowledge_document.rb
│   ├── services/
│   │   └── dify_service.rb
│   ├── views/
│   │   ├── layouts/
│   │   │   ├── application.html.erb（公開サイト・ダークテーマ）← Day 9 更新
│   │   │   └── cms.html.erb（CMS専用・ライトテーマ）          ← Day 9 追加
│   │   ├── cms/articles/
│   │   │   ├── _form.html.erb（ナレッジ選択UI・ライトテーマ）
│   │   │   ├── show.html.erb
│   │   │   ├── index.html.erb
│   │   │   ├── new.html.erb
│   │   │   └── edit.html.erb
│   │   ├── public/articles/
│   │   │   ├── index.html.erb（カード型一覧・ダークテーマ）← Day 9 更新
│   │   │   └── show.html.erb（記事詳細・ダークテーマ）    ← Day 9 更新
│   │   ├── users/sessions/
│   │   │   └── new.html.erb（ログイン画面・ダークテーマ）  ← Day 9 追加
│   │   └── admin/
│   │       └── knowledge_documents/
│   │           └── upload_file.html.erb
│   └── admin/
│       ├── articles.rb
│       ├── users.rb
│       ├── tags.rb
│       ├── categories.rb
│       └── knowledge_documents.rb
├── config/
│   ├── routes.rb
│   ├── importmap.rb
│   ├── initializers/
│   │   ├── active_admin.rb
│   │   └── assets.rb（コメントアウト済み）
│   └── application.rb
└── dify/docker/         # Dify一式
```

### Docker ネットワーク

- Rails: `rails-cms_default` ネットワーク
- Dify: `docker_default` ネットワーク
- Rails の `docker-compose.yml` に `dify_net` として `docker_default` を外部ネットワークとして追加済み

### 起動コマンド（毎回必要）

```bash
# 1. Docker Desktop を起動（タスクバーのクジラが Running になるまで待つ）

# 2. Dify を先に起動
cd dify/docker
docker compose up -d
cd ../..

# 3. Rails を起動
docker compose up -d
```

### アクセス URL

| URL                                             | 内容                 |
| ----------------------------------------------- | ------------------- |
| http://localhost:3000                           | 公開サイト               |
| http://localhost:3000/users/sign_in             | 編集者ログイン             |
| http://localhost:3000/cms/articles              | CMS記事一覧             |
| http://localhost:3000/admin                     | Active Admin管理画面   |
| http://localhost:3000/admin/knowledge_documents | ナレッジ管理画面            |
| http://localhost:81                             | Dify管理画面            |

### テストユーザー

| 項目      | 値                 |
| ------- | ----------------- |
| メールアドレス | admin@example.com |
| パスワード   | password123       |
| ロール     | admin             |

---

## 4. 環境変数（`.env`）

```dotenv
POSTGRES_PASSWORD=cms_password_dev
POSTGRES_DB=rails_cms_development
DIFY_API_KEY=（設定済み）
DIFY_DATASET_API_KEY=（設定済み）
SECRET_KEY_BASE=（設定済み）
```

`docker-compose.yml` の environment に以下が設定済み：

```yaml
DIFY_API_URL: http://docker-nginx-1/v1
DIFY_API_KEY: ${DIFY_API_KEY}
DIFY_DATASET_API_KEY: ${DIFY_DATASET_API_KEY}
```

> **DIFY_DATASET_API_KEY の取得場所**:  
> Dify 管理画面 → 左メニュー「ナレッジ」一覧ページ → 右上「Service API」→「API Key」

---

## 5. 現在の実装状況

### 完了済み（Day 1〜9）

| Day   | 内容                                        | 状態 |
| ----- | ----------------------------------------- | ---- |
| Day 1 | Docker環境構築（Rails + PostgreSQL + Dify）     | ✅   |
| Day 2 | Rails初期化・DB設計・Devise・Active Admin         | ✅   |
| Day 3 | 記事CRUD（一覧・作成・編集・削除・公開制御）                  | ✅   |
| Day 4 | TOAST UI Editor導入（Markdown・テーブル表示）        | ✅   |
| Day 5 | Active Admin管理画面整備・Ransack設定              | ✅   |
| Day 6 | Dify LLM連携・下書き生成UI・文体プリセット                | ✅   |
| Day 7 | Dify RAGナレッジ連携                            | ✅   |
| Day 8 | Active Adminナレッジ管理画面・複数ナレッジ選択UI           | ✅   |
| Day 9 | 公開サイト・CMS デザイン整備（Tailwind CSS）           | ✅   |

### 主要機能の動作確認済み

- ✅ 編集者ログイン・記事作成・編集・削除
- ✅ TOAST UI Editor（Markdown・テーブル表示）
- ✅ 公開サイト（記事一覧・詳細・検索・ページネーション）
- ✅ Active Admin（ユーザー・記事・タグ・カテゴリ管理）
- ✅ AI下書き生成（キーワード・文体指定）
- ✅ RAGナレッジ参照（TXT・Markdown形式対応確認済み）
- ✅ Active Admin からナレッジ登録・ファイルアップロード・削除
- ✅ 複数ナレッジを選択して下書き生成（横断検索動作確認済み）
- ✅ 公開サイト テック系ダークテーマ（Tailwind CSS CDN）
- ✅ CMS ホワイト基調テーマ（専用レイアウト分離）
- ✅ Devise ログイン画面ダークテーマ

---

## 6. 重要な設定・決定事項

### Gemfile の主要 gem

```ruby
gem "rails", "~> 7.2.0"
gem "pg", "~> 1.1"
gem "devise"
gem "activeadmin"
gem "pg_search"
gem "faraday"
gem "faraday-retry"
gem "redcarpet"
gem "kaminari"
gem "bootsnap", require: false
gem "sprockets-rails"
gem "sassc-rails"
# tailwindcss-rails は除外（sprockets との相性問題）
# Tailwind は CDN で読み込む
```

### レイアウト分離（Day 9 追加・重要）

公開サイトと CMS で別レイアウトを使用：

| レイアウトファイル | 適用範囲 | テーマ |
|---|---|---|
| `app/views/layouts/application.html.erb` | 公開サイト・ログイン画面 | ダーク（`#0f1117` ベース） |
| `app/views/layouts/cms.html.erb` | CMS画面全体 | ライト（`bg-slate-50` ベース） |

CMS コントローラーに `layout "cms"` を指定済み：

```ruby
class Cms::ArticlesController < ApplicationController
  layout "cms"
  # ...
end
```

### デザインカラーパレット（Day 9 確定）

| 用途 | 値 |
|---|---|
| 公開サイト背景 | `#0f1117` |
| 公開サイト サーフェス | `#1a1d27` |
| アクセント（公開） | `#00d4aa`（ティール） |
| CMS 背景 | `bg-slate-50`（白基調） |
| アクセント（CMS） | `#00a887`（やや暗いティール） |
| 本文テキスト | `#c9d1d9` |

### Tailwind CSS の読み込み方法（Day 9 確定）

CDN から読み込み + `tailwind.config` でカスタムカラーを定義：

```html
<script src="https://cdn.tailwindcss.com"></script>
<script>
  tailwind.config = {
    theme: {
      extend: {
        colors: {
          base: "#0f1117", surface: "#1a1d27",
          accent: "#00d4aa", ...
        }
      }
    }
  }
</script>
```

> `tailwindcss-rails` gem は sprockets との相性問題があるため使用しない。

### Turbo（Hotwire）の注意点（重要）

Rails 7 + Hotwire 環境では **`DOMContentLoaded` ではなく `turbo:load`** を使う。

```javascript
// ❌ 誤り
document.addEventListener("DOMContentLoaded", function() {

// ✅ 正しい
document.addEventListener("turbo:load", function() {
```

対象ファイル：

- `app/views/cms/articles/_form.html.erb`
- `app/views/cms/articles/show.html.erb`
- `app/views/public/articles/show.html.erb`

### TOAST UI Editor の読み込み方法

両レイアウトの `<head>` 内に CDN から読み込む（importmap 経由は不可）：

```erb
<link rel="stylesheet" href="https://uicdn.toast.com/editor/latest/toastui-editor.min.css">
<script src="https://uicdn.toast.com/editor/latest/toastui-editor-all.min.js"></script>
```

### Active Admin の認証設定

`config/initializers/active_admin.rb` に以下が設定済み：

```ruby
config.authentication_method = :authenticate_user!
config.current_user_method = :current_user
config.logout_link_path = :destroy_user_session_path
```

### DifyService の設定

`app/services/dify_service.rb` に以下のメソッドが実装済み：

| メソッド | 用途 |
|---|---|
| `generate_draft` | キーワード・文体・dataset_ids を受け取り下書き生成 |
| `list_datasets` | Dify のナレッジ一覧取得 |
| `upload_document` | ナレッジへのファイルアップロード（multipart/form-data） |
| `delete_document` | ナレッジからのドキュメント削除 |

タイムアウト: `timeout: 120秒` / `open_timeout: 10秒`

### Dify の設定

| 項目              | 値                                    |
| --------------- | ------------------------------------ |
| アプリ名            | cms-draft-generator                  |
| アプリタイプ          | チャットボット                              |
| LLMモデル          | gpt-4o（開発中推奨）                        |
| ナレッジ名           | cms-knowledge                        |
| ナレッジ Dataset ID | 374e9f1c-8f0b-468c-b37b-82872352b275 |
| 埋め込みモデル         | text-embedding-3-small               |
| 対応ナレッジ形式        | TXT / Markdown / PDF / Word          |

> **ナレッジ API キーの取得場所（Dify 1.14以降）**:  
> ナレッジ一覧ページ（個別ナレッジに入る前の画面）右上の「Service API」→「API Key」

### Active Admin ナレッジ管理画面

`app/admin/knowledge_documents.rb` に以下のカスタムアクションを実装済み：

- `upload_file`（GET/POST）: ファイルアップロードフォームと Dify API へのアップロード処理
- `delete_document`（POST）: Dify からドキュメントを削除

### 複数ナレッジ選択 UI

- `_form.html.erb` に `KnowledgeDocument` 一覧をチェックボックスで表示
- 選択された `dify_dataset_id` を `generate_draft` に `dataset_ids` として渡す
- 現状は Dify アプリ側でナレッジを紐付け済みのため、チェックボックス選択は将来の動的切り替え拡張用
- `@knowledge_documents` は `new` / `create` / `edit` / `update` アクションで渡す

---

## 7. システム構成と役割分担

### リクエストの流れ（下書き生成）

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

### 各コンポーネントの役割

- **Rails**: 公開サイト・CMS・管理画面を統合。ビジネスロジックと画面を担当
- **Dify**: LLM/RAG の処理エンジン。Rails から API 経由で呼び出す
- **PostgreSQL（Rails用）**: 記事・ユーザー・タグ・カテゴリ・ナレッジ参照情報
- **PostgreSQL（Dify用）**: Dify の内部データ管理
- **Weaviate**: Dify が使用するベクトルDB。RAG の埋め込み検索に使用
- **TOAST UI Editor**: Markdown/WYSIWYG エディタ（CDN読み込み）
- **Stimulus**: エディタ初期化・textarea との値同期
- **Faraday**: Rails から Dify API への HTTP クライアント
- **Tailwind CSS CDN**: 公開サイト・CMS のスタイリング

---

## 8. 未解決課題・後回し事項

| 項目         | 優先度 | 内容                                    |
| ---------- | --- | ------------------------------------- |
| 本番環境デプロイ   | 中   | Xserver VPS へのデプロイが未実施                 |
| Mermaid 表示 | 低   | TOAST UI Editor での Mermaid レンダリングが未対応 |
| 動的ナレッジ切り替え | 低   | リクエストごとに参照ナレッジを動的に切り替える機能（現状はアプリ側紐付け） |

---

## 9. 次にやること（Day 10〜）

### Day 10: 本番環境デプロイ準備

- Xserver VPS（メモリ 12GB / Ubuntu 24.04 LTS）へのデプロイ
- Nginx + Let's Encrypt での HTTPS 化
- Docker Compose 本番設定

---

## 10. ガイドファイル一覧

| ファイル名                                 | 内容                      |
| ------------------------------------- | ----------------------- |
| `Rails-CMS-LLM-RAG_system_design.md`  | システム要件定義書（v1.3.0）       |
| `Rails-CMS-LLM-RAG_complete_guide.md` | Day 1〜8 実装ガイド（完全版）      |
| `Rails-CMS-LLM-RAG_day9_guide.md`     | Day 9 実装ガイド             |
