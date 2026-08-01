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