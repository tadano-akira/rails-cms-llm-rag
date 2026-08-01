# Rails CMS LLM-RAG 実装ガイド（完全版）

**対象**: Day 1〜9（環境構築〜デザイン整備）  
**OS**: Windows 11（Git Bash使用）  
**作成日**: 2026-05-20  
**更新日**: 2026-05-22（Day 9 追記）

---

## 毎回の作業開始前に

```bash
# 1. Docker Desktop を起動（タスクバーのクジラが Running になるまで待つ）

# 2. Dify を先に起動（必ずRailsより先に起動する）
cd dify/docker
docker compose up -d
cd ../..

# 3. Rails を起動
docker compose up -d
```

| URL | 内容 |
|---|---|
| http://localhost:3000 | 公開サイト |
| http://localhost:3000/users/sign_in | 編集者ログイン |
| http://localhost:3000/cms/articles | CMS記事一覧 |
| http://localhost:3000/admin | Active Admin管理画面 |
| http://localhost:81 | Dify管理画面 |

---

---

## 0. 事前準備（初回のみ）

### 0-1. 必要なソフトウェアのインストール

| ソフトウェア | 用途 | ダウンロード先 |
|---|---|---|
| Docker Desktop | コンテナ実行環境 | https://www.docker.com/products/docker-desktop/ |
| Git for Windows | gitコマンド + Git Bash | https://git-scm.com/download/win |
| VS Code | ファイル編集 | https://code.visualstudio.com/ |

### 0-2. Docker Desktop の起動確認

> **⚠️ 最重要**: Docker Desktop が起動していないと全ての `docker` コマンドが失敗する。  
> 作業開始前に必ず確認すること。

**起動手順**:
1. スタートメニューで「Docker Desktop」を検索して起動
2. タスクバー右下のクジラアイコン🐳が **「Running」** になるまで待つ（1〜2分）

**起動確認コマンド（Git Bashで実行）**:

```bash
docker --version
docker compose version
```

以下のように表示されればOK：

```
Docker version 29.x.x, build xxxxxxx
Docker Compose version v5.x.x
```

> エラーが出る場合は Docker Desktop が起動していない。起動してから再実行する。  
> `failed to connect to the docker API` エラーも同じ原因。

### 0-3. Git Bash について

- **Git Bash を使う理由**: RailsやDockerの公式ドキュメントはLinux/Mac向けに書かれており、コマンドをそのままコピペして実行できるため。PowerShell では動かないコマンドが多い。
- **起動方法**: スタートメニューで「Git Bash」を検索して起動。または作業フォルダ内で右クリック →「Open Git Bash here」。
- **VS Codeとの連携**: `code ファイル名` でVS Codeが直接開く。
- **今後の作業は Git Bash をメインで使う**。

---

## 1. ディレクトリ構成

```
rails-cms/                          # プロジェクトルート
├── docker-compose.yml              # Rails + PostgreSQL
├── .env                            # 環境変数（Git管理外）
├── .env.example                    # 環境変数テンプレート（Git管理）
├── Dockerfile                      # Rails用Dockerfile
├── Gemfile                         # Gem定義
├── Gemfile.lock                    # （rails new後に生成）
├── entrypoint.sh                   # コンテナ起動スクリプト
├── .gitignore
├── app/                            # Railsアプリ本体（rails new後に生成）
├── config/
│   └── database.yml
└── dify/                           # Dify一式（gitクローン）
    └── docker/
        ├── docker-compose.yaml     # Dify公式のCompose
        └── .env                    # Dify用環境変数
```

> **方針**: RailsとDifyは別々のDocker Composeで起動し、  
> Railsから `http://dify-nginx/v1/...` でDify APIを呼び出す。

---

## 2. Day 1: Docker環境構築

### Step 1: プロジェクトフォルダ作成 & Difyクローン

```bash
# 任意の場所にプロジェクトフォルダを作成して移動
mkdir rails-cms && cd rails-cms

# DifyをサブディレクトリにGitクローン
git clone https://github.com/langgenius/dify.git dify

# Dify用の環境変数ファイルを作成
cp dify/docker/.env.example dify/docker/.env
```

### Step 2: Dify `.env` の編集

VS Codeで開いて編集する：

```bash
code dify/docker/.env
```

以下の箇所を変更して保存する（それ以外はデフォルトのままでOK）：

```dotenv
# 必ず変更する（任意の長いランダム文字列）
SECRET_KEY=your-very-long-random-secret-key-here-change-this

# LLMプロバイダーのAPIキー（後でDify管理画面からも設定可能）
OPENAI_API_KEY=
ANTHROPIC_API_KEY=

# ベクトルDB（デフォルトのweaviateをそのまま使う）
VECTOR_STORE=weaviate

# ポート競合を避けるためDifyのNginxを81番に変更
EXPOSE_NGINX_PORT=81
EXPOSE_NGINX_SSL_PORT=444
```

### Step 3: Railsプロジェクト用ファイルを作成

以下のコマンドを**順番に**Git Bashで実行する。

#### `Gemfile`（一時的なもの。rails new後に上書きされる）

```bash
cat > Gemfile << 'EOF'
source "https://rubygems.org"
gem "rails", "~> 7.2.0"
EOF
```

> この Gemfile は `rails new` コマンドを使えるようにするための踏み台。  
> Day 2 の Step 3 で本番用の内容に書き換える。

#### `Gemfile.lock`（空ファイル。Dockerビルドに必要）

```bash
touch Gemfile.lock
```

#### `Dockerfile`

```bash
cat > Dockerfile << 'EOF'
FROM ruby:3.3-slim

RUN apt-get update -qq && \
    apt-get install -y --no-install-recommends \
      build-essential \
      libpq-dev \
      libyaml-dev \
      nodejs \
      npm \
      git \
      curl \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*

RUN npm install -g yarn

WORKDIR /app

COPY Gemfile Gemfile.lock* ./
RUN bundle install

COPY entrypoint.sh /usr/bin/
RUN chmod +x /usr/bin/entrypoint.sh
ENTRYPOINT ["entrypoint.sh"]

EXPOSE 3000
CMD ["rails", "server", "-b", "0.0.0.0"]
EOF
```

> **重要**: `libyaml-dev` が必須。これがないと `psych` gem のビルドが失敗する（exit code 5）。

#### `entrypoint.sh`

```bash
cat > entrypoint.sh << 'EOF'
#!/bin/bash
set -e
# server.pidが残っていると起動しないので削除
rm -f /app/tmp/pids/server.pid
exec "$@"
EOF
```

#### `docker-compose.yml`（VS Codeで作成）

```bash
code docker-compose.yml
```

以下の内容を貼り付けて保存：

```yaml
services:
  app:
    build: .
    command: bash -c "rm -f tmp/pids/server.pid && bundle exec rails server -b '0.0.0.0'"
    volumes:
      - .:/app
      - bundle_cache:/usr/local/bundle
    ports:
      - "3000:3000"
    env_file:
      - .env
    environment:
      DATABASE_URL: postgresql://postgres:${POSTGRES_PASSWORD}@db:5432/${POSTGRES_DB}
      RAILS_ENV: development
    depends_on:
      db:
        condition: service_healthy

  db:
    image: postgres:16-alpine
    volumes:
      - postgres_data:/var/lib/postgresql/data
    environment:
      POSTGRES_USER: postgres
      POSTGRES_PASSWORD: ${POSTGRES_PASSWORD}
      POSTGRES_DB: ${POSTGRES_DB}
    ports:
      - "5432:5432"
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U postgres"]
      interval: 5s
      timeout: 5s
      retries: 5

volumes:
  postgres_data:
  bundle_cache:
```

#### `.env`（実際の値。Gitに含めない）

```bash
cat > .env << 'EOF'
POSTGRES_PASSWORD=cms_password_dev
POSTGRES_DB=rails_cms_development
DIFY_API_KEY=
SECRET_KEY_BASE=
EOF
```

> `SECRET_KEY_BASE` は後で `rails secret` コマンドで生成して設定する。

#### `.env.example`（テンプレート。Gitにコミットする）

```bash
cat > .env.example << 'EOF'
POSTGRES_PASSWORD=your_db_password_here
POSTGRES_DB=rails_cms_development
DIFY_API_KEY=your_dify_app_api_key_here
SECRET_KEY_BASE=your_rails_secret_key_base_here
EOF
```

#### `.gitignore`

```bash
cat > .gitignore << 'EOF'
.env
*.log
tmp/
.bundle/
EOF
```

### Step 4: ファイルが揃っているか確認

```bash
ls -la
```

以下が全て揃っていればOK：

```
.env
.env.example
.gitignore
Dockerfile
Gemfile
Gemfile.lock
dify/
docker-compose.yml
entrypoint.sh
```

### Step 5: Dockerイメージをビルド

> **⚠️ 実行前に必ずDocker Desktopが「Running」状態であることを確認する**

```bash
docker compose build
```

初回は **5〜10分程度** かかる。`Successfully built` と表示されればOK。

### Step 6: Difyを先に起動する

> **重要**: 必ずDifyを先に起動する。順番を逆にするとネットワークエラーが発生する。

```bash
cd dify/docker
docker compose up -d
cd ../..
```

初回はイメージのダウンロードで **5〜10分程度** かかる。

起動確認：

```bash
docker compose -f dify/docker/docker-compose.yaml ps
```

全サービスの `STATUS` が `running` または `healthy` になればOK。

### Step 7: Railsを起動する

```bash
docker compose up -d
```

### Step 8: 動作確認

| URL | 確認内容 |
|---|---|
| http://localhost:3000 | Railsの起動画面（Yay! You're on Rails!）が表示される |
| http://localhost:81   | Difyの初期設定画面が表示される |

### Step 9: Dify 初期設定

http://localhost:81 にアクセスして管理者アカウント（メールアドレス・パスワード）を作成する。

---

## 3. Day 2: Rails初期化 & DB設計

### Step 1: Railsプロジェクト生成

```bash
docker compose run --rm app bash -c \
  "rails new . --force --database=postgresql \
   --skip-action-mailer \
   --skip-action-mailbox \
   --skip-action-cable \
   --skip-test \
   --javascript=importmap"
```

> `--force` で既存の `Gemfile` を上書きする。これは想定通りの動作。  
> 完了すると `app/` `config/` `db/` 等のRailsフォルダが生成される。

### Step 2: `config/database.yml` を修正

```bash
code config/database.yml
```

全内容を以下に書き換えて保存：

```yaml
default: &default
  adapter: postgresql
  encoding: unicode
  pool: <%= ENV.fetch("RAILS_MAX_THREADS") { 5 } %>
  url: <%= ENV['DATABASE_URL'] %>

development:
  <<: *default

test:
  <<: *default
  database: rails_cms_test

production:
  <<: *default
  url: <%= ENV['DATABASE_URL'] %>
```

### Step 3: `config/initializers/assets.rb` を修正

`rails new` で生成される `assets.rb` が sprockets を前提としているため、コメントアウトする：

```bash
code config/initializers/assets.rb
```

全内容を以下に書き換えて保存：

```ruby
# Be sure to restart your server when you modify this file.
# This file is kept for reference but sprockets is managed via sprockets-rails gem.
# Rails.application.config.assets.version = "1.0"
# Rails.application.config.assets.paths << Emoji.images_path
# Rails.application.config.assets.precompile += %w[ admin.js admin.css ]
```

### Step 4: SECRET_KEY_BASE を生成して `.env` に設定

```bash
docker compose run --rm app rails secret
```

表示された文字列をコピーして `.env` に貼り付ける：

```bash
code .env
```

```dotenv
POSTGRES_PASSWORD=cms_password_dev
POSTGRES_DB=rails_cms_development
DIFY_API_KEY=
SECRET_KEY_BASE=ここに生成された文字列を貼り付け
```

### Step 5: Gemfile を本番用に書き換え

```bash
code Gemfile
```

全内容を以下に書き換えて保存：

```ruby
source "https://rubygems.org"

gem "rails", "~> 7.2.0"
gem "pg", "~> 1.1"
gem "puma", ">= 5.0"
gem "importmap-rails"
gem "turbo-rails"
gem "stimulus-rails"
gem "jbuilder"
gem "bootsnap", require: false

# アセットパイプライン（Active Admin が必要）
gem "sprockets-rails"
gem "sassc-rails"

# 認証
gem "devise"

# 管理画面
gem "activeadmin"

# 全文検索
gem "pg_search"

# Dify API クライアント
gem "faraday"
gem "faraday-retry"

# Markdown レンダリング（サーバーサイド）
gem "redcarpet"

group :development, :test do
  gem "debug", platforms: %i[ mri windows ]
  gem "dotenv-rails"
end

group :development do
  gem "web-console"
end
```

> **注意点**:
> - `tailwindcss-rails` は sprockets との相性問題があるため除外。CSSはActive AdminのデフォルトUIを使用し、公開サイトはCDN版Tailwindを使う。
> - `sprockets-rails` と `sassc-rails` は Active Admin の動作に必須。
> - `bootsnap` は `rails new` で生成される `config/boot.rb` が必要とするため追加。

### Step 6: bundle install

```bash
docker compose run --rm app bundle install
```

### Step 7: Devise のインストール & User モデル生成

```bash
docker compose run --rm app rails generate devise:install
docker compose run --rm app rails generate devise User
```

### Step 8: Devise マイグレーションに name・role カラムを追加

```bash
# ファイル名はタイムスタンプ付きなので ls で確認する
ls db/migrate/
code db/migrate/*_devise_create_users.rb
```

`create_table :users do |t|` ブロック内、`t.timestamps` の直前に追記して保存：

```ruby
## 追加カラム
t.string :name, null: false, default: ""
t.string :role, null: false, default: "editor"  # admin / editor
```

### Step 9: その他のモデル生成

```bash
# カテゴリ
docker compose run --rm app rails generate model Category name:string slug:string

# タグ
docker compose run --rm app rails generate model Tag name:string slug:string

# 記事
docker compose run --rm app rails generate model Article \
  title:string \
  body:text \
  status:integer \
  published_at:datetime \
  user:references

# 記事とカテゴリの中間テーブル
docker compose run --rm app rails generate model ArticleCategory \
  article:references \
  category:references

# 記事とタグの中間テーブル
docker compose run --rm app rails generate model ArticleTag \
  article:references \
  tag:references

# Difyナレッジ参照テーブル
docker compose run --rm app rails generate model KnowledgeDocument \
  name:string \
  dify_dataset_id:string \
  dify_document_id:string \
  description:text \
  file_name:string
```

### Step 10: モデルの基本設定

#### `app/models/article.rb`

```ruby
class Article < ApplicationRecord
  belongs_to :user
  has_many :article_categories, dependent: :destroy
  has_many :categories, through: :article_categories
  has_many :article_tags, dependent: :destroy
  has_many :tags, through: :article_tags

  enum :status, { draft: 0, published: 1, archived: 2 }

  validates :title, presence: true
  validates :body,  presence: true

  scope :published_order, -> { published.order(published_at: :desc) }

  # 全文検索（pg_search）
  # ※ PostgreSQL alpineイメージはjapanese辞書非対応のため "simple" を使用
  include PgSearch::Model
  pg_search_scope :search_fulltext,
    against: { title: "A", body: "B" },
    using: {
      tsearch: { dictionary: "simple", prefix: true }
    }
end
```

#### `app/models/user.rb`

```ruby
class User < ApplicationRecord
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable

  has_many :articles, dependent: :nullify

  enum :role, { editor: "editor", admin: "admin" }
end
```

### Step 11: Active Admin のインストール

```bash
docker compose run --rm app rails generate active_admin:install --skip-users
```

### Step 12: マイグレーション実行

```bash
docker compose run --rm app rails db:create db:migrate
```

### Step 13: コンテナ再起動して動作確認

```bash
docker compose restart app
```

| URL | 確認内容 |
|---|---|
| http://localhost:3000 | Railsトップページ |
| http://localhost:3000/admin | Active Admin管理画面ダッシュボード |

---

## 4. 動作確認チェックリスト

```
【事前準備】
  [ ] Docker Desktop がインストール済み
  [ ] Git for Windows がインストール済み（Git Bashが使える状態）
  [ ] VS Code がインストール済み

【Day 1】
  [ ] 作業開始前にDocker Desktopが「Running」状態であることを確認した
  [ ] docker --version でバージョンが表示される
  [ ] docker compose version でバージョンが表示される
  [ ] dify/ フォルダがクローンされている
  [ ] dify/docker/.env の SECRET_KEY と EXPOSE_NGINX_PORT が変更済み
  [ ] rails-cms/ 直下に必要ファイルが揃っている（ls -la で確認）
  [ ] docker compose build が成功する
  [ ] Dify（cd dify/docker && docker compose up -d）が起動している
  [ ] Rails（docker compose up -d）が起動している
  [ ] http://localhost:3000 でRails起動画面が表示される
  [ ] http://localhost:81   でDify初期設定画面が表示される
  [ ] Difyの管理者アカウントを作成済み

【Day 2】
  [ ] rails new が完了し app/ 等のフォルダが生成されている
  [ ] config/database.yml を DATABASE_URL 方式に修正済み
  [ ] config/initializers/assets.rb をコメントアウト済み
  [ ] SECRET_KEY_BASE を生成して .env に設定済み
  [ ] Gemfile を本番用に書き換え bundle install が成功している
  [ ] Devise の devise:install と generate devise User が完了している
  [ ] Userマイグレーションに name と role カラムを追記済み
  [ ] 全モデルのマイグレーションファイルが生成されている
  [ ] rails db:create db:migrate がエラーなく完了している
  [ ] Active Admin のインストールが完了している
  [ ] http://localhost:3000/admin でダッシュボードが表示される
```

---

## 5. よくあるトラブルと対処

| 症状 | 原因 | 対処 |
|---|---|---|
| `failed to connect to the docker API` | Docker Desktop が未起動 | Docker Desktop を起動して「Running」になるまで待つ |
| `bundle install` で exit code 5 | `libyaml-dev` が不足 | Dockerfile に `libyaml-dev` を追加して再ビルド |
| `cannot load such file -- bootsnap` | `bootsnap` gem が未追加 | Gemfile に `gem "bootsnap", require: false` を追加 |
| `undefined method 'assets'` | `sprockets-rails` が未追加 | Gemfile に `sprockets-rails` と `sassc-rails` を追加 |
| `cannot load such file -- sassc` | `sassc-rails` が未追加 | Gemfile に `gem "sassc-rails"` を追加 |
| `secret_key_base must be a String` | `.env` の SECRET_KEY_BASE が空 | `rails secret` で生成して `.env` に設定 |
| DifyのNginxが起動しない | ポート80が競合 | `dify/docker/.env` の `EXPOSE_NGINX_PORT=81` を確認 |
| DBに接続できない | DBコンテナのヘルスチェック待ち | 少し待ってから再実行。`docker compose ps` でdbのステータス確認 |
| `PG::UndefinedObject: japanese` | PostgreSQL alpine版は日本語辞書非対応 | `pg_search_scope` の `dictionary:` を `"simple"` に変更 |

---

## 6. 次のステップ（Day 3〜）

| Day | 作業内容 |
|---|---|
| Day 3 | 記事 CRUD（コントローラー・ビュー）実装 |
| Day 4 | TOAST UI Editor 導入・Markdown/Mermaid 表示確認 |
| Day 5〜6 | 公開サイト（記事一覧・詳細・pg_search検索） |
| Day 7〜 | Dify LLM/RAG 連携実装 |

---

## Day 3: 記事 CRUD 実装

### Step 1: ルーティング設定

```bash
code config/routes.rb
```

以下の内容に書き換えて保存：

```ruby
Rails.application.routes.draw do
  devise_for :users

  ActiveAdmin.routes(self)

  # CMS（編集者向け）
  namespace :cms do
    root to: "articles#index"
    resources :articles
  end

  # 公開サイト（読者向け）
  root to: "public/articles#index"
  namespace :public do
    resources :articles, only: [:index, :show]
  end
end
```

### Step 2: CMS用コントローラー生成

```bash
docker compose run --rm app rails generate controller cms/articles index show new edit
docker compose run --rm app rails generate controller public/articles index show
```

### Step 3: CMS用コントローラーの実装

```bash
code app/controllers/cms/articles_controller.rb
```

以下の内容に書き換えて保存：

```ruby
class Cms::ArticlesController < ApplicationController
  before_action :authenticate_user!
  before_action :set_article, only: [:show, :edit, :update, :destroy]

  def index
    @articles = current_user.articles.order(created_at: :desc)
  end

  def show
  end

  def new
    @article = current_user.articles.build
  end

  def create
    @article = current_user.articles.build(article_params)
    if @article.save
      redirect_to cms_article_path(@article), notice: "記事を作成しました"
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @article.update(article_params)
      redirect_to cms_article_path(@article), notice: "記事を更新しました"
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @article.destroy
    redirect_to cms_articles_path, notice: "記事を削除しました"
  end

  private

  def set_article
    @article = current_user.articles.find(params[:id])
  end

  def article_params
    params.require(:article).permit(:title, :body, :status, :published_at,
                                    category_ids: [], tag_ids: [])
  end
end
```

### Step 4: 公開サイト用コントローラーの実装

```bash
code app/controllers/public/articles_controller.rb
```

以下の内容に書き換えて保存：

```ruby
class Public::ArticlesController < ApplicationController
  def index
    @articles = Article.published_order
    if params[:q].present?
      @articles = @articles.search_fulltext(params[:q])
    end
    @articles = @articles.page(params[:page]).per(10)
  end

  def show
    @article = Article.published.find(params[:id])
  end
end
```

### Step 5: application layout の設定

```bash
code app/views/layouts/application.html.erb
```

以下の内容に書き換えて保存（Day 4 の TOAST UI Editor も含めた最終版）：

```erb
<!DOCTYPE html>
<html>
  <head>
    <title><%= content_for(:title) || "App" %></title>
    <meta name="viewport" content="width=device-width,initial-scale=1">
    <%= csrf_meta_tags %>
    <%= csp_meta_tag %>
    <%= yield :head %>
    <link rel="icon" href="/icon.png" type="image/png">
    <link rel="icon" href="/icon.svg" type="image/svg+xml">
    <link rel="apple-touch-icon" href="/icon.png">
    <link rel="stylesheet" href="https://uicdn.toast.com/editor/latest/toastui-editor.min.css">
    <script src="https://uicdn.toast.com/editor/latest/toastui-editor-all.min.js"></script>
    <%= javascript_importmap_tags %>
  </head>
  <body>
    <% if notice %>
      <p style="color: green"><%= notice %></p>
    <% end %>
    <% if alert %>
      <p style="color: red"><%= alert %></p>
    <% end %>
    <%= yield %>
  </body>
</html>
```

### Step 6: CMS ビューの実装

#### 記事一覧

```bash
code app/views/cms/articles/index.html.erb
```

```erb
<h1>記事一覧</h1>

<%= link_to "新規作成", new_cms_article_path %>

<table>
  <thead>
    <tr>
      <th>タイトル</th>
      <th>ステータス</th>
      <th>作成日</th>
      <th>操作</th>
    </tr>
  </thead>
  <tbody>
    <% @articles.each do |article| %>
      <tr>
        <td><%= article.title %></td>
        <td><%= article.status %></td>
        <td><%= article.created_at.strftime("%Y/%m/%d") %></td>
        <td>
          <%= link_to "表示", cms_article_path(article) %>
          <%= link_to "編集", edit_cms_article_path(article) %>
          <%= link_to "削除", cms_article_path(article),
              data: { turbo_method: :delete, turbo_confirm: "削除しますか？" } %>
        </td>
      </tr>
    <% end %>
  </tbody>
</table>
```

#### フォームパーシャル（TOAST UI Editor 組み込み済み）

```bash
code app/views/cms/articles/_form.html.erb
```

```erb
<%= form_with model: [:cms, article] do |f| %>
  <% if article.errors.any? %>
    <div>
      <% article.errors.full_messages.each do |msg| %>
        <p style="color: red"><%= msg %></p>
      <% end %>
    </div>
  <% end %>

  <div>
    <%= f.label :title, "タイトル" %>
    <%= f.text_field :title, style: "width: 100%" %>
  </div>

  <div>
    <%= f.label :status, "ステータス" %>
    <%= f.select :status, Article.statuses.keys.map { |s| [s, s] } %>
  </div>

  <div>
    <%= f.label :published_at, "公開日時" %>
    <%= f.datetime_local_field :published_at %>
  </div>

  <div data-controller="editor">
    <%= f.label :body, "本文" %>
    <div id="editor-container"></div>
    <%= f.text_area :body, data: { editor_target: "textarea" } %>
  </div>

  <div>
    <%= f.submit "保存" %>
  </div>
<% end %>
```

#### 記事作成・編集・詳細

```bash
code app/views/cms/articles/new.html.erb
```

```erb
<h1>新規記事作成</h1>
<%= render "form", article: @article %>
<%= link_to "一覧に戻る", cms_articles_path %>
```

```bash
code app/views/cms/articles/edit.html.erb
```

```erb
<h1>記事編集</h1>
<%= render "form", article: @article %>
<%= link_to "一覧に戻る", cms_articles_path %>
```

```bash
code app/views/cms/articles/show.html.erb
```

```erb
<h1><%= @article.title %></h1>
<p>ステータス: <%= @article.status %></p>
<p>作成日: <%= @article.created_at.strftime("%Y/%m/%d") %></p>

<div id="viewer"></div>

<script>
  document.addEventListener("DOMContentLoaded", function() {
    toastui.Editor.factory({
      el: document.getElementById("viewer"),
      viewer: true,
      initialValue: <%= raw @article.body.to_json %>
    });
  });
</script>

<%= link_to "編集", edit_cms_article_path(@article) %>
<%= link_to "一覧に戻る", cms_articles_path %>
```

### Step 7: 公開サイト ビューの実装

```bash
code app/views/public/articles/index.html.erb
```

```erb
<h1>記事一覧</h1>

<form action="/public/articles" method="get">
  <input type="text" name="q" value="<%= params[:q] %>" placeholder="キーワード検索">
  <button type="submit">検索</button>
</form>

<% @articles.each do |article| %>
  <div>
    <h2><%= link_to article.title, public_article_path(article) %></h2>
    <p><%= article.published_at&.strftime("%Y/%m/%d") %></p>
  </div>
<% end %>
```

```bash
code app/views/public/articles/show.html.erb
```

```erb
<h1><%= @article.title %></h1>
<p><%= @article.published_at&.strftime("%Y/%m/%d") %></p>

<div id="viewer"></div>

<script>
  document.addEventListener("DOMContentLoaded", function() {
    toastui.Editor.factory({
      el: document.getElementById("viewer"),
      viewer: true,
      initialValue: <%= raw @article.body.to_json %>
    });
  });
</script>

<%= link_to "一覧に戻る", public_articles_path %>
```

### Step 8: ページネーション（kaminari）追加

```bash
code Gemfile
```

以下の行を追加：

```ruby
# ページネーション
gem "kaminari"
```

```bash
docker compose run --rm app bundle install
docker compose restart app
```

### Step 9: 初期ユーザー作成

```bash
docker compose run --rm app rails console
```

コンソールで実行：

```ruby
User.create!(
  email: "admin@example.com",
  password: "password123",
  password_confirmation: "password123",
  name: "管理者",
  role: "admin"
)
exit
```

---

## Day 4: TOAST UI Editor 導入

### Step 1: JavaScript ファイルの作成

#### `app/javascript/application.js`

```bash
code app/javascript/application.js
```

```javascript
import "@hotwired/turbo-rails"
import { application } from "./controllers/application"
import EditorController from "./controllers/editor_controller"

application.register("editor", EditorController)
```

#### `app/javascript/controllers/application.js`

```bash
code app/javascript/controllers/application.js
```

```javascript
import { Application } from "@hotwired/stimulus"

const application = Application.start()
application.debug = false
window.Stimulus = application

export { application }
```

#### `app/javascript/controllers/editor_controller.js`

```bash
code app/javascript/controllers/editor_controller.js
```

```javascript
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["textarea"]

  connect() {
    if (typeof toastui === "undefined" || typeof toastui.Editor === "undefined") {
      setTimeout(() => this.connect(), 100)
      return
    }

    this.editor = new toastui.Editor({
      el: this.element.querySelector("#editor-container"),
      height: "500px",
      initialEditType: "markdown",
      previewStyle: "vertical",
      initialValue: this.textareaTarget.value,
      events: {
        change: () => {
          this.textareaTarget.value = this.editor.getMarkdown()
        }
      }
    })
    this.textareaTarget.style.display = "none"
  }

  disconnect() {
    if (this.editor) {
      this.editor.destroy()
    }
  }
}
```

### Step 2: importmap の設定

```bash
code config/importmap.rb
```

以下の内容に書き換えて保存：

```ruby
pin "application", preload: true
pin "@hotwired/turbo-rails", to: "turbo.min.js", preload: true
pin "@hotwired/stimulus", to: "stimulus.min.js", preload: true
pin "@hotwired/stimulus-loading", to: "stimulus-loading.js", preload: true
pin_all_from "app/javascript/controllers", under: "controllers"

pin "@toast-ui/editor", to: "https://uicdn.toast.com/editor/latest/toastui-editor-all.min.js"
pin "mermaid", to: "https://cdn.jsdelivr.net/npm/mermaid@10/dist/mermaid.esm.min.mjs"
```

### Step 3: assets の設定

#### `app/assets/config/manifest.js`

```bash
code app/assets/config/manifest.js
```

```javascript
//= link_tree ../images
//= link_directory ../stylesheets .css
//= link application.js
//= link_tree ../../javascript .js
```

### Step 4: 再起動して動作確認

```bash
docker compose restart app
```

| URL | 確認内容 |
|---|---|
| http://localhost:3000/users/sign_in | ログイン画面 |
| http://localhost:3000/cms/articles | 記事一覧 |
| http://localhost:3000/cms/articles/new | TOAST UI Editor が表示される |

---

## 動作確認チェックリスト

```
【Day 3】
  [ ] http://localhost:3000/users/sign_in でログイン画面が表示される
  [ ] ログイン後 http://localhost:3000/cms/articles で記事一覧が表示される
  [ ] 記事の新規作成・編集・削除が動作する
  [ ] published ステータスの記事が公開サイトに表示される
  [ ] http://localhost:3000 で公開サイトの記事一覧が表示される

【Day 4】
  [ ] http://localhost:3000/cms/articles/new で TOAST UI Editor が表示される
  [ ] Markdown記法（太字・リスト・引用・テーブル）が正しくレンダリングされる
  [ ] 記事保存後の表示画面で Markdown がレンダリングされる
```

---

## よくあるトラブルと対処

| 症状 | 原因 | 対処 |
|---|---|---|
| ページに到達できない | セッション切れ | http://localhost:3000/users/sign_in でログインし直す |
| エディタが表示されない | JS読み込み順の問題 | ブラウザのキャッシュをクリア（Ctrl+Shift+R） |
| Markdown がそのまま表示される | viewer の設定漏れ | show.html.erb に toastui.Editor.factory の設定を追加 |
| `toastui is not defined` | CDN読み込み前にJSが実行 | editor_controller.js に setTimeout のリトライ処理を追加済み |
| Mermaid がソース表示 | 未対応（後回し） | Day 5 以降で対応予定 |

---

## 次のステップ（Day 5〜）

| Day | 作業内容 |
|---|---|
| Day 5 | 公開サイトの UI 整備・検索機能の確認 |
| Day 6〜7 | Dify LLM/RAG 連携実装（下書き自動生成） |
| Day 8 | Active Admin でユーザー・ナレッジ管理 |

---

## Day 5: Active Admin 設定・管理画面整備

### Step 1: Active Admin リソースの生成

```bash
docker compose run --rm app rails generate active_admin:resource Category
docker compose run --rm app rails generate active_admin:resource Tag
docker compose run --rm app rails generate active_admin:resource User
docker compose run --rm app rails generate active_admin:resource Article
```

### Step 2: Active Admin の認証設定

`config/initializers/active_admin.rb` を編集して Devise の User モデルと連携させる：

```bash
code config/initializers/active_admin.rb
```

以下の3箇所を変更して保存：

```ruby
# 74行目付近: コメントを外して変更
config.authentication_method = :authenticate_user!

# 111行目付近: コメントを外して変更
config.current_user_method = :current_user

# 123行目付近: destroy_admin_user_session_path → destroy_user_session_path に変更
config.logout_link_path = :destroy_user_session_path
```

> **注意**: `--skip-users` オプションで Active Admin を生成した場合、  
> デフォルトで `AdminUser` モデルを前提とした設定になっている。  
> Devise の `User` モデルを使うため上記3箇所の変更が必要。

### Step 3: 各モデルに ransackable_attributes を追加

Active Admin は Ransack を使った検索機能を持つため、  
各モデルに検索可能なカラムを明示的に定義する必要がある。

#### `app/models/user.rb`

```ruby
class User < ApplicationRecord
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable

  has_many :articles, dependent: :nullify

  enum :role, { editor: "editor", admin: "admin" }

  def self.ransackable_attributes(auth_object = nil)
    ["created_at", "email", "id", "name", "role", "updated_at",
     "reset_password_token", "reset_password_sent_at", "remember_created_at"]
  end

  def self.ransackable_associations(auth_object = nil)
    ["articles"]
  end
end
```

#### `app/models/tag.rb`

```ruby
class Tag < ApplicationRecord
  has_many :article_tags, dependent: :destroy
  has_many :articles, through: :article_tags

  def self.ransackable_attributes(auth_object = nil)
    ["created_at", "id", "name", "slug", "updated_at"]
  end

  def self.ransackable_associations(auth_object = nil)
    ["article_tags", "articles"]
  end
end
```

#### `app/models/category.rb`

```ruby
class Category < ApplicationRecord
  has_many :article_categories, dependent: :destroy
  has_many :articles, through: :article_categories

  def self.ransackable_attributes(auth_object = nil)
    ["created_at", "id", "name", "slug", "updated_at"]
  end

  def self.ransackable_associations(auth_object = nil)
    ["article_categories", "articles"]
  end
end
```

#### `app/models/article.rb`

```ruby
class Article < ApplicationRecord
  belongs_to :user
  has_many :article_categories, dependent: :destroy
  has_many :categories, through: :article_categories
  has_many :article_tags, dependent: :destroy
  has_many :tags, through: :article_tags

  enum :status, { draft: 0, published: 1, archived: 2 }

  validates :title, presence: true
  validates :body,  presence: true

  scope :published_order, -> { published.order(published_at: :desc) }

  include PgSearch::Model
  pg_search_scope :search_fulltext,
    against: { title: "A", body: "B" },
    using: {
      tsearch: { dictionary: "simple", prefix: true }
    }

  def self.ransackable_attributes(auth_object = nil)
    ["body", "created_at", "id", "published_at", "status", "title", "updated_at", "user_id"]
  end

  def self.ransackable_associations(auth_object = nil)
    ["article_categories", "article_tags", "categories", "tags", "user"]
  end
end
```

#### `app/models/article_tag.rb`

```ruby
class ArticleTag < ApplicationRecord
  belongs_to :article
  belongs_to :tag

  def self.ransackable_attributes(auth_object = nil)
    ["article_id", "created_at", "id", "tag_id", "updated_at"]
  end

  def self.ransackable_associations(auth_object = nil)
    ["article", "tag"]
  end
end
```

#### `app/models/article_category.rb`

```ruby
class ArticleCategory < ApplicationRecord
  belongs_to :article
  belongs_to :category

  def self.ransackable_attributes(auth_object = nil)
    ["article_id", "category_id", "created_at", "id", "updated_at"]
  end

  def self.ransackable_associations(auth_object = nil)
    ["article", "category"]
  end
end
```

### Step 4: 動作確認

ブラウザで以下を確認する：

| URL | 確認内容 |
|---|---|
| http://localhost:3000/admin | ダッシュボードが表示される |
| http://localhost:3000/admin/tags | タグ一覧が表示される |
| http://localhost:3000/admin/categories | カテゴリ一覧が表示される |
| http://localhost:3000/admin/users | ユーザー一覧が表示される |
| http://localhost:3000/admin/articles | 記事一覧が表示される |

---

## 動作確認チェックリスト

```
【Day 5】
  [ ] Active Admin の認証設定が完了している（authenticate_user! / current_user）
  [ ] http://localhost:3000/admin でダッシュボードが表示される
  [ ] http://localhost:3000/admin/tags でタグ一覧が表示される
  [ ] http://localhost:3000/admin/categories でカテゴリ一覧が表示される
  [ ] http://localhost:3000/admin/users でユーザー一覧が表示される
  [ ] http://localhost:3000/admin/articles で記事一覧が表示される
  [ ] 各管理画面でレコードの作成・編集・削除ができる
```

---

## よくあるトラブルと対処

| 症状 | 原因 | 対処 |
|---|---|---|
| `undefined method 'authenticate_admin_user!'` | active_admin.rb の authentication_method が未変更 | `config.authentication_method = :authenticate_user!` に変更 |
| `Ransack needs XX attributes explicitly allowlisted` | モデルに `ransackable_attributes` が未定義 | 該当モデルに `ransackable_attributes` と `ransackable_associations` を追加 |
| `undefined method 'reset_password_token_cont'` | User モデルの `ransackable_attributes` に Devise カラムが不足 | `reset_password_token` 等を `ransackable_attributes` に追加 |
| ルーティングエラー（No route matches） | `rails generate controller` が不要なルートを自動追加した | `config/routes.rb` から自動追加された `get` ルートを削除 |
| Admin 画面にアクセスできない | コンテナ再起動が必要 | `docker compose restart app` を実行 |

---

## 次のステップ（Day 6〜7）

| Day | 作業内容 |
|---|---|
| Day 6 | Dify セットアップ・LLM API キー設定・ナレッジ作成 |
| Day 7 | Rails ↔ Dify API 連携実装（下書き自動生成） |
| Day 8 | 文体プリセット UI・参照資料選択 UI の実装 |

---

## Day 6: Dify セットアップ・LLM API 連携・下書き生成 UI

### Step 1: Dify に OpenAI API キーを設定

1. http://localhost:81 にアクセスしてログイン
2. 右上のアイコン →「設定」→「モデルプロバイダー」
3. 「OpenAI」を選択して API キーを入力・保存
4. 緑のチェックマークが表示されれば接続OK

### Step 2: Dify アプリの作成

1. 左メニューの「スタジオ」→「アプリを作成する」→「最初から作成」
2. 以下の設定で作成：
   - アプリタイプ: **チャットボット**
   - アプリ名: `cms-draft-generator`

### Step 3: プロンプトの設定

作成したアプリの「システムプロンプト」欄に以下を入力して保存：

```
あなたはブログ記事の執筆アシスタントです。
ユーザーからキーワードとテーマを受け取り、ブログ記事の下書きを日本語で作成してください。

【文体】: {{style}}

出力は記事本文のみとし、見出しや段落を含む構造化されたMarkdown形式で返してください。
前置きや説明は不要です。記事本文だけを返してください。
```

変数 `style` が自動認識されていることを確認する。

### Step 4: Dify アプリの動作テスト

1. 右側のプレビューエリアで `style` 変数に `くだけた口調` を入力
2. チャット欄に `テーマ・キーワード: Railsでブログを作る方法` と入力して送信
3. 日本語の下書きが生成されることを確認

### Step 5: API キーの取得

1. Dify アプリ画面で「公開する」ボタンを押して保存
2. 左メニューまたは画面上部の「API アクセス」をクリック
3. 「API キーを作成する」をクリック
4. 生成された API キーをコピーして手元に控える

### Step 6: Rails の環境変数・ネットワーク設定

#### `.env` に API キーを追加

```bash
code .env
```

```dotenv
POSTGRES_PASSWORD=cms_password_dev
POSTGRES_DB=rails_cms_development
DIFY_API_KEY=ここに取得したAPIキーを貼り付け
SECRET_KEY_BASE=（既存の値をそのまま）
```

#### `docker-compose.yml` を更新（Dify ネットワーク接続）

Rails コンテナと Dify コンテナは別ネットワークにいるため、接続できるよう設定する。

```bash
code docker-compose.yml
```

以下の内容に書き換えて保存：

```yaml
services:
  app:
    build: .
    command: bash -c "rm -f tmp/pids/server.pid && bundle exec rails server -b '0.0.0.0'"
    volumes:
      - .:/app
      - bundle_cache:/usr/local/bundle
    ports:
      - "3000:3000"
    env_file:
      - .env
    environment:
      DATABASE_URL: postgresql://postgres:${POSTGRES_PASSWORD}@db:5432/${POSTGRES_DB}
      RAILS_ENV: development
      DIFY_API_URL: http://docker-nginx-1/v1
      DIFY_API_KEY: ${DIFY_API_KEY}
    depends_on:
      db:
        condition: service_healthy
    networks:
      - rails_net
      - dify_net

  db:
    image: postgres:16-alpine
    volumes:
      - postgres_data:/var/lib/postgresql/data
    environment:
      POSTGRES_USER: postgres
      POSTGRES_PASSWORD: ${POSTGRES_PASSWORD}
      POSTGRES_DB: ${POSTGRES_DB}
    ports:
      - "5432:5432"
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U postgres"]
      interval: 5s
      timeout: 5s
      retries: 5
    networks:
      - rails_net

volumes:
  postgres_data:
  bundle_cache:

networks:
  rails_net:
    driver: bridge
  dify_net:
    external: true
    name: docker_default
```

> **注意**: `DIFY_API_URL` は `http://localhost/v1` ではなく  
> `http://docker-nginx-1/v1` を使う。  
> Rails コンテナから見ると `localhost` は Rails コンテナ自身を指すため。

再起動：

```bash
docker compose down
docker compose up -d
```

#### 接続確認

```bash
docker compose run --rm app curl -s -o /dev/null -w "%{http_code}" http://docker-nginx-1/v1/parameters
```

`401` が返れば接続OK（APIキーなしのため認証エラーになるのは正常）。

### Step 7: DifyService クラスの実装

```bash
code app/services/dify_service.rb
```

```ruby
class DifyService
  DIFY_API_URL = ENV.fetch("DIFY_API_URL", "http://docker-nginx-1/v1")
  DIFY_API_KEY = ENV.fetch("DIFY_API_KEY", "")

  def self.generate_draft(keywords:, style:)
    conn = Faraday.new(url: DIFY_API_URL) do |f|
      f.request :json
      f.response :json
      f.adapter Faraday.default_adapter
    end

    response = conn.post("/v1/chat-messages") do |req|
      req.headers["Authorization"] = "Bearer #{DIFY_API_KEY}"
      req.headers["Content-Type"] = "application/json"
      req.body = {
        inputs: { style: style },
        query: "テーマ・キーワード: #{keywords}",
        response_mode: "blocking",
        conversation_id: "",
        user: "cms-user"
      }.to_json
    end

    if response.success?
      response.body.dig("answer")
    else
      raise "Dify API Error: #{response.status} - #{response.body}"
    end
  end
end
```

#### `config/application.rb` に autoload_paths を追加

```bash
code config/application.rb
```

`config.generators.system_tests = nil` の下に追加：

```ruby
config.autoload_paths << Rails.root.join("app/services")
```

#### Rails コンソールで動作確認

```bash
docker compose run --rm app rails console
```

```ruby
result = DifyService.generate_draft(
  keywords: "Railsでブログを作る方法",
  style: "くだけた口調"
)
puts result
exit
```

日本語の下書きが表示されればOK。

### Step 8: コントローラーに generate_draft アクションを追加

```bash
code app/controllers/cms/articles_controller.rb
```

```ruby
class Cms::ArticlesController < ApplicationController
  before_action :authenticate_user!
  before_action :set_article, only: [:show, :edit, :update, :destroy]

  def index
    @articles = current_user.articles.order(created_at: :desc)
  end

  def show
  end

  def new
    @article = current_user.articles.build
  end

  def create
    @article = current_user.articles.build(article_params)
    if @article.save
      redirect_to cms_article_path(@article), notice: "記事を作成しました"
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @article.update(article_params)
      redirect_to cms_article_path(@article), notice: "記事を更新しました"
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @article.destroy
    redirect_to cms_articles_path, notice: "記事を削除しました"
  end

  def generate_draft
    keywords = params[:keywords]
    style = params[:style]
    draft = DifyService.generate_draft(keywords: keywords, style: style)
    render json: { draft: draft }
  rescue => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  private

  def set_article
    @article = current_user.articles.find(params[:id])
  end

  def article_params
    params.require(:article).permit(:title, :body, :status, :published_at,
                                    category_ids: [], tag_ids: [])
  end
end
```

### Step 9: ルーティングに generate_draft を追加

```bash
code config/routes.rb
```

```ruby
Rails.application.routes.draw do
  devise_for :users
  ActiveAdmin.routes(self)

  # CMS（編集者向け）
  namespace :cms do
    root to: "articles#index"
    resources :articles do
      collection do
        post :generate_draft
      end
    end
  end

  # 公開サイト（読者向け）
  root to: "public/articles#index"
  namespace :public do
    resources :articles, only: [:index, :show]
  end
end
```

### Step 10: 下書き生成 UI をフォームに追加

```bash
code app/views/cms/articles/_form.html.erb
```

```erb
<%= form_with model: [:cms, article] do |f| %>
  <% if article.errors.any? %>
    <div>
      <% article.errors.full_messages.each do |msg| %>
        <p style="color: red"><%= msg %></p>
      <% end %>
    </div>
  <% end %>

  <div>
    <%= f.label :title, "タイトル" %>
    <%= f.text_field :title, style: "width: 100%" %>
  </div>

  <div>
    <%= f.label :status, "ステータス" %>
    <%= f.select :status, Article.statuses.keys.map { |s| [s, s] } %>
  </div>

  <div>
    <%= f.label :published_at, "公開日時" %>
    <%= f.datetime_local_field :published_at %>
  </div>

  <%# AI下書き生成パネル %>
  <div style="border: 1px solid #ccc; padding: 16px; margin: 16px 0; background: #f9f9f9;">
    <h3>AI下書き生成</h3>
    <div>
      <label>キーワード・テーマ</label>
      <input type="text" id="draft-keywords" style="width: 100%" placeholder="例: Railsでブログを作る方法">
    </div>
    <div style="margin-top: 8px;">
      <label>文体</label>
      <select id="draft-style">
        <option value="くだけた口調">くだけた口調</option>
        <option value="ビジネス向け">ビジネス向け</option>
        <option value="テック解説">テック解説</option>
      </select>
    </div>
    <div style="margin-top: 8px;">
      <button type="button" id="generate-draft-btn">下書きを生成する</button>
      <span id="draft-loading" style="display:none;">生成中...</span>
    </div>
  </div>

  <div data-controller="editor">
    <%= f.label :body, "本文" %>
    <div id="editor-container"></div>
    <%= f.text_area :body, data: { editor_target: "textarea" } %>
  </div>

  <div>
    <%= f.submit "保存" %>
  </div>
<% end %>

<script>
document.addEventListener("DOMContentLoaded", function() {
  const btn = document.getElementById("generate-draft-btn");
  const loading = document.getElementById("draft-loading");

  btn.addEventListener("click", async function() {
    const keywords = document.getElementById("draft-keywords").value;
    const style = document.getElementById("draft-style").value;

    if (!keywords) {
      alert("キーワード・テーマを入力してください");
      return;
    }

    btn.disabled = true;
    loading.style.display = "inline";

    try {
      const response = await fetch("/cms/articles/generate_draft", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]').content
        },
        body: JSON.stringify({ keywords: keywords, style: style })
      });

      const data = await response.json();

      if (data.draft) {
        const editorInstance = window.Stimulus.getControllerForElementAndIdentifier(
          document.querySelector('[data-controller="editor"]'),
          "editor"
        );
        if (editorInstance && editorInstance.editor) {
          editorInstance.editor.setMarkdown(data.draft);
        }
      } else {
        alert("生成に失敗しました: " + (data.error || "不明なエラー"));
      }
    } catch(e) {
      alert("エラーが発生しました: " + e.message);
    } finally {
      btn.disabled = false;
      loading.style.display = "none";
    }
  });
});
</script>
```

---

## 動作確認チェックリスト

```
【Day 6】
  [ ] Dify に OpenAI API キーが設定されている（緑のチェックマーク）
  [ ] Dify に cms-draft-generator アプリが作成されている
  [ ] システムプロンプトに style 変数が設定されている
  [ ] Dify のプレビューで下書き生成が動作する
  [ ] .env に DIFY_API_KEY が設定されている
  [ ] docker-compose.yml に dify_net ネットワーク設定がある
  [ ] curl で 401 が返り Dify への接続が確認できている
  [ ] rails console で DifyService.generate_draft が動作する
  [ ] /cms/articles/new に AI下書き生成パネルが表示される
  [ ] キーワードと文体を入力して下書きが生成される
  [ ] 生成された下書きが TOAST UI Editor に反映される
  [ ] 下書きを編集・保存して Markdown がレンダリングされる
```

---

## よくあるトラブルと対処

| 症状 | 原因 | 対処 |
|---|---|---|
| `uninitialized constant DifyService` | autoload_paths が未設定 | `config/application.rb` に `config.autoload_paths << Rails.root.join("app/services")` を追加 |
| `Failed to fetch` | コンテナ再起動が必要 | `docker compose restart app` を実行 |
| `生成に失敗しました` | DIFY_API_KEY が未設定または誤り | `.env` の DIFY_API_KEY を確認 |
| Dify への接続エラー | ネットワーク設定の問題 | `docker-compose.yml` の `dify_net` 設定と `DIFY_API_URL` を確認 |
| `401` エラー | APIキーなしでアクセス（正常） | APIキーを Authorization ヘッダーに設定済みか確認 |
| ボタンを押しても何も起きない（F12を開くと動く） | Turbo（Hotwire）と `DOMContentLoaded` の干渉 | `_form.html.erb` の `DOMContentLoaded` を `turbo:load` に変更する（下記参照） |
| 記事一覧から記事を開くと内容が表示されない（リロードすると表示される） | Turbo と `DOMContentLoaded` の干渉 | `show.html.erb`（CMS・公開サイト両方）の `DOMContentLoaded` を `turbo:load` に変更する |
| 下書き生成がタイムアウトする | Faraday のデフォルトタイムアウト（60秒）を超えている | `DifyService` に `f.options.timeout = 120` を追加する（下記参照） |
| `gpt-4o-mini` で生成が返ってこない | モデルが重い処理に時間がかかる | Dify 管理画面でモデルを `gpt-4o` に変更する。開発中は `gpt-4o` が安定 |

### Turbo 対応（重要）

`_form.html.erb` の script タグは `DOMContentLoaded` ではなく `turbo:load` を使う必要がある。

```javascript
// ❌ 誤り（Turbo環境では動作しないことがある）
document.addEventListener("DOMContentLoaded", function() {

// ✅ 正しい
document.addEventListener("turbo:load", function() {
```

> **理由**: Rails 7 の Hotwire（Turbo）はページ遷移時に `DOMContentLoaded` を発火させない。  
> `turbo:load` を使うことで Turbo によるページ遷移後も正しく動作する。

### タイムアウト延長（重要）

`app/services/dify_service.rb` に以下を追加：

```ruby
conn = Faraday.new(url: DIFY_API_URL) do |f|
  f.request :json
  f.response :json
  f.options.timeout = 120      # 120秒に延長（デフォルト60秒）
  f.options.open_timeout = 10
  f.adapter Faraday.default_adapter
end
```

### OpenAI モデル選択の目安

| モデル | 速度 | 品質 | コスト | 推奨用途 |
|---|---|---|---|---|
| gpt-4o | 速い | 高い | 中程度 | 開発・本番どちらも推奨 |
| gpt-4o-mini | 遅いことがある | 中程度 | 安い | 本番で大量生成する場合 |
| gpt-4.1 | 普通 | 高い | 高い | 特に高品質が必要な場合 |

> 開発中は `gpt-4o` が速度・品質・コストのバランスが最も良い。

---

## 次のステップ（Day 7）

| Day | 作業内容 |
|---|---|
| Day 7 | Dify ナレッジ（RAG）作成・サンプル資料アップロード |
| Day 7 | Rails から参照資料を選択して下書き生成に組み込む |
| Day 8 | Active Admin でナレッジ管理画面を整備 |

---

# Rails CMS 実装ガイド Day 7

**対象**: Day 7（Dify ナレッジ（RAG）連携）  
**作成日**: 2026-05-20  
**更新日**: 2026-05-22（Day 9 追記）

---

## Day 7: Dify ナレッジ（RAG）連携

### Step 1: Dify ナレッジベースの作成

1. http://localhost:81 にアクセスしてログイン
2. 左メニューの「ナレッジ」→「ナレッジベースを作成」をクリック
3. 「テキストファイルをアップロード」を選択
4. 以下のサンプルファイル（`sample_knowledge.txt`）を作成してアップロード：

```
# Rails CMS 開発ガイドライン

## コーディング規約
- Rubyのコーディング規約はRuboCopに準拠する
- コントローラーはRESTfulな設計にする
- モデルにはバリデーションを必ず追加する

## デプロイ手順
1. git push origin main
2. docker compose build
3. docker compose up -d
4. rails db:migrate

## セキュリティポリシー
- パスワードは8文字以上必須
- APIキーは環境変数で管理する
- ログに個人情報を出力しない
```

5. インデックス方法: **高品質**
6. 埋め込みモデル: **text-embedding-3-small**（OpenAI）
7. 「保存して処理」をクリック
8. ステータスが「利用可能」になるまで待つ

### Step 2: アプリにナレッジを紐付け

1. 左メニューの「スタジオ」→「cms-draft-generator」を開く
2. 左側パネルの「コンテキスト」セクションで「+追加」をクリック
3. `cms-knowledge` を選択して追加
4. 「公開する」ボタンを押して設定を反映

### Step 3: Dify プレビューで RAG 動作確認

1. `cms-draft-generator` アプリのプレビューで以下を入力：
   - `style` 変数: `テック解説`
   - チャット欄: `Railsのデプロイ手順について教えて`
2. 回答にアップロードしたファイルの内容（`git push origin main` 等）が参照されているか確認
3. 回答の下に「参照ドキュメント」が表示されていればRAG動作OK

### Step 4: Dataset ID の確認

1. 左メニューの「ナレッジ」→ `cms-knowledge` を開く
2. ブラウザのアドレスバーの URL を確認
3. `http://localhost:81/datasets/xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx/documents` の形式
4. `datasets/` の後の文字列が Dataset ID

> この Dataset ID は将来的に複数ナレッジの選択機能を実装する際に使用する。

### Step 5: Rails から RAG を使った下書き生成の確認

http://localhost:3000/cms/articles/new にアクセスして：

- キーワード・テーマ: `デプロイ手順について`
- 文体: `テック解説`

で「下書きを生成する」ボタンを押して、ナレッジの内容が参照された下書きが生成されることを確認。

---

## 動作確認チェックリスト

```
【Day 7】
  [ ] Dify ナレッジベース（cms-knowledge）が作成されている
  [ ] サンプルファイルがアップロードされてステータスが「利用可能」
  [ ] cms-draft-generator アプリにナレッジが紐付けられている
  [ ] Dify プレビューでナレッジが参照された回答が生成される
  [ ] Rails から下書き生成時にナレッジの内容が参照される
```

---

## よくあるトラブルと対処

| 症状 | 原因 | 対処 |
|---|---|---|
| http://localhost:81 にアクセスできない | Dify の API コンテナが起動していない | `cd dify/docker && docker compose restart` を実行 |
| ナレッジが参照されない | アプリへのナレッジ紐付けが未反映 | Dify 管理画面で「公開する」ボタンを押して設定を反映 |
| RAG の内容が下書きに反映されない | ナレッジの紐付けが未設定 | `cms-draft-generator` の「コンテキスト」に `cms-knowledge` を追加 |
| ナレッジのインデックス化が失敗する | 埋め込みモデルの API キーが未設定 | Dify 管理画面でOpenAI の API キーを確認 |

---

## 次のステップ（Day 8）

| Day | 作業内容 |
|---|---|
| Day 8 | Active Admin でナレッジ管理画面を整備 |
| Day 8 | 複数ナレッジの選択 UI を CMS に追加 |
| Day 9 | 本番環境（Xserver VPS）へのデプロイ準備 |


---

# Rails CMS 実装ガイド Day 8

**対象**: Day 8（Active Admin ナレッジ管理画面 ＋ 複数ナレッジ選択 UI）  
**前提**: Day 7 チェックリスト全グリーン（RAG ナレッジ連携動作確認済み）  
**作成日**: 2026-05-21

---

## Day 8 の目標

| # | 作業内容 | 成果物 |
|---|---|---|
| 1 | Active Admin にナレッジ管理画面を追加 | 管理画面からDifyナレッジの登録・削除ができる |
| 2 | DifyService にナレッジ API 連携を追加 | Dify の Dataset 一覧取得・ファイルアップロード・削除 |
| 3 | 下書き生成フォームに参照資料選択 UI を追加 | 複数ナレッジを選択して下書き生成できる |

---

## Part 1: Active Admin ナレッジ管理画面

### Step 1: KnowledgeDocument モデルに ransackable 設定を追加

```bash
code app/models/knowledge_document.rb
```

以下の内容に書き換えて保存：

```ruby
class KnowledgeDocument < ApplicationRecord
  validates :name, presence: true
  validates :dify_dataset_id, presence: true

  def self.ransackable_attributes(auth_object = nil)
    ["created_at", "description", "dify_dataset_id", "dify_document_id",
     "file_name", "id", "name", "updated_at"]
  end

  def self.ransackable_associations(auth_object = nil)
    []
  end
end
```

### Step 2: DifyService にナレッジ API メソッドを追加

`app/services/dify_service.rb` を以下の内容に書き換えて保存：

```ruby
class DifyService
  DIFY_API_URL = ENV.fetch("DIFY_API_URL", "http://docker-nginx-1/v1")
  DIFY_API_KEY = ENV.fetch("DIFY_API_KEY", "")

  # ----------------------------------------
  # 下書き生成（既存）
  # ----------------------------------------
  def self.generate_draft(keywords:, style:, dataset_ids: [])
    conn = build_conn

    body = {
      inputs: { style: style },
      query: "テーマ・キーワード: \#{keywords}",
      response_mode: "blocking",
      conversation_id: "",
      user: "cms-user"
    }

    response = conn.post("/v1/chat-messages") do |req|
      req.headers["Authorization"] = "Bearer \#{DIFY_API_KEY}"
      req.headers["Content-Type"] = "application/json"
      req.body = body.to_json
    end

    if response.success?
      response.body.dig("answer")
    else
      raise "Dify API Error: \#{response.status} - \#{response.body}"
    end
  end

  # ----------------------------------------
  # ナレッジ（Dataset）一覧取得
  # ----------------------------------------
  def self.list_datasets
    conn = build_conn

    response = conn.get("/v1/datasets") do |req|
      req.headers["Authorization"] = "Bearer \#{ENV.fetch('DIFY_DATASET_API_KEY', DIFY_API_KEY)}"
      req.params["page"] = 1
      req.params["limit"] = 100
    end

    if response.success?
      response.body.dig("data") || []
    else
      raise "Dify API Error: \#{response.status} - \#{response.body}"
    end
  end

  # ----------------------------------------
  # ナレッジにファイルをアップロード
  # ----------------------------------------
  def self.upload_document(dataset_id:, file_path:, file_name:)
    require "net/http"
    require "uri"

    uri = URI.parse("\#{DIFY_API_URL}/datasets/\#{dataset_id}/document/create_by_file")
    http = Net::HTTP.new(uri.host, uri.port)

    request = Net::HTTP::Post.new(uri.request_uri)
    request["Authorization"] = "Bearer \#{ENV.fetch('DIFY_DATASET_API_KEY', DIFY_API_KEY)}"

    boundary = "----FormBoundary\#{SecureRandom.hex(8)}"
    request["Content-Type"] = "multipart/form-data; boundary=\#{boundary}"

    file_content = File.read(file_path)

    body = []
    body << "--\#{boundary}\r\n"
    body << "Content-Disposition: form-data; name=\"data\"\r\n\r\n"
    body << '{"indexing_technique":"high_quality","process_rule":{"mode":"automatic"}}' + "\r\n"
    body << "--\#{boundary}\r\n"
    body << "Content-Disposition: form-data; name=\"file\"; filename=\"\#{file_name}\"\r\n"
    body << "Content-Type: text/plain\r\n\r\n"
    body << file_content + "\r\n"
    body << "--\#{boundary}--\r\n"

    request.body = body.join

    response = http.request(request)
    result = JSON.parse(response.body)

    if response.code.to_i == 200
      result
    else
      raise "Dify Upload Error: \#{response.code} - \#{response.body}"
    end
  end

  # ----------------------------------------
  # ナレッジからドキュメントを削除
  # ----------------------------------------
  def self.delete_document(dataset_id:, document_id:)
    conn = build_conn

    response = conn.delete("/v1/datasets/\#{dataset_id}/documents/\#{document_id}") do |req|
      req.headers["Authorization"] = "Bearer \#{ENV.fetch('DIFY_DATASET_API_KEY', DIFY_API_KEY)}"
    end

    response.success?
  end

  private

  def self.build_conn
    Faraday.new(url: DIFY_API_URL) do |f|
      f.request :json
      f.response :json
      f.options.timeout = 120
      f.options.open_timeout = 10
      f.adapter Faraday.default_adapter
    end
  end
end
```

### Step 3: Dify ナレッジ API キーの取得

> **Dify 1.14 以降での取得場所**:
> 以前のバージョンとは場所が変わっているため注意。

1. http://localhost:81 にアクセスしてログイン
2. 左メニューの「**ナレッジ**」をクリック
3. ナレッジの**一覧ページ**（`cms-knowledge` が並んでいる画面）で止まる
4. その画面の**右上**に「**Service API**」ボタンを探す
5. クリックするとパネルが開くので「**API Key**」→「キーを作成」
6. 生成されたキーをコピー

> ❌ 個別ナレッジの詳細ページ右側ではなく、一覧ページ右上が正しい場所。

### Step 4: `.env` に DIFY_DATASET_API_KEY を追加

```bash
code .env
```

```dotenv
POSTGRES_PASSWORD=cms_password_dev
POSTGRES_DB=rails_cms_development
DIFY_API_KEY=（既存のアプリAPIキー）
DIFY_DATASET_API_KEY=ここにナレッジAPIキーを貼り付け
SECRET_KEY_BASE=（既存の値）
```

`docker-compose.yml` の environment にも追加：

```bash
code docker-compose.yml
```

`environment:` セクションに追加：

```yaml
environment:
  DATABASE_URL: postgresql://postgres:${POSTGRES_PASSWORD}@db:5432/${POSTGRES_DB}
  RAILS_ENV: development
  DIFY_API_URL: http://docker-nginx-1/v1
  DIFY_API_KEY: ${DIFY_API_KEY}
  DIFY_DATASET_API_KEY: ${DIFY_DATASET_API_KEY}   # ← 追加
```

再起動：

```bash
docker compose down
docker compose up -d
```

### Step 5: KnowledgeDocuments 用 Active Admin リソース生成

```bash
docker compose run --rm app rails generate active_admin:resource KnowledgeDocument
```

### Step 6: Active Admin のナレッジ管理画面をカスタマイズ

```bash
code app/admin/knowledge_documents.rb
```

以下の内容に書き換えて保存：

```ruby
ActiveAdmin.register KnowledgeDocument do
  permit_params :name, :description, :dify_dataset_id, :dify_document_id, :file_name

  menu label: "ナレッジ管理", priority: 5

  index do
    selectable_column
    id_column
    column :name
    column :description
    column :file_name
    column :dify_dataset_id
    column :created_at
    actions
  end

  filter :name
  filter :created_at

  show do
    attributes_table do
      row :id
      row :name
      row :description
      row :file_name
      row :dify_dataset_id
      row :dify_document_id
      row :created_at
      row :updated_at
    end
  end

  form do |f|
    f.inputs "ナレッジ情報" do
      f.input :name, label: "資料名"
      f.input :description, label: "説明", as: :text, input_html: { rows: 3 }
      f.input :dify_dataset_id, label: "Dify Dataset ID",
              hint: "Dify管理画面のナレッジURLから取得（例: 374e9f1c-...）"
    end
    f.actions
  end

  action_item :upload_file, only: :show do
    link_to "ファイルをアップロード",
            upload_file_admin_knowledge_document_path(resource),
            class: "button"
  end

  member_action :upload_file, method: [:get, :post] do
    @knowledge_document = KnowledgeDocument.find(params[:id])

    if request.post?
      uploaded_file = params[:file]

      if uploaded_file.blank?
        flash[:error] = "ファイルを選択してください"
        render :upload_file and return
      end

      begin
        tmp_path  = uploaded_file.tempfile.path
        file_name = uploaded_file.original_filename

        result = DifyService.upload_document(
          dataset_id: @knowledge_document.dify_dataset_id,
          file_path:  tmp_path,
          file_name:  file_name
        )

        @knowledge_document.update!(
          file_name:        file_name,
          dify_document_id: result.dig("document", "id") || result.dig("id")
        )

        redirect_to admin_knowledge_document_path(@knowledge_document),
                    notice: "「\#{file_name}」をアップロードしました"
      rescue => e
        flash[:error] = "アップロードに失敗しました: \#{e.message}"
        render :upload_file
      end
    end
  end

  action_item :delete_document, only: :show do
    if resource.dify_document_id.present?
      link_to "Difyからドキュメントを削除",
              delete_document_admin_knowledge_document_path(resource),
              method: :post,
              data: { confirm: "Difyからドキュメントを削除しますか？" },
              class: "button"
    end
  end

  member_action :delete_document, method: :post do
    @knowledge_document = KnowledgeDocument.find(params[:id])

    begin
      DifyService.delete_document(
        dataset_id:  @knowledge_document.dify_dataset_id,
        document_id: @knowledge_document.dify_document_id
      )
      @knowledge_document.update!(dify_document_id: nil, file_name: nil)
      redirect_to admin_knowledge_document_path(@knowledge_document),
                  notice: "Difyからドキュメントを削除しました"
    rescue => e
      redirect_to admin_knowledge_document_path(@knowledge_document),
                  alert: "削除に失敗しました: \#{e.message}"
    end
  end
end
```

### Step 7: ファイルアップロード用ビューの作成

```bash
mkdir -p app/views/admin/knowledge_documents
code app/views/admin/knowledge_documents/upload_file.html.erb
```

```erb
<div class="panel">
  <h3>ファイルアップロード - <%= @knowledge_document.name %></h3>
  <p>Dataset ID: <code><%= @knowledge_document.dify_dataset_id %></code></p>

  <%= form_tag upload_file_admin_knowledge_document_path(@knowledge_document),
               multipart: true, method: :post do %>
    <div class="panel_contents" style="padding: 16px;">
      <div>
        <label>アップロードするファイル（TXT / Markdown / PDF）</label><br>
        <%= file_field_tag :file, accept: ".txt,.md,.pdf" %>
      </div>
      <div style="margin-top: 16px;">
        <%= submit_tag "アップロード", class: "button" %>
        <%= link_to "キャンセル", admin_knowledge_document_path(@knowledge_document),
                    class: "button" %>
      </div>
    </div>
  <% end %>
</div>
```

### Step 8: コンテナ再起動（member_action のルート反映）

```bash
docker compose restart app
```

### Step 9: 既存の cms-knowledge を KnowledgeDocument に登録

1. http://localhost:3000/admin/knowledge_documents/new にアクセス
2. 以下の値を入力：
   - 資料名: `CMS開発ガイドライン`
   - 説明: `Rails CMS 開発時の規約・デプロイ手順・セキュリティポリシー`
   - Dify Dataset ID: `374e9f1c-8f0b-468c-b37b-82872352b275`
3. 「保存」をクリック

### Step 10: 動作確認

| URL | 確認内容 |
|---|---|
| http://localhost:3000/admin/knowledge_documents | ナレッジ一覧が表示される |
| 新規登録フォーム | Dataset ID を入力して保存できる |
| 詳細画面 | 「ファイルをアップロード」ボタンが表示される |
| ファイルアップロード | .txt / .md ファイルをアップロードして Dify に登録される |

---

## Part 2: 複数ナレッジ選択 UI

### Step 11: CMS コントローラーにナレッジ一覧を渡す

```bash
code app/controllers/cms/articles_controller.rb
```

以下の内容に書き換えて保存：

```ruby
class Cms::ArticlesController < ApplicationController
  before_action :authenticate_user!
  before_action :set_article, only: [:show, :edit, :update, :destroy]

  def index
    @articles = current_user.articles.order(created_at: :desc)
  end

  def show
  end

  def new
    @article = current_user.articles.build
    @knowledge_documents = KnowledgeDocument.all.order(:name)
  end

  def create
    @article = current_user.articles.build(article_params)
    if @article.save
      redirect_to cms_article_path(@article), notice: "記事を作成しました"
    else
      @knowledge_documents = KnowledgeDocument.all.order(:name)
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    @knowledge_documents = KnowledgeDocument.all.order(:name)
  end

  def update
    if @article.update(article_params)
      redirect_to cms_article_path(@article), notice: "記事を更新しました"
    else
      @knowledge_documents = KnowledgeDocument.all.order(:name)
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @article.destroy
    redirect_to cms_articles_path, notice: "記事を削除しました"
  end

  def generate_draft
    keywords    = params[:keywords]
    style       = params[:style]
    dataset_ids = params[:dataset_ids] || []

    draft = DifyService.generate_draft(
      keywords:    keywords,
      style:       style,
      dataset_ids: dataset_ids
    )
    render json: { draft: draft }
  rescue => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  private

  def set_article
    @article = current_user.articles.find(params[:id])
  end

  def article_params
    params.require(:article).permit(:title, :body, :status, :published_at,
                                    category_ids: [], tag_ids: [])
  end
end
```

### Step 12: フォームにナレッジ選択 UI を追加

```bash
code app/views/cms/articles/_form.html.erb
```

以下の内容に全て書き換えて保存：

```erb
<%= form_with model: [:cms, article] do |f| %>
  <% if article.errors.any? %>
    <div>
      <% article.errors.full_messages.each do |msg| %>
        <p style="color: red"><%= msg %></p>
      <% end %>
    </div>
  <% end %>

  <div>
    <%= f.label :title, "タイトル" %>
    <%= f.text_field :title, style: "width: 100%" %>
  </div>

  <div>
    <%= f.label :status, "ステータス" %>
    <%= f.select :status, Article.statuses.keys.map { |s| [s, s] } %>
  </div>

  <div>
    <%= f.label :published_at, "公開日時" %>
    <%= f.datetime_local_field :published_at %>
  </div>

  <%# AI下書き生成パネル %>
  <div style="border: 1px solid #ccc; padding: 16px; margin: 16px 0; background: #f9f9f9;">
    <h3>AI下書き生成</h3>

    <div>
      <label>キーワード・テーマ</label>
      <input type="text" id="draft-keywords" style="width: 100%"
             placeholder="例: Railsでブログを作る方法">
    </div>

    <div style="margin-top: 8px;">
      <label>文体</label>
      <select id="draft-style">
        <option value="くだけた口調">くだけた口調</option>
        <option value="ビジネス向け">ビジネス向け</option>
        <option value="テック解説">テック解説</option>
      </select>
    </div>

    <%# 参照資料選択（KnowledgeDocument が登録されている場合のみ表示）%>
    <% if defined?(@knowledge_documents) && @knowledge_documents.any? %>
      <div style="margin-top: 8px;">
        <label>参照する資料（複数選択可）</label>
        <div style="border: 1px solid #ddd; padding: 8px; background: white;
                    max-height: 150px; overflow-y: auto;">
          <% @knowledge_documents.each do |doc| %>
            <label style="display: block; margin: 4px 0;">
              <input type="checkbox"
                     class="knowledge-checkbox"
                     value="<%= doc.dify_dataset_id %>"
                     data-name="<%= doc.name %>">
              <%= doc.name %>
              <% if doc.description.present? %>
                <span style="color: #888; font-size: 0.85em;">
                  （<%= doc.description %>）
                </span>
              <% end %>
            </label>
          <% end %>
        </div>
        <p style="font-size: 0.85em; color: #666; margin-top: 4px;">
          ※ 選択した資料の内容を参照して下書きを生成します
        </p>
      </div>
    <% end %>

    <div style="margin-top: 8px;">
      <button type="button" id="generate-draft-btn">下書きを生成する</button>
      <span id="draft-loading" style="display:none;">生成中...</span>
    </div>
  </div>

  <div data-controller="editor">
    <%= f.label :body, "本文" %>
    <div id="editor-container"></div>
    <%= f.text_area :body, data: { editor_target: "textarea" } %>
  </div>

  <div>
    <%= f.submit "保存" %>
  </div>
<% end %>

<script>
document.addEventListener("turbo:load", function() {
  const btn     = document.getElementById("generate-draft-btn");
  const loading = document.getElementById("draft-loading");

  if (!btn) return;

  btn.addEventListener("click", async function() {
    const keywords = document.getElementById("draft-keywords").value;
    const style    = document.getElementById("draft-style").value;

    const checkedBoxes = document.querySelectorAll(".knowledge-checkbox:checked");
    const datasetIds   = Array.from(checkedBoxes).map(cb => cb.value);

    if (!keywords) {
      alert("キーワード・テーマを入力してください");
      return;
    }

    btn.disabled = true;
    loading.style.display = "inline";

    try {
      const response = await fetch("/cms/articles/generate_draft", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]').content
        },
        body: JSON.stringify({
          keywords:    keywords,
          style:       style,
          dataset_ids: datasetIds
        })
      });

      const data = await response.json();

      if (data.draft) {
        const editorEl = document.querySelector('[data-controller="editor"]');
        const editorInstance = window.Stimulus.getControllerForElementAndIdentifier(
          editorEl, "editor"
        );
        if (editorInstance && editorInstance.editor) {
          editorInstance.editor.setMarkdown(data.draft);
        }
      } else {
        alert("生成に失敗しました: " + (data.error || "不明なエラー"));
      }
    } catch(e) {
      alert("エラーが発生しました: " + e.message);
    } finally {
      btn.disabled = false;
      loading.style.display = "none";
    }
  });
});
</script>
```

### Step 13: コンテナ再起動して動作確認

```bash
docker compose restart app
```

---

## 動作確認チェックリスト

```
【Part 1: Active Admin ナレッジ管理画面】
  [ ] http://localhost:3000/admin/knowledge_documents でナレッジ一覧が表示される
  [ ] 新規登録フォームで資料名・説明・Dataset ID を入力して保存できる
  [ ] 詳細画面に「ファイルをアップロード」ボタンが表示される
  [ ] .txt / .md ファイルをアップロードして「アップロードしました」と表示される
  [ ] アップロード後に dify_document_id と file_name が更新されている
  [ ] 「Difyからドキュメントを削除」でドキュメントが削除される

【Part 2: 複数ナレッジ選択 UI】
  [ ] http://localhost:3000/cms/articles/new に「参照する資料」チェックボックスが表示される
  [ ] KnowledgeDocument が未登録の場合はチェックボックスが表示されない
  [ ] チェックボックスで複数選択できる
  [ ] キーワード・文体・資料を選択して下書き生成ボタンを押すと下書きが生成される
  [ ] 生成された下書きが TOAST UI Editor に反映される
  [ ] 編集画面（edit）でも同様に動作する
  [ ] 複数ナレッジを横断した内容が下書きに反映される
```

---

## よくあるトラブルと対処

| 症状 | 原因 | 対処 |
|---|---|---|
| `No route matches` (upload_file) | Active Admin の member_action が未反映 | `docker compose restart app` を実行 |
| ファイルアップロードで 401 エラー | `DIFY_DATASET_API_KEY` が未設定 | `.env` に `DIFY_DATASET_API_KEY` を追加して再起動 |
| ファイルアップロードで 404 エラー | Dataset ID が誤り | Dify 管理画面の URL から Dataset ID を再確認 |
| チェックボックスが表示されない | `@knowledge_documents` が空 | admin 画面でナレッジを先に登録する |
| 下書き生成で資料の内容が反映されない | Dify アプリへのナレッジ紐付けが未設定 | Dify 管理画面 → cms-draft-generator → コンテキスト → ナレッジを追加 |
| `uninitialized constant KnowledgeDocument` | autoload_paths の問題 | `docker compose restart app` を実行 |
| Service API ボタンが見つからない | Dify 1.14 以降は場所が変更済み | ナレッジ一覧ページ（個別ナレッジに入る前）の右上を確認 |

---

## 補足: dataset_ids を Dify API に渡す方法（将来の拡張）

現在の実装では、Dify のチャットアプリに対してナレッジは **アプリ側で紐付け済み** の状態で動作しています。
チェックボックスで選択された `dataset_ids` は `generate_draft` に渡されますが、
現状は Dify アプリ側で紐付け済みのナレッジが使われます。

将来的に「リクエストごとに動的にナレッジを切り替える」場合は、
Dify の `retrieval_model` パラメータや複数 Dataset のクエリ API を利用する必要があります。
PoC としては現状の実装で十分に動作します。

---

## 次のステップ（Day 9〜）

| Day | 作業内容 |
|---|---|
| Day 9 | 公開サイトのデザイン整備（Tailwind CSS CDN）・CMS UI 改善 |
| Day 10 | 本番環境（Xserver VPS）へのデプロイ準備・Nginx 設定 |


---

# Rails CMS LLM-RAG 実装ガイド Day 9

**対象**: Day 9（公開サイト デザイン整備）  
**テーマ**: テック系ブログ風（ダークアクセント・コード表示映え）  
**前提**: Day 8 チェックリスト全グリーン  
**作成日**: 2026-05-22

---

## Day 9 の目標

| # | 作業内容 | 成果物 |
|---|---|---|
| 1 | アプリ全体のレイアウト（ヘッダー・フッター）整備 | テック系デザインの共通レイアウト |
| 2 | 公開サイト 記事一覧ページのデザイン | カード型レイアウトの記事一覧 |
| 3 | 公開サイト 記事詳細ページのデザイン | コード表示映えする記事本文エリア |
| 4 | CMS ナビゲーション整備 | ログイン後の操作性改善 |

---

## デザイン方針

| 項目 | 内容 |
|---|---|
| カラーパレット | ベース: `#0f1117`（ほぼ黒）、サーフェス: `#1a1d27`、アクセント: `#00d4aa`（ティール） |
| フォント | 見出し: `JetBrains Mono`（コード感）、本文: `Noto Sans JP` |
| レイアウト | 中央寄せ・最大幅 `860px`・余白を広めに取る |
| コードブロック | ダーク背景・左ボーダーアクセント・等幅フォント |
| アクセント要素 | タグ・カテゴリにティールのバッジ |

---

## Step 1: Tailwind CSS CDN と Google Fonts の設定

`app/views/layouts/application.html.erb` を編集して、Tailwind CDN・Google Fonts・カスタム CSS を追加します。

```bash
code app/views/layouts/application.html.erb
```

以下の内容に全て書き換えて保存：

```erb
<!DOCTYPE html>
<html lang="ja">
  <head>
    <title><%= content_for(:title) || "Akira's Tech Memo" %></title>
    <meta name="viewport" content="width=device-width,initial-scale=1">
    <%= csrf_meta_tags %>
    <%= csp_meta_tag %>
    <%= yield :head %>

    <%# Google Fonts %>
    <link rel="preconnect" href="https://fonts.googleapis.com">
    <link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
    <link href="https://fonts.googleapis.com/css2?family=JetBrains+Mono:wght@400;700&family=Noto+Sans+JP:wght@400;500;700&display=swap" rel="stylesheet">

    <%# Tailwind CSS CDN %>
    <script src="https://cdn.tailwindcss.com"></script>
    <script>
      tailwind.config = {
        theme: {
          extend: {
            colors: {
              base:    "#0f1117",
              surface: "#1a1d27",
              border:  "#2a2d3a",
              accent:  "#00d4aa",
              "accent-dim": "#00a887",
              muted:   "#6b7280",
              body:    "#c9d1d9",
            },
            fontFamily: {
              mono: ["JetBrains Mono", "monospace"],
              sans: ["Noto Sans JP", "sans-serif"],
            },
          }
        }
      }
    </script>

    <%# TOAST UI Editor %>
    <link rel="stylesheet" href="https://uicdn.toast.com/editor/latest/toastui-editor.min.css">
    <script src="https://uicdn.toast.com/editor/latest/toastui-editor-all.min.js"></script>

    <%# カスタムCSS（記事本文のMarkdownスタイル） %>
    <style>
      body {
        background-color: #0f1117;
        color: #c9d1d9;
        font-family: "Noto Sans JP", sans-serif;
      }

      /* 記事本文 Markdown スタイル */
      .prose-tech h1, .prose-tech h2, .prose-tech h3 {
        color: #e6edf3;
        font-family: "JetBrains Mono", monospace;
        font-weight: 700;
        margin-top: 2rem;
        margin-bottom: 1rem;
        padding-bottom: 0.3rem;
        border-bottom: 1px solid #2a2d3a;
      }
      .prose-tech h1 { font-size: 1.75rem; }
      .prose-tech h2 { font-size: 1.4rem; }
      .prose-tech h3 { font-size: 1.15rem; border-bottom: none; }

      .prose-tech p {
        line-height: 1.85;
        margin-bottom: 1.25rem;
        color: #c9d1d9;
      }

      .prose-tech a {
        color: #00d4aa;
        text-decoration: underline;
        text-decoration-color: #00d4aa44;
      }
      .prose-tech a:hover { text-decoration-color: #00d4aa; }

      .prose-tech code {
        font-family: "JetBrains Mono", monospace;
        font-size: 0.875rem;
        background: #1a1d27;
        color: #00d4aa;
        padding: 0.15rem 0.4rem;
        border-radius: 4px;
        border: 1px solid #2a2d3a;
      }

      .prose-tech pre {
        background: #161b22;
        border: 1px solid #2a2d3a;
        border-left: 3px solid #00d4aa;
        border-radius: 6px;
        padding: 1.25rem;
        overflow-x: auto;
        margin: 1.5rem 0;
      }
      .prose-tech pre code {
        background: none;
        border: none;
        color: #c9d1d9;
        padding: 0;
        font-size: 0.875rem;
      }

      .prose-tech blockquote {
        border-left: 3px solid #00d4aa;
        padding-left: 1rem;
        color: #8b949e;
        font-style: italic;
        margin: 1.5rem 0;
      }

      .prose-tech ul, .prose-tech ol {
        padding-left: 1.5rem;
        margin-bottom: 1.25rem;
        color: #c9d1d9;
      }
      .prose-tech li { margin-bottom: 0.4rem; line-height: 1.75; }

      .prose-tech table {
        width: 100%;
        border-collapse: collapse;
        margin: 1.5rem 0;
        font-size: 0.9rem;
      }
      .prose-tech th {
        background: #1a1d27;
        color: #00d4aa;
        font-family: "JetBrains Mono", monospace;
        padding: 0.6rem 1rem;
        border: 1px solid #2a2d3a;
        text-align: left;
        font-size: 0.8rem;
        letter-spacing: 0.05em;
      }
      .prose-tech td {
        padding: 0.6rem 1rem;
        border: 1px solid #2a2d3a;
        color: #c9d1d9;
      }
      .prose-tech tr:hover td { background: #1a1d2744; }

      /* TOAST UI Viewer のダーク対応 */
      .toastui-editor-contents {
        color: #c9d1d9 !important;
        font-family: "Noto Sans JP", sans-serif !important;
      }
      .toastui-editor-ww-container {
        background: transparent !important;
      }
    </style>

    <%= javascript_importmap_tags %>
  </head>

  <body class="min-h-screen bg-base text-body font-sans">

    <%# ヘッダー（公開サイト・CMS共通） %>
    <header class="border-b border-border bg-surface sticky top-0 z-50">
      <div class="max-w-5xl mx-auto px-6 h-14 flex items-center justify-between">
        <a href="/" class="font-mono font-bold text-accent text-lg tracking-tight hover:opacity-80 transition">
          &gt; Akira's Tech Memo
        </a>
        <nav class="flex items-center gap-6 text-sm">
          <a href="/" class="text-muted hover:text-body transition">記事一覧</a>
          <% if user_signed_in? %>
            <a href="/cms/articles" class="text-muted hover:text-body transition">CMS</a>
            <a href="/admin" class="text-muted hover:text-body transition">管理</a>
            <%= link_to "ログアウト", destroy_user_session_path,
                data: { turbo_method: :delete },
                class: "text-muted hover:text-body transition" %>
          <% else %>
            <a href="/users/sign_in"
               class="px-4 py-1.5 bg-accent text-base font-mono text-sm font-bold rounded hover:bg-accent-dim transition">
              ログイン
            </a>
          <% end %>
        </nav>
      </div>
    </header>

    <%# フラッシュメッセージ %>
    <% if notice %>
      <div class="bg-accent/10 border-b border-accent/30 text-accent text-sm px-6 py-2.5 text-center">
        <%= notice %>
      </div>
    <% end %>
    <% if alert %>
      <div class="bg-red-900/20 border-b border-red-700/30 text-red-400 text-sm px-6 py-2.5 text-center">
        <%= alert %>
      </div>
    <% end %>

    <%# メインコンテンツ %>
    <main class="max-w-5xl mx-auto px-6 py-10">
      <%= yield %>
    </main>

    <%# フッター %>
    <footer class="border-t border-border mt-20 py-8">
      <div class="max-w-5xl mx-auto px-6 text-center text-muted text-sm font-mono">
        <span class="text-accent">$</span> Akira's Tech Memo — Powered by Rails + Dify
      </div>
    </footer>

  </body>
</html>
```

---

## Step 2: 公開サイト 記事一覧ページのデザイン

```bash
code app/views/public/articles/index.html.erb
```

以下の内容に書き換えて保存：

```erb
<%# ヒーローエリア %>
<div class="mb-12">
  <div class="font-mono text-accent text-sm mb-2 tracking-widest">// LATEST POSTS</div>
  <h1 class="text-3xl font-mono font-bold text-white mb-4">記事一覧</h1>

  <%# 検索フォーム %>
  <form action="/public/articles" method="get" class="flex gap-2 max-w-lg">
    <div class="flex-1 relative">
      <span class="absolute left-3 top-1/2 -translate-y-1/2 font-mono text-accent text-sm">$</span>
      <input type="text" name="q" value="<%= params[:q] %>"
             placeholder="キーワードで検索..."
             class="w-full bg-surface border border-border rounded px-3 py-2 pl-8 text-sm text-body
                    placeholder-muted focus:outline-none focus:border-accent transition font-mono">
    </div>
    <button type="submit"
            class="px-4 py-2 bg-accent text-base font-mono text-sm font-bold rounded
                   hover:bg-accent-dim transition">
      検索
    </button>
    <% if params[:q].present? %>
      <a href="/public/articles"
         class="px-4 py-2 border border-border text-muted font-mono text-sm rounded hover:border-accent transition">
        クリア
      </a>
    <% end %>
  </form>

  <% if params[:q].present? %>
    <p class="mt-3 text-sm text-muted font-mono">
      "<span class="text-accent"><%= params[:q] %></span>" の検索結果:
      <span class="text-body"><%= @articles.total_count rescue @articles.count %> 件</span>
    </p>
  <% end %>
</div>

<%# 記事カード一覧 %>
<% if @articles.empty? %>
  <div class="text-center py-20 text-muted">
    <div class="font-mono text-4xl mb-4 text-border">{ }</div>
    <p class="font-mono">記事が見つかりませんでした</p>
  </div>
<% else %>
  <div class="space-y-4">
    <% @articles.each do |article| %>
      <article class="group bg-surface border border-border rounded-lg p-6
                      hover:border-accent/50 transition-all duration-200
                      hover:shadow-lg hover:shadow-accent/5">
        <div class="flex items-start justify-between gap-4">
          <div class="flex-1 min-w-0">
            <%# 公開日 %>
            <div class="font-mono text-xs text-muted mb-2">
              <span class="text-accent">></span>
              <%= article.published_at&.strftime("%Y-%m-%d") || article.created_at.strftime("%Y-%m-%d") %>
            </div>

            <%# タイトル %>
            <h2 class="text-lg font-bold text-white mb-2 group-hover:text-accent transition leading-snug">
              <%= link_to article.title, public_article_path(article), class: "hover:underline" %>
            </h2>

            <%# 本文プレビュー %>
            <p class="text-sm text-muted line-clamp-2 leading-relaxed">
              <%= truncate(article.body.gsub(/[#*`>\-\[\]()!]/, '').strip, length: 120) %>
            </p>
          </div>

          <%# 矢印アイコン %>
          <div class="text-border group-hover:text-accent transition font-mono text-xl shrink-0 mt-1">
            →
          </div>
        </div>

        <%# タグ・カテゴリ %>
        <% if article.tags.any? || article.categories.any? %>
          <div class="mt-4 flex flex-wrap gap-2">
            <% article.categories.each do |cat| %>
              <span class="px-2 py-0.5 bg-accent/10 text-accent border border-accent/20
                           font-mono text-xs rounded">
                <%= cat.name %>
              </span>
            <% end %>
            <% article.tags.each do |tag| %>
              <span class="px-2 py-0.5 bg-border/50 text-muted border border-border
                           font-mono text-xs rounded">
                #<%= tag.name %>
              </span>
            <% end %>
          </div>
        <% end %>
      </article>
    <% end %>
  </div>

  <%# ページネーション %>
  <% if @articles.respond_to?(:total_pages) && @articles.total_pages > 1 %>
    <div class="mt-10 flex justify-center items-center gap-2 font-mono text-sm">
      <% if @articles.prev_page %>
        <%= link_to "← prev", public_articles_path(page: @articles.prev_page, q: params[:q]),
            class: "px-4 py-2 border border-border text-muted rounded hover:border-accent hover:text-accent transition" %>
      <% end %>

      <span class="px-4 py-2 text-muted">
        <span class="text-accent"><%= @articles.current_page %></span>
        / <%= @articles.total_pages %>
      </span>

      <% if @articles.next_page %>
        <%= link_to "next →", public_articles_path(page: @articles.next_page, q: params[:q]),
            class: "px-4 py-2 border border-border text-muted rounded hover:border-accent hover:text-accent transition" %>
      <% end %>
    </div>
  <% end %>
<% end %>
```

---

## Step 3: 公開サイト 記事詳細ページのデザイン

```bash
code app/views/public/articles/show.html.erb
```

以下の内容に書き換えて保存：

```erb
<%# パンくずリスト %>
<nav class="font-mono text-xs text-muted mb-8 flex items-center gap-2">
  <%= link_to "~/", public_articles_path, class: "text-accent hover:underline" %>
  <span>/</span>
  <span class="text-body truncate"><%= @article.title %></span>
</nav>

<%# 記事ヘッダー %>
<header class="mb-10 pb-8 border-b border-border">
  <%# メタ情報 %>
  <div class="font-mono text-xs text-muted mb-4 flex items-center gap-4">
    <span>
      <span class="text-accent">$</span>
      date: <%= @article.published_at&.strftime("%Y-%m-%d") || @article.created_at.strftime("%Y-%m-%d") %>
    </span>
    <% if @article.user %>
      <span>
        <span class="text-accent">$</span>
        author: <%= @article.user.name %>
      </span>
    <% end %>
  </div>

  <%# タイトル %>
  <h1 class="text-3xl font-mono font-bold text-white leading-tight mb-6">
    <%= @article.title %>
  </h1>

  <%# タグ・カテゴリ %>
  <% if @article.tags.any? || @article.categories.any? %>
    <div class="flex flex-wrap gap-2">
      <% @article.categories.each do |cat| %>
        <span class="px-3 py-1 bg-accent/10 text-accent border border-accent/20 font-mono text-xs rounded">
          <%= cat.name %>
        </span>
      <% end %>
      <% @article.tags.each do |tag| %>
        <span class="px-3 py-1 bg-border/50 text-muted border border-border font-mono text-xs rounded">
          #<%= tag.name %>
        </span>
      <% end %>
    </div>
  <% end %>
</header>

<%# 記事本文（TOAST UI Viewer） %>
<div class="prose-tech" id="article-viewer"></div>

<script>
document.addEventListener("turbo:load", function() {
  const el = document.getElementById("article-viewer");
  if (!el || typeof toastui === "undefined") return;

  toastui.Editor.factory({
    el: el,
    viewer: true,
    initialValue: <%= raw @article.body.to_json %>
  });
});
</script>

<%# 記事フッター %>
<footer class="mt-16 pt-8 border-t border-border">
  <div class="flex items-center justify-between">
    <%= link_to "← 記事一覧に戻る", public_articles_path,
        class: "font-mono text-sm text-muted hover:text-accent transition flex items-center gap-2" %>

    <div class="font-mono text-xs text-border">
      // end of post
    </div>
  </div>
</footer>
```

---

## Step 4: CMS ナビゲーション整備

CMS画面（記事一覧・作成・編集）にも最低限のスタイルを当てます。

### 4-1: CMS 記事一覧

```bash
code app/views/cms/articles/index.html.erb
```

以下の内容に書き換えて保存：

```erb
<div class="flex items-center justify-between mb-8">
  <div>
    <div class="font-mono text-accent text-xs mb-1 tracking-widest">// CMS</div>
    <h1 class="text-2xl font-mono font-bold text-white">記事管理</h1>
  </div>
  <%= link_to "+ 新規作成", new_cms_article_path,
      class: "px-4 py-2 bg-accent text-base font-mono text-sm font-bold rounded hover:bg-accent-dim transition" %>
</div>

<% if @articles.empty? %>
  <div class="text-center py-20 text-muted">
    <div class="font-mono text-4xl mb-4 text-border">{ }</div>
    <p class="font-mono text-sm">記事がありません</p>
  </div>
<% else %>
  <div class="bg-surface border border-border rounded-lg overflow-hidden">
    <table class="w-full text-sm">
      <thead>
        <tr class="border-b border-border">
          <th class="text-left px-5 py-3 font-mono text-xs text-accent tracking-wider">TITLE</th>
          <th class="text-left px-5 py-3 font-mono text-xs text-accent tracking-wider w-28">STATUS</th>
          <th class="text-left px-5 py-3 font-mono text-xs text-accent tracking-wider w-32">DATE</th>
          <th class="px-5 py-3 w-36"></th>
        </tr>
      </thead>
      <tbody>
        <% @articles.each do |article| %>
          <tr class="border-b border-border last:border-0 hover:bg-border/20 transition">
            <td class="px-5 py-3.5 text-body font-medium">
              <%= link_to article.title, cms_article_path(article),
                  class: "hover:text-accent transition" %>
            </td>
            <td class="px-5 py-3.5">
              <span class="px-2 py-0.5 font-mono text-xs rounded border
                <%= case article.status
                    when 'published' then 'bg-accent/10 text-accent border-accent/20'
                    when 'draft'     then 'bg-yellow-900/20 text-yellow-400 border-yellow-700/30'
                    else              'bg-border/50 text-muted border-border'
                    end %>">
                <%= article.status %>
              </span>
            </td>
            <td class="px-5 py-3.5 font-mono text-xs text-muted">
              <%= article.created_at.strftime("%Y-%m-%d") %>
            </td>
            <td class="px-5 py-3.5">
              <div class="flex items-center justify-end gap-3 font-mono text-xs">
                <%= link_to "edit", edit_cms_article_path(article),
                    class: "text-muted hover:text-accent transition" %>
                <%= link_to "del", cms_article_path(article),
                    data: { turbo_method: :delete, turbo_confirm: "削除しますか？" },
                    class: "text-muted hover:text-red-400 transition" %>
              </div>
            </td>
          </tr>
        <% end %>
      </tbody>
    </table>
  </div>
<% end %>
```

### 4-2: CMS 記事詳細

```bash
code app/views/cms/articles/show.html.erb
```

以下の内容に書き換えて保存：

```erb
<nav class="font-mono text-xs text-muted mb-8 flex items-center gap-2">
  <%= link_to "~/cms", cms_articles_path, class: "text-accent hover:underline" %>
  <span>/</span>
  <span class="text-body truncate"><%= @article.title %></span>
</nav>

<div class="flex items-start justify-between mb-8 gap-4">
  <div>
    <div class="font-mono text-xs text-muted mb-2">
      <span class="text-accent">$</span>
      status:
      <span class="<%= @article.published? ? 'text-accent' : 'text-yellow-400' %>">
        <%= @article.status %>
      </span>
      <span class="ml-4">date: <%= @article.created_at.strftime("%Y-%m-%d") %></span>
    </div>
    <h1 class="text-2xl font-mono font-bold text-white"><%= @article.title %></h1>
  </div>
  <div class="flex gap-2 shrink-0">
    <%= link_to "編集", edit_cms_article_path(@article),
        class: "px-4 py-2 bg-accent text-base font-mono text-sm font-bold rounded hover:bg-accent-dim transition" %>
    <%= link_to "削除", cms_article_path(@article),
        data: { turbo_method: :delete, turbo_confirm: "削除しますか？" },
        class: "px-4 py-2 border border-red-700/50 text-red-400 font-mono text-sm rounded hover:bg-red-900/20 transition" %>
  </div>
</div>

<div class="bg-surface border border-border rounded-lg p-6">
  <div class="prose-tech" id="viewer"></div>
</div>

<script>
document.addEventListener("turbo:load", function() {
  const el = document.getElementById("viewer");
  if (!el || typeof toastui === "undefined") return;

  toastui.Editor.factory({
    el: el,
    viewer: true,
    initialValue: <%= raw @article.body.to_json %>
  });
});
</script>

<div class="mt-6">
  <%= link_to "← 一覧に戻る", cms_articles_path,
      class: "font-mono text-sm text-muted hover:text-accent transition" %>
</div>
```

### 4-3: CMS new / edit ページのタイトル

```bash
code app/views/cms/articles/new.html.erb
```

```erb
<div class="mb-8">
  <div class="font-mono text-accent text-xs mb-1 tracking-widest">// CMS</div>
  <h1 class="text-2xl font-mono font-bold text-white">新規記事作成</h1>
</div>

<div class="bg-surface border border-border rounded-lg p-6">
  <%= render "form", article: @article %>
</div>

<div class="mt-6">
  <%= link_to "← 一覧に戻る", cms_articles_path,
      class: "font-mono text-sm text-muted hover:text-accent transition" %>
</div>
```

```bash
code app/views/cms/articles/edit.html.erb
```

```erb
<div class="mb-8">
  <div class="font-mono text-accent text-xs mb-1 tracking-widest">// CMS</div>
  <h1 class="text-2xl font-mono font-bold text-white">記事編集</h1>
</div>

<div class="bg-surface border border-border rounded-lg p-6">
  <%= render "form", article: @article %>
</div>

<div class="mt-6">
  <%= link_to "← 一覧に戻る", cms_articles_path,
      class: "font-mono text-sm text-muted hover:text-accent transition" %>
</div>
```

---

## Step 5: Devise ログイン画面のスタイル調整

Devise のビューを生成してスタイルを当てます。

```bash
docker compose run --rm app rails generate devise:views users
```

```bash
code app/views/users/sessions/new.html.erb
```

以下の内容に書き換えて保存：

```erb
<div class="min-h-[70vh] flex items-center justify-center">
  <div class="w-full max-w-sm">
    <div class="text-center mb-8">
      <div class="font-mono text-accent text-2xl font-bold mb-1">&gt; Akira's Tech Memo</div>
      <p class="font-mono text-xs text-muted">// editor login</p>
    </div>

    <div class="bg-surface border border-border rounded-lg p-8">
      <%= form_for(resource, as: resource_name, url: session_path(resource_name)) do |f| %>
        <div class="mb-5">
          <label class="font-mono text-xs text-accent block mb-2">EMAIL</label>
          <%= f.email_field :email, autofocus: true, autocomplete: "email",
              class: "w-full bg-base border border-border rounded px-3 py-2.5 text-sm text-body
                      font-mono focus:outline-none focus:border-accent transition" %>
        </div>

        <div class="mb-6">
          <label class="font-mono text-xs text-accent block mb-2">PASSWORD</label>
          <%= f.password_field :password, autocomplete: "current-password",
              class: "w-full bg-base border border-border rounded px-3 py-2.5 text-sm text-body
                      font-mono focus:outline-none focus:border-accent transition" %>
        </div>

        <div class="mb-6 flex items-center gap-2">
          <%= f.check_box :remember_me,
              class: "accent-[#00d4aa]" %>
          <label class="font-mono text-xs text-muted">ログイン状態を保持する</label>
        </div>

        <%= f.submit "ログイン",
            class: "w-full py-2.5 bg-accent text-base font-mono text-sm font-bold rounded
                    hover:bg-accent-dim transition cursor-pointer" %>
      <% end %>
    </div>
  </div>
</div>
```

---

## Step 6: コンテナ再起動して動作確認

```bash
docker compose restart app
```

---

## 動作確認チェックリスト

```
【Step 1: レイアウト】
  [ ] ヘッダーにサイト名「> Akira's Tech Memo」が表示される
  [ ] ログイン前はヘッダー右上に「ログイン」ボタンが表示される
  [ ] ログイン後はヘッダーに「CMS」「管理」「ログアウト」が表示される
  [ ] フッターが表示される
  [ ] 全体がダーク背景（#0f1117）になっている

【Step 2: 公開サイト 記事一覧】
  [ ] http://localhost:3000 でカード型の記事一覧が表示される
  [ ] 記事カードにホバーするとティールのボーダーに変わる
  [ ] 検索フォームが「$ 」プレフィックス付きで表示される
  [ ] 検索結果件数が表示される
  [ ] ページネーションが「prev / next」形式で表示される

【Step 3: 公開サイト 記事詳細】
  [ ] パンくずリストが表示される
  [ ] タイトルが JetBrains Mono フォントで表示される
  [ ] 記事本文のコードブロックにティールの左ボーダーが付く
  [ ] テーブルがダークスタイルで表示される
  [ ] 「記事一覧に戻る」リンクが表示される

【Step 4: CMS画面】
  [ ] http://localhost:3000/cms/articles でダークな記事一覧テーブルが表示される
  [ ] ステータスバッジが published=ティール、draft=黄色で色分けされる
  [ ] 記事詳細画面でダーク背景の本文エリアが表示される

【Step 5: ログイン画面】
  [ ] http://localhost:3000/users/sign_in でダークなログインフォームが表示される
```

---

## よくあるトラブルと対処

| 症状 | 原因 | 対処 |
|---|---|---|
| Tailwind クラスが効かない | CDN の読み込み前に HTML が処理されている | ブラウザのキャッシュクリア（Ctrl+Shift+R） |
| フォントが反映されない | Google Fonts の読み込み待ち | 数秒待つか、リロードする |
| `line-clamp-2` が効かない | Tailwind CDN v3 では標準対応 | `overflow-hidden` も一緒に付けると確実 |
| ヘッダーのリンクが表示されない | `user_signed_in?` が undefined | Devise が正しくセットアップされているか確認 |
| Active Admin のデザインが崩れる | Tailwind と Active Admin の CSS 競合 | Active Admin は `/admin` パス配下のみ使用するため基本的に問題なし |
| TOAST UI Editor の背景が白になる | Viewer のデフォルトスタイルが優先される | `application.html.erb` の `.toastui-editor-contents` スタイルが当たっているか確認 |

---

## 次のステップ（Day 9 後半・Day 10）

| 作業 | 内容 |
|---|---|
| CMS フォームのスタイル調整（任意） | `_form.html.erb` にも Tailwind クラスを追加 |
| Mermaid 表示対応（任意） | コードブロックの Mermaid を図として描画 |
| Day 10 | 本番環境（Xserver VPS）へのデプロイ準備・Nginx 設定 |
