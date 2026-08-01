# Redis Streams を XREAD してメール通知を送るワーカー
class MailWorker
  STREAM_NAME     = ARTICLE_EVENTS_STREAM
  CONSUMER_NAME   = "mail_worker"
  BLOCK_MS        = 5_000

  RECIPIENT_EMAIL = ENV.fetch("ARTICLE_NOTIFICATION_EMAIL", "")

  def initialize
    # "0" から読み始めることで、起動前のイベントも処理する
    # 既に処理済みのものは summary があるため wait_for_summary で即通過する
    @last_id = "0"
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
      wait_for_summary(article)
      ArticleMailer
        .article_published_notification(article.reload, RECIPIENT_EMAIL)
        .deliver_now
      Rails.logger.info "[MailWorker] Mail sent: article_id=#{article_id}"
    end
  rescue => e
    Rails.logger.error "[MailWorker] Mail error: #{e.message}"
  end

  def wait_for_summary(article, wait_max_sec: 30, interval_sec: 3)
    elapsed = 0
    while article.reload.summary.nil? && elapsed < wait_max_sec
      sleep interval_sec
      elapsed += interval_sec
    end
  end
end
