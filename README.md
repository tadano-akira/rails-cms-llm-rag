# Rails CMS × LLM-RAG

Ruby on Rails 製のブログ CMS に、セルフホストの [Dify](https://dify.ai/)（LLM / RAG 基盤）を連携させた個人開発 PoC です。編集者がキーワード・文体・参照資料を指定すると、社内の非公開ナレッジを踏まえた記事下書きを AI が自動生成します。

## 概要

- 編集者は CMS 画面から記事を作成し、AI に下書き生成を依頼できる
- 下書き生成は RAG（Retrieval-Augmented Generation）を利用し、事前に登録した参照資料（Markdown / TXT / PDF / Word）の内容を踏まえて生成される
- 読者向けの公開サイトは認証不要で、記事一覧・詳細・カテゴリ/タグ絞り込み・全文検索に対応
- 管理者は Active Admin からユーザー・記事・参照資料（Dify ナレッジ）を一元管理できる

## 主な機能

| 領域 | 内容 |
|---|---|
| 記事管理 | 作成・編集・削除、下書き / 公開 / 非公開のステータス管理 |
| エディタ | TOAST UI Editor による Markdown / WYSIWYG 編集 |
| AI下書き生成 | キーワード・文体（くだけた口調 / ビジネス向け / テック解説など）・参照資料を指定して生成 |
| RAG連携 | Dify のナレッジベースに登録した資料から関連情報を検索し、生成に反映 |
| ナレッジ管理 | Active Admin からファイルのアップロード・削除、複数ナレッジの選択 |
| 公開サイト | 記事一覧・詳細・カテゴリ/タグ絞り込み・全文検索（`pg_search`）・ページネーション |
| 認証 | Devise による編集者ログイン（読者側は登録不要） |

## アーキテクチャ

```
┌──────────────────────────────────────────────────────┐
│                     Docker 環境                        │
│                                                        │
│  ┌─────────────┐   ┌─────────────┐   ┌─────────────┐ │
│  │  Rails App   │   │ PostgreSQL  │   │    Dify     │ │
│  │ (CMS + 公開) │──▶│  (Rails用)  │   │ (LLM / RAG) │ │
│  └──────┬──────┘   └─────────────┘   └──────▲──────┘ │
│         │                REST API             │        │
│         └────────────────────────────────────┘        │
└──────────────────────────────────────────────────────┘
```

下書き生成のリクエストフロー:

```
編集者がフォームに入力（キーワード・文体・ナレッジ選択）
  ↓
Cms::ArticlesController#generate_draft
  ↓
DifyService（Faraday 経由で Dify API を呼び出し）
  ↓
Dify API（POST /v1/chat-messages）
  ├─ RAG: ナレッジベースから関連チャンクを取得
  └─ LLM: 文体・コンテキストを踏まえて下書きを生成
  ↓
生成結果を JSON で返却 → TOAST UI Editor に挿入
```

Dify 自体はこのリポジトリに含めず、別途セルフホストして Docker ネットワーク経由で連携する構成です。

## 技術スタック

| 項目 | 内容 |
|---|---|
| 言語 | Ruby 3.3.x |
| フレームワーク | Rails 7.2.x |
| DB | PostgreSQL 16 |
| 認証 | Devise |
| 管理画面 | Active Admin |
| 全文検索 | pg_search |
| エディタ | TOAST UI Editor |
| LLM / RAG | Dify（セルフホスト） |
| LLM モデル | OpenAI gpt-4o（Dify 管理画面で切り替え可能） |
| 埋め込みモデル | OpenAI text-embedding-3-small |
| HTTP クライアント | Faraday |
| フロントエンド JS | Stimulus.js（Hotwire） |
| CSS | Tailwind CSS（CDN） |
| コンテナ | Docker Compose |

## ディレクトリ構成（抜粋）

```
app/
├── admin/                    # Active Admin リソース定義
├── controllers/
│   ├── cms/                  # 編集者向け CRUD + 下書き生成
│   └── public/                # 公開サイト
├── models/                    # Article, User, Tag, Category, KnowledgeDocument など
├── services/
│   └── dify_service.rb       # Dify API クライアント
└── views/
    ├── cms/                   # CMS 画面（ライトテーマ）
    └── public/                # 公開サイト（ダークテーマ）
docs/                          # 要件定義・実装ガイド
```

## セットアップ（ローカル開発）

このリポジトリには Dify 本体は含まれていません。事前に別途セルフホストし、Docker の外部ネットワークとして接続してください。

```bash
# 1. 環境変数を用意
cp .env.example .env
# .env に POSTGRES_PASSWORD / DIFY_API_KEY / DIFY_DATASET_API_KEY / SECRET_KEY_BASE を設定

# 2. Dify を先に起動（dify_net が存在しないと Rails 側の起動に失敗する）
cd path/to/dify/docker
docker compose up -d

# 3. Rails を起動
docker compose up -d
docker compose run --rm app rails db:setup
```

### アクセス URL

| URL | 内容 |
|---|---|
| http://localhost:3000 | 公開サイト |
| http://localhost:3000/users/sign_in | 編集者ログイン |
| http://localhost:3000/cms/articles | CMS 記事一覧 |
| http://localhost:3000/admin | Active Admin 管理画面 |

## ステータス

1人開発・2週間の PoC として実施。CMS・公開サイト・AI下書き生成・RAGナレッジ連携までの主要機能は実装済み。本番環境（VPS + Nginx + Let's Encrypt）へのデプロイは今後の対応予定です。
