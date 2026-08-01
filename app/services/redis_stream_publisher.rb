class RedisStreamPublisher
  STREAM_NAME = ARTICLE_EVENTS_STREAM

  def self.publish_article_published(article)
    # REDIS_CLIENT はワーカーの XREAD でブロック中のため別コネクションを使う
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