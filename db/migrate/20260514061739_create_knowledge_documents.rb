class CreateKnowledgeDocuments < ActiveRecord::Migration[7.2]
  def change
    create_table :knowledge_documents do |t|
      t.string :name
      t.string :dify_dataset_id
      t.string :dify_document_id
      t.text :description
      t.string :file_name

      t.timestamps
    end
  end
end
