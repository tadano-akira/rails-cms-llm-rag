# Redis Streams × Rails CMS 改修手順書

**対象プロジェクト**: Rails-CMS-LLM-RAG  
**機能**: 記事公開イベントを Redis Streams で捕捉 → OpenAI で要約生成 → Gmail SMTP でメール送信  
**作成日**: 2026-05-26

---

## 全体像

```
記事を「published」に更新
        │
        ▼
Article モデル (after_update コールバック)
        │  XADD article_events
        ▼
Redis Streams: "article_events"
        │
        ├─ XREAD ── SummaryWorker（OpenAI API で要約生成）
        │                │ summary を articles テーブルに保存
        │
        └─ XREAD ── MailWorker（Gmail SMTP でメール送信）
```

**フェーズ構成**

| フェーズ | 内容 |
|---|---|
| Phase 1（本手順） | Redis Streams 基本実装・固定メールアドレスへ送信 |
| Phase 2（後から追加） | Consumer Group 対応 |
| Phase 3（後から追加） | Active Admin で配信先管理 |

---

## 前提・環境確認

### 使用する環境・技術

| 項目 | 内容 |
|---|---|
| Rails | 7.2.x（既存） |
| Redis | 新規追加（Docker Compose に追加） |
| OpenAI API | `gpt-4o`（Dify とは別に Rails から直接呼び出す） |
| メール | Gmail SMTP + アプリパスワード（取得済み） |
| Worker 実行 | Ruby スレッドで常駐（Puma サーバーと同プロセス） |

### この手順で追加・変更するファイル一覧

```
docker-compose.yml              # Redis サービス追加
.env                            # 環境変数追加
Gemfile                         # gem 追加
db/migrate/                     # summaryカラム追加マイグレーション
app/models/article.rb           # コールバック追加
app/services/redis_stream_publisher.rb   # 新規作成
app/workers/summary_worker.rb           # 新規作成
app/workers/mail_worker.rb              # 新規作成
app/workers/worker_supervisor.rb        # 新規作成
config/initializers/redis.rb    # 新規作成
config/initializers/workers.rb  # 新規作成
config/application.rb           # action_mailer/railtie のコメントアウト解除
config/environments/development.rb      # メール設定追加
config/environments/production.rb       # メール設定追加
app/mailers/application_mailer.rb       # 新規作成（Action Mailer 基底クラス）
app/mailers/article_mailer.rb           # 新規作成
app/views/layouts/mailer.html.erb       # 新規作成（メールレイアウト）
app/views/layouts/mailer.text.erb       # 新規作成（メールレイアウト テキスト版）
app/views/article_mailer/               # メールテンプレート新規作成
```

---

## Step 1: Docker Compose に Redis を追加

```bash
code docker-compose.yml
```

`services:` ブロックに以下を追加し、`app` サービスの `depends_on` にも追記する：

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
      REDIS_URL: redis://rails-redis:6379/0    # ← 追加（※rails-redis を使う理由は後述）
    depends_on:
      db:
        condition: service_healthy
      redis:                                   # ← 追加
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

  # ↓ 新規追加
  redis:
    image: redis:7-alpine
    hostname: rails-redis                      # ← Dify の Redis と名前衝突を避けるために設定
    ports:
      - "6380:6379"                            # ← ホスト側を 6380 に（Dify の Redis が 6379 を使用）
    volumes:
      - redis_data:/data
    command: redis-server --appendonly yes
    healthcheck:
      test: ["CMD", "redis-cli", "ping"]
      interval: 5s
      timeout: 5s
      retries: 5
    networks:
      - rails_net

volumes:
  postgres_data:
  bundle_cache:
  redis_data:    # ← 追加

networks:
  rails_net:
    driver: bridge
  dify_net:
    external: true
    name: docker_default
```

> **⚠️ Dify の Redis との名前衝突について**  
> Dify も Redis コンテナ（`docker-redis-1`）を持っており、Rails アプリは `dify_net`（`docker_default`）にも接続している。  
> そのため `redis` という名前で接続すると Dify の Redis（パスワード付き）に繋がってしまい `NOAUTH` エラーになる。  
> `hostname: rails-redis` を設定することで `rails_net` 内では `rails-redis` という名前で解決され、Dify の Redis と区別できる。  
> ホスト側ポートも `6380` にして競合を回避している（コンテナ間通信は内部ポート `6379` のまま）。

---

## Step 2: 環境変数を追加

```bash
code .env
```

以下を追記する：

```dotenv
# 既存の設定はそのまま残す
POSTGRES_PASSWORD=cms_password_dev
POSTGRES_DB=rails_cms_development
DIFY_API_KEY=（既存の値）
SECRET_KEY_BASE=（既存の値）

# ↓ 追加
REDIS_URL=redis://rails-redis:6379/0
OPENAI_API_KEY=sk-xxxxxxxxxxxxxxxxxxxxxxxx

# Gmail SMTP 設定
GMAIL_USERNAME=your-address@gmail.com
GMAIL_APP_PASSWORD=xxxx-xxxx-xxxx-xxxx

# メール送信先（Phase 1 は固定）
ARTICLE_NOTIFICATION_EMAIL=recipient@example.com
```

> **OPENAI_API_KEY について**: Dify に設定したものとは別に、Rails から直接 OpenAI API を呼び出すために設定する。同じキーを使い回してよい。

---

## Step 3: Gem を追加

```bash
code Gemfile
```

既存 Gemfile の適切な位置に以下を追加：

```ruby
# Redis Streams
gem "redis", "~> 5.0"

# OpenAI API クライアント
gem "ruby-openai", "~> 7.0"
```

```bash
docker compose run --rm app bundle install
```

---

## Step 4: articles テーブルに summary カラムを追加

```bash
docker compose run --rm app rails generate migration AddSummaryToArticles summary:text
```

生成されたマイグレーションファイルを確認する：

```bash
ls db/migrate/
```

```bash
# ファイル名はタイムスタンプ付きなので確認してから開く
code db/migrate/*_add_summary_to_articles.rb
```

内容を確認（以下と同じであればOK）：

```ruby
class AddSummaryToArticles < ActiveRecord::Migration[7.2]
  def change
    add_column :articles, :summary, :text
  end
end
```

```bash
docker compose run --rm app rails db:migrate
```

---

## Step 5: Redis 接続設定

```bash
code config/initializers/redis.rb
```

```ruby
# Redis 接続設定
# REDIS_URL は docker-compose.yml の environment で設定済み
REDIS_CLIENT = Redis.new(url: ENV.fetch("REDIS_URL", "redis://localhost:6379/0"))

# Stream 名の定数
ARTICLE_EVENTS_STREAM = "article_events"

# 接続確認（起動時ログ）
begin
  REDIS_CLIENT.ping
  Rails.logger.info "[Redis] Connected: #{ENV.fetch('REDIS_URL', 'redis://localhost:6379/0')}"
rescue Redis::CannotConnectError => e
  Rails.logger.error "[Redis] Connection failed: #{e.message}"
end
```

---

## Step 6: Redis Streams Publisher（イベント送信クラス）

```bash
mkdir -p app/services
code app/services/redis_stream_publisher.rb
```

```ruby
# Redis Streams へイベントを XADD するクラス
class RedisStreamPublisher
  STREAM_NAME = ARTICLE_EVENTS_STREAM

  # 記事公開イベントを Stream に追加する
  # @param article [Article] 公開された記事
  # @return [String] Stream のエントリID（例: "1234567890123-0"）
  def self.publish_article_published(article)
    # 注意: グローバルの REDIS_CLIENT は SummaryWorker/MailWorker が
    # XREAD の block オプションで長時間占有しているため、
    # 別のコネクションを都度生成して xadd する
    redis = Redis.new(url: ENV.fetch("REDIS_URL", "redis://rails-redis:6379/0"))
    entry_id = redis.xadd(
      STREAM_NAME,
      {
        "event"        => "article_published",
        "article_id"   => article.id.to_s,
        "title"        => article.title,
        "published_at" => Time.current.to_s
      }
    )

    Rails.logger.info "[RedisStream] Published: article_id=#{article.id} entry_id=#{entry_id}"
    entry_id
  rescue => e
    Rails.logger.error "[RedisStream] Publish failed: #{e.class} #{e.message}"
    nil
  ensure
    redis&.close
  end
end
```

---

## Step 7: Article モデルにコールバック追加

```bash
code app/models/article.rb
```

`after_update` コールバックを追加する。既存の内容を以下に書き換える：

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

  # ↓ 追加: 公開時に Redis Streams へイベント送信
  after_update :publish_event_if_just_published

  def self.ransackable_attributes(auth_object = nil)
    ["body", "created_at", "id", "published_at", "status", "summary",
     "title", "updated_at", "user_id"]
  end

  def self.ransackable_associations(auth_object = nil)
    ["article_categories", "article_tags", "categories", "tags", "user"]
  end

  private

  def publish_event_if_just_published
    # saved_change_to_status? はスレッド外（コールバック内）で評価する
    # スレッド内では already reset されているため判定できない
    return unless saved_change_to_status? && published?

    article_id = self.id

    # 別スレッドで実行してリクエストをブロックしない
    # REDIS_CLIENT は XREAD でブロック中のため、Publisher 内で別コネクションを使う
    Thread.new do
      ActiveRecord::Base.connection_pool.with_connection do
        article = Article.find_by(id: article_id)
        RedisStreamPublisher.publish_article_published(article) if article
      end
    rescue => e
      Rails.logger.error "[Article] publish_event error: #{e.class} #{e.message}"
    end
  end
end
```

> **重要ポイント**:
> - `saved_change_to_status?` は**スレッド外**（コールバックメソッド内）で評価する。スレッド内では既にリセットされているため判定できない。
> - `RedisStreamPublisher` では `REDIS_CLIENT` を使わず、都度新しいコネクションを作成する。`REDIS_CLIENT` は SummaryWorker/MailWorker の `XREAD block` で占有されているため、同じコネクションで `xadd` するとデッドロックになる。
> - `draft → published` のときだけイベントが送信され、公開済み記事の本文更新では送信されない。
> - 新規作成時に直接 `published` で保存した場合はコールバックが発火しない（`after_update` のため）。新規作成後に `draft → published` に変更する運用を推奨。

---

## Step 8: SummaryWorker（要約生成）

```bash
mkdir -p app/workers
code app/workers/summary_worker.rb
```

```ruby
# Redis Streams を XREAD して記事を要約するワーカー
class SummaryWorker
  STREAM_NAME   = ARTICLE_EVENTS_STREAM
  CONSUMER_NAME = "summary_worker"
  BLOCK_MS      = 5_000   # XREAD のブロック待ち時間（ミリ秒）

  def initialize
    # 最後に処理したエントリIDを記録（起動時は最新IDから読み始める）
    @last_id = "$"
  end

  # ループで Stream を監視する（別スレッドで実行される）
  def run
    Rails.logger.info "[SummaryWorker] Started"

    loop do
      process_messages
    rescue => e
      Rails.logger.error "[SummaryWorker] Error: #{e.message}\n#{e.backtrace.first(3).join("\n")}"
      sleep 5   # エラー後は 5 秒待ってリトライ
    end
  end

  private

  def process_messages
    # XREAD: @last_id より新しいエントリを最大 10 件取得（最大 BLOCK_MS ミリ秒ブロック）
    # redis gem v5 では xread(stream_name, last_id, count:, block:) の形式を使う
    results = REDIS_CLIENT.xread(
      STREAM_NAME, @last_id,
      count: 10,
      block: BLOCK_MS
    )

    return if results.nil? || results.empty?

    results[STREAM_NAME]&.each do |entry_id, fields|
      handle_event(entry_id, fields)
      @last_id = entry_id   # 処理済みIDを更新
    end
  end

  def handle_event(entry_id, fields)
    return unless fields["event"] == "article_published"

    article_id = fields["article_id"].to_i
    article = Article.find_by(id: article_id)

    unless article
      Rails.logger.warn "[SummaryWorker] Article not found: id=#{article_id}"
      return
    end

    Rails.logger.info "[SummaryWorker] Processing: article_id=#{article_id} entry_id=#{entry_id}"

    summary = generate_summary(article)

    if summary
      article.update_column(:summary, summary)
      Rails.logger.info "[SummaryWorker] Summary saved: article_id=#{article_id}"
    end
  end

  def generate_summary(article)
    client = OpenAI::Client.new(access_token: ENV.fetch("OPENAI_API_KEY"))

    response = client.chat(
      parameters: {
        model: "gpt-4o",
        messages: [
          {
            role: "system",
            content: "あなたは優秀なライターです。与えられた記事を3〜5文の日本語で要約してください。要約のみを返し、前置きや説明は不要です。"
          },
          {
            role: "user",
            content: "タイトル: #{article.title}\n\n本文:\n#{article.body}"
          }
        ],
        max_tokens: 300,
        temperature: 0.3
      }
    )

    response.dig("choices", 0, "message", "content")&.strip
  rescue => e
    Rails.logger.error "[SummaryWorker] OpenAI error: #{e.message}"
    nil
  end
end
```

---

## Step 9: メーラー設定

### ActionMailer の設定

```bash
code config/environments/development.rb
```

ファイルの末尾（`end` の直前）に追記する：

```ruby
  # Gmail SMTP 設定
  config.action_mailer.delivery_method = :smtp
  config.action_mailer.smtp_settings = {
    address:              "smtp.gmail.com",
    port:                 587,
    domain:               "gmail.com",
    user_name:            ENV["GMAIL_USERNAME"],
    password:             ENV["GMAIL_APP_PASSWORD"],
    authentication:       "plain",
    enable_starttls_auto: true
  }
  config.action_mailer.default_url_options = { host: "localhost", port: 3000 }
```

```bash
code config/environments/production.rb
```

同様に production にも追記する（`host` だけ本番ドメインに変える）：

```ruby
  config.action_mailer.delivery_method = :smtp
  config.action_mailer.smtp_settings = {
    address:              "smtp.gmail.com",
    port:                 587,
    domain:               "gmail.com",
    user_name:            ENV["GMAIL_USERNAME"],
    password:             ENV["GMAIL_APP_PASSWORD"],
    authentication:       "plain",
    enable_starttls_auto: true
  }
  config.action_mailer.default_url_options = { host: ENV.fetch("APP_HOST", "your-domain.com") }
```

### Action Mailer の有効化

`rails new` 時に `--skip-action-mailer` を使った場合、`config/application.rb` で Action Mailer が無効化されている。以下を確認してコメントアウトを外す：

```bash
code config/application.rb
```

```ruby
require "action_mailer/railtie"  # ← 先頭の # を削除
```

### ApplicationMailer の作成

`rails generate mailer` は Action Mailer が有効な場合に `application_mailer.rb` を自動生成するが、無効だった場合は手動で作成する：

```bash
code app/mailers/application_mailer.rb
```

```ruby
class ApplicationMailer < ActionMailer::Base
  default from: ENV["GMAIL_USERNAME"]
  layout "mailer"
end
```

### メールレイアウトの作成

```bash
code app/views/layouts/mailer.html.erb
```

```erb
<!DOCTYPE html>
<html>
  <head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
  </head>
  <body>
    <%= yield %>
  </body>
</html>
```

```bash
code app/views/layouts/mailer.text.erb
```

```erb
<%= yield %>
```

### メーラークラスの作成

```bash
docker compose run --rm app rails generate mailer ArticleMailer
```

```bash
code app/mailers/article_mailer.rb
```

```ruby
class ArticleMailer < ApplicationMailer
  default from: ENV["GMAIL_USERNAME"]

  # 記事公開通知メール
  # @param article [Article] 公開された記事
  # @param recipient_email [String] 送信先メールアドレス
  def article_published_notification(article, recipient_email)
    @article = article
    @summary = article.summary || "（要約生成中）"

    mail(
      to:      recipient_email,
      subject: "[CMS通知] 記事が公開されました: #{article.title}"
    )
  end
end
```

### メールテンプレートの作成

```bash
code app/views/article_mailer/article_published_notification.html.erb
```

```erb
<!DOCTYPE html>
<html>
  <head>
    <meta charset="UTF-8">
    <style>
      body { font-family: sans-serif; color: #333; line-height: 1.6; }
      .container { max-width: 600px; margin: 0 auto; padding: 20px; }
      .title { font-size: 20px; font-weight: bold; border-bottom: 2px solid #eee; padding-bottom: 10px; }
      .summary-box { background: #f5f5f5; border-left: 4px solid #4a90e2; padding: 12px 16px; margin: 16px 0; }
      .footer { font-size: 12px; color: #999; margin-top: 32px; }
    </style>
  </head>
  <body>
    <div class="container">
      <p>記事が公開されました。</p>

      <div class="title"><%= @article.title %></div>

      <p>
        公開日時: <%= @article.published_at&.strftime("%Y年%m月%d日 %H:%M") %>
      </p>

      <h3>AI 要約</h3>
      <div class="summary-box">
        <%= @summary %>
      </div>

      <p>
        <%= link_to "記事を読む", public_article_url(@article) %>
      </p>

      <div class="footer">
        このメールは Rails CMS から自動送信されています。
      </div>
    </div>
  </body>
</html>
```

```bash
code app/views/article_mailer/article_published_notification.text.erb
```

```erb
記事が公開されました。
========================

タイトル: <%= @article.title %>
公開日時: <%= @article.published_at&.strftime("%Y年%m月%d日 %H:%M") %>

【AI 要約】
<%= @summary %>

記事URL: <%= public_article_url(@article) %>

---
このメールは Rails CMS から自動送信されています。
```

---

## Step 10: MailWorker（メール送信）

```bash
code app/workers/mail_worker.rb
```

```ruby
# Redis Streams を XREAD してメール通知を送るワーカー
class MailWorker
  STREAM_NAME     = ARTICLE_EVENTS_STREAM
  CONSUMER_NAME   = "mail_worker"
  BLOCK_MS        = 5_000

  # Phase 1: 固定の送信先メールアドレス
  # Phase 3 で Active Admin による配信先管理に置き換える
  RECIPIENT_EMAIL = ENV.fetch("ARTICLE_NOTIFICATION_EMAIL", "")

  def initialize
    # SummaryWorker と独立したカーソルを持つ
    # 同じ Stream を別々のカーソルで読む（Consumer Group なし）
    # "$" = 起動後に発行されたイベントのみ処理（起動前のイベントは読み飛ばす）
    @last_id = "$"
  end

  def run
    Rails.logger.info "[MailWorker] Started. Recipient: #{RECIPIENT_EMAIL}"

    loop do
      process_messages
    rescue => e
      Rails.logger.error "[MailWorker] Error: #{e.message}\n#{e.backtrace.first(3).join("\n")}"
      sleep 5
    end
  end

  private

  def process_messages
    # redis gem v5 では xread(stream_name, last_id, count:, block:) の形式を使う
    results = REDIS_CLIENT.xread(
      STREAM_NAME, @last_id,
      count: 10,
      block: BLOCK_MS
    )

    return if results.nil? || results.empty?

    results[STREAM_NAME]&.each do |entry_id, fields|
      handle_event(entry_id, fields)
      @last_id = entry_id
    end
  end

  def handle_event(entry_id, fields)
    return unless fields["event"] == "article_published"

    article_id = fields["article_id"].to_i

    # DBコネクションを都度チェックアウトして処理後に返却する
    ActiveRecord::Base.connection_pool.with_connection do
      article = Article.find_by(id: article_id)

      unless article
        Rails.logger.warn "[MailWorker] Article not found: id=#{article_id}"
        next
      end

      if RECIPIENT_EMAIL.blank?
        Rails.logger.warn "[MailWorker] ARTICLE_NOTIFICATION_EMAIL is not set. Skipping."
        next
      end

      Rails.logger.info "[MailWorker] Sending mail: article_id=#{article_id} to=#{RECIPIENT_EMAIL}"

      # SummaryWorker が要約を保存するまで少し待つ（最大 30 秒）
      wait_for_summary(article)

      ArticleMailer
        .article_published_notification(article.reload, RECIPIENT_EMAIL)
        .deliver_now

      Rails.logger.info "[MailWorker] Mail sent: article_id=#{article_id}"
    end
  rescue => e
    Rails.logger.error "[MailWorker] Mail error: #{e.message}"
  end

  # 要約が生成されるまで最大 wait_max_sec 秒待つ
  def wait_for_summary(article, wait_max_sec: 30, interval_sec: 3)
    elapsed = 0
    while article.reload.summary.nil? && elapsed < wait_max_sec
      sleep interval_sec
      elapsed += interval_sec
    end
  end
end
```

> **`@last_id = "$"` について**: ワーカーは起動後に発行されたイベントのみ処理する。Rails 再起動前に発行されたイベントは読み飛ばされる。これを解決するには Phase 2 の Consumer Group（ACK管理）を実装する。
>
> **`wait_for_summary` について**: SummaryWorker と MailWorker は並列で動くため、メールを送る時点では要約がまだ保存されていない場合がある。ポーリングで最大30秒待つ実装にしている。

---

## Step 11: WorkerSupervisor（ワーカー管理）

```bash
code app/workers/worker_supervisor.rb
```

```ruby
# SummaryWorker と MailWorker をスレッドで起動・監視するクラス
class WorkerSupervisor
  WORKERS = [SummaryWorker, MailWorker].freeze

  def self.start
    new.start
  end

  def start
    Rails.logger.info "[WorkerSupervisor] Starting #{WORKERS.size} workers"

    @threads = WORKERS.map do |worker_class|
      Thread.new do
        # with_connection でのラップはしない
        # DBコネクションは各ワーカーの handle_event 内で都度チェックアウトする
        worker_class.new.run
      rescue => e
        Rails.logger.error "[WorkerSupervisor] #{worker_class} thread died: #{e.message}"
      end
    end

    # スレッドが落ちていたら再起動するウォッチドッグ
    Thread.new do
      loop do
        sleep 30
        restart_dead_threads
      end
    end
  end

  private

  def restart_dead_threads
    @threads.each_with_index do |thread, i|
      next if thread.alive?

      worker_class = WORKERS[i]
      Rails.logger.warn "[WorkerSupervisor] Restarting #{worker_class}"

      @threads[i] = Thread.new do
        worker_class.new.run
      rescue => e
        Rails.logger.error "[WorkerSupervisor] #{worker_class} restart failed: #{e.message}"
      end
    end
  end
end
```

---

## Step 12: Rails 起動時にワーカーを自動起動

```bash
code config/initializers/workers.rb
```

```ruby
# Rails 起動時にワーカースレッドを自動起動する
Rails.application.config.after_initialize do
  next if defined?(Rails::Console)
  WorkerSupervisor.start
  Rails.logger.info "[Workers] WorkerSupervisor started"
end
```

> **注意点**:
> - `Puma.respond_to?(:cli_config)` は Puma 8.x では使えないため条件として使わない。
> - `after_initialize` は Rails の初期化完了後に呼ばれるため、`WorkerSupervisor` は必ず定義済みになっている。
> - `rails console` 実行時は `defined?(Rails::Console)` で判定してワーカーを起動しない。

---

## Step 13: eager_load_paths の設定

`app/workers/` と `app/services/` を eager load 対象に追加する。
これにより `after_initialize` の時点で各クラスが確実にロードされる。

```bash
code config/application.rb
```

以下を追記する：

```ruby
config.autoload_paths << Rails.root.join("app/services")
config.autoload_paths << Rails.root.join("app/workers")
config.eager_load_paths << Rails.root.join("app/workers")   # ← 追加
config.eager_load_paths << Rails.root.join("app/services")  # ← 追加
```

> **注意**: `autoload_paths` だけでは `after_initialize` 実行時にクラスがロードされていない場合がある。
> `eager_load_paths` に追加することで Rails 起動時に確実にロードされる。

---

## Step 14: コンテナ再起動・動作確認

### コンテナを再起動

```bash
docker compose down
docker compose up -d
```

### Redis 接続確認

```bash
docker compose run --rm app rails console
```

```ruby
# Redis に接続できるか確認
REDIS_CLIENT.ping   # => "PONG" が返れば OK
exit
```

### Stream にテストイベントを送信

```ruby
# rails console で実行
REDIS_CLIENT.xadd(
  "article_events",
  {
    "event"      => "article_published",
    "article_id" => "1",
    "title"      => "テスト記事"
  }
)

# Stream の内容を確認
REDIS_CLIENT.xrange("article_events", "-", "+", count: 10)
```

### 記事を公開してエンドツーエンド確認

1. http://localhost:3000/users/sign_in でログイン
2. http://localhost:3000/cms/articles/new で記事を作成（ステータスは `draft`）
3. 記事を保存後、編集画面でステータスを `published` に変更して保存
4. ログを確認する：

```bash
docker compose exec app tail -50 log/development.log
```

> **注意**: Rails の development 環境ではワーカーのログは標準出力ではなく
> `log/development.log` に書き込まれる。`docker compose logs app` には出ないので注意。

以下のようなログが流れればOK：

```
[RedisStream] Published: article_id=1 entry_id=1234567890123-0
[SummaryWorker] Processing: article_id=1 entry_id=1234567890123-0
[SummaryWorker] Summary saved: article_id=1
[MailWorker] Sending mail: article_id=1 to=recipient@example.com
[MailWorker] Mail sent: article_id=1
```

5. 記事の詳細を確認する（summary カラムが保存されているか）：

```bash
docker compose run --rm app rails console
```

```ruby
Article.last.summary
exit
```

---

## 動作確認チェックリスト

```
【環境構築】
  [ ] docker compose up -d でエラーなく起動する
  [ ] Redis コンテナが healthy 状態になる
  [ ] rails console で REDIS_CLIENT.ping が "PONG" を返す

【Stream パブリッシュ】
  [ ] 記事を draft → published に変更すると Rails ログに
      "[RedisStream] Published:" が出力される
  [ ] REDIS_CLIENT.xrange("article_events", "-", "+") でエントリが確認できる

【SummaryWorker】
  [ ] 起動ログに "[SummaryWorker] Started" が出力される
  [ ] 記事公開後に "[SummaryWorker] Summary saved:" が出力される
  [ ] Article.find(ID).summary に要約テキストが保存されている

【MailWorker】
  [ ] 起動ログに "[MailWorker] Started." が出力される
  [ ] 記事公開後に "[MailWorker] Mail sent:" が出力される
  [ ] ARTICLE_NOTIFICATION_EMAIL に設定したアドレスにメールが届く
  [ ] メール本文に AI 要約が含まれている
```

---

## よくあるトラブルと対処

| 症状 | 原因 | 対処 |
|---|---|---|
| `Redis::CannotConnectError` | Redis コンテナ未起動、または REDIS_URL が誤り | `docker compose ps` で redis コンテナの STATUS を確認。REDIS_URL を再確認 |
| `NOAUTH Authentication required` | Dify の Redis（パスワード付き）に接続している | `docker-compose.yml` の redis サービスに `hostname: rails-redis` を設定し、`REDIS_URL` を `redis://rails-redis:6379/0` に変更 |
| Worker ログが `docker compose logs` に出ない | development 環境のログはファイルに書き込まれる | `docker compose exec app tail -50 log/development.log` で確認する |
| Worker が起動しない（ログに `[WorkerSupervisor]` が出ない） | `after_initialize` が実行されていない | `config/application.rb` に `eager_load_paths` の設定を追加する |
| `OpenAI::Error: 401` | OPENAI_API_KEY が未設定または誤り（`sk-` が2重になっている等） | `.env` の OPENAI_API_KEY を確認。`sk-proj-` で始まる場合 `sk-sk-proj-` になっていないか確認 |
| メールが届かない | Gmail アプリパスワードの誤り | Gmail アカウントで「アプリパスワード」を再生成して `.env` を更新 |
| メールが届かない（SMTPタイムアウト） | Docker コンテナからポート 587 へのアクセスが遮断 | VPN やファイアウォールの設定を確認 |
| `action_mailer` undefined エラー | `rails new` 時に `--skip-action-mailer` を使った | `config/application.rb` の `require "action_mailer/railtie"` のコメントアウトを解除 |
| `uninitialized constant ApplicationMailer` | `application_mailer.rb` が未作成 | `app/mailers/application_mailer.rb` を手動で作成する |
| `Missing template layouts/mailer` | メールレイアウトファイルが未作成 | `app/views/layouts/mailer.html.erb` と `mailer.text.erb` を作成する |
| `summary` が nil のままメールが来る | SummaryWorker より MailWorker が速く動いた | `wait_for_summary` のタイムアウト（30秒）を延ばす |
| xread で `wrong number of arguments` エラー | redis gem v5 の書き方と合っていない | `REDIS_CLIENT.xread(STREAM_NAME, @last_id, count: 10, block: BLOCK_MS)` の形式を使う |
| `xadd` がハングして画面が固まる | `REDIS_CLIENT` を Worker の `XREAD block` 中に `xadd` しようとしてデッドロック | `RedisStreamPublisher` で `Redis.new` を使って別コネクションを作成し `ensure` で `close` する |
| 記事公開後にメールが来ない（ワーカー再起動後） | `@last_id = "$"` のため再起動前のイベントを読み飛ばす | Phase 2 の Consumer Group（ACK管理）を実装するか、再起動前に発行したイベントはコンソールで手動処理する |
| 記事更新のたびにイベントが送信される | コールバックの条件が誤り | `saved_change_to_status? && published?` の両方が true になる場合のみ送信されるはずなので、ログで status 変化を確認 |
| Worker が起動直後に終了する | 例外が発生して run ループを抜けている | `docker compose exec app tail -100 log/development.log` でエラーメッセージを確認 |

---

## Phase 2: Consumer Group 対応（後から追加）

Consumer Group を使うと、同じ Stream を複数ワーカーで**負荷分散**しながら、
かつ**処理済み確認（ACK）** を明示的に管理できるようになる。

### Consumer Group の概念（現在との違い）

| 方式 | 現在（Phase 1） | Consumer Group（Phase 2） |
|---|---|---|
| 読み取り方法 | `XREAD` | `XREADGROUP` |
| 未処理メッセージ管理 | なし | Pending Entries List（PEL）で管理 |
| 処理確認 | なし | `XACK` で明示確認 |
| 再処理 | なし | `XCLAIM` で障害時の再割り当て可能 |

### Phase 2 での変更点（概要）

**1. Consumer Group の作成（初回のみ）**

```ruby
# rails console または initializer で実行
REDIS_CLIENT.xgroup(:create, "article_events", "cms_workers", "$", mkstream: true)
```

**2. SummaryWorker / MailWorker の読み取り方法変更**

```ruby
# XREAD → XREADGROUP に変更
results = REDIS_CLIENT.xreadgroup(
  "GROUP", "cms_workers", "summary_worker",
  "STREAMS", STREAM_NAME, ">",   # ">" = 未配信のメッセージ
  "COUNT", 10,
  "BLOCK", BLOCK_MS
)
```

**3. 処理完了後に ACK を送信**

```ruby
REDIS_CLIENT.xack(STREAM_NAME, "cms_workers", entry_id)
```

**4. 起動時に未処理メッセージを再処理**

```ruby
# ">" の代わりに "0" で Pending メッセージを再読み込み
results = REDIS_CLIENT.xreadgroup(
  "GROUP", "cms_workers", "summary_worker",
  "STREAMS", STREAM_NAME, "0"
)
```

---

## Phase 3: Active Admin で配信先管理（後から追加）

### 追加するテーブルとモデル

```bash
rails generate model NotificationRecipient email:string name:string active:boolean
```

```ruby
# app/models/notification_recipient.rb
class NotificationRecipient < ApplicationRecord
  validates :email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  scope :active, -> { where(active: true) }
end
```

### Active Admin リソース追加

```bash
rails generate active_admin:resource NotificationRecipient
```

### MailWorker の送信先を変更

```ruby
# Phase 1: 固定
RECIPIENT_EMAIL = ENV.fetch("ARTICLE_NOTIFICATION_EMAIL", "")

# Phase 3: DB から取得
recipients = NotificationRecipient.active.pluck(:email)
```

---

## ファイル変更まとめ

| ファイル | 変更内容 |
|---|---|
| `docker-compose.yml` | `redis` サービス追加、`app` の `depends_on` と `networks` に追記 |
| `.env` | `REDIS_URL` / `OPENAI_API_KEY` / `GMAIL_*` / `ARTICLE_NOTIFICATION_EMAIL` 追加 |
| `Gemfile` | `redis` / `ruby-openai` gem 追加 |
| `db/migrate/*_add_summary_to_articles.rb` | `summary:text` カラム追加 |
| `app/models/article.rb` | `after_update` コールバック追加、`ransackable_attributes` に `summary` 追加 |
| `config/initializers/redis.rb` | 新規作成（接続設定・定数定義） |
| `app/services/redis_stream_publisher.rb` | 新規作成（XADD） |
| `app/workers/summary_worker.rb` | 新規作成（XREAD → OpenAI 要約 → DB 保存） |
| `app/workers/mail_worker.rb` | 新規作成（XREAD → ActionMailer） |
| `app/workers/worker_supervisor.rb` | 新規作成（スレッド管理） |
| `config/initializers/workers.rb` | 新規作成（Rails 起動時に Worker を自動起動） |
| `config/environments/development.rb` | Gmail SMTP 設定追加 |
| `config/environments/production.rb` | Gmail SMTP 設定追加 |
| `app/mailers/article_mailer.rb` | 新規作成 |
| `app/views/article_mailer/*.erb` | 新規作成（HTML + テキスト テンプレート） |
