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