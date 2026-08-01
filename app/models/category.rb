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