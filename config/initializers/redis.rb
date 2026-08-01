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