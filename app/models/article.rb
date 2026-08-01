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
    return unless saved_change_to_status? && published?

    article_id = self.id
    File.write("/app/tmp/thread_debug.log", "#{Time.now} Thread started for article_id=#{article_id}\n", mode: "a")

    Thread.new do
      begin
        File.write("/app/tmp/thread_debug.log", "#{Time.now} Inside thread article_id=#{article_id}\n", mode: "a")
        ActiveRecord::Base.connection_pool.with_connection do
          File.write("/app/tmp/thread_debug.log", "#{Time.now} Got connection\n", mode: "a")
          article = Article.find_by(id: article_id)
          File.write("/app/tmp/thread_debug.log", "#{Time.now} Found article=#{article.inspect}\n", mode: "a")
          if article
            result = RedisStreamPublisher.publish_article_published(article)
            File.write("/app/tmp/thread_debug.log", "#{Time.now} Published result=#{result}\n", mode: "a")
          end
        end
      rescue => e
        File.write("/app/tmp/thread_debug.log", "#{Time.now} ERROR: #{e.class} #{e.message}\n#{e.backtrace.first(3).join("\n")}\n", mode: "a")
      end
    end
  end
end
