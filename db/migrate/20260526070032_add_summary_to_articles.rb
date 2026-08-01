class AddSummaryToArticles < ActiveRecord::Migration[7.2]
  def change
    add_column :articles, :summary, :text
  end
end
