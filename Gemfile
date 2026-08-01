source "https://rubygems.org"

gem "rails", "~> 7.2.0"
gem "pg", "~> 1.1"
gem "puma", ">= 5.0"
gem "importmap-rails"
gem "turbo-rails"
gem "stimulus-rails"
gem "jbuilder"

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

# パフォーマンス最適化
gem "bootsnap", require: false

group :development do
  gem "web-console"

# アセットパイプライン（Active Admin等が必要）
gem "sprockets-rails"

# Active Admin が必要とするCSS処理
gem "sassc-rails"

# ページネーション
gem "kaminari"


# Redis Streams
gem "redis", "~> 5.0"

# OpenAI API クライアント
gem "ruby-openai", "~> 7.0"


end