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

    ActiveRecord::Base.connection_pool.       with_connection do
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