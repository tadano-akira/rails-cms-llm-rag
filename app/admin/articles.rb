ActiveAdmin.register Article do
  permit_params :title, :body, :status, :published_at, :user_id

  index do
    selectable_column
    id_column
    column :title
    column :status
    column :user
    column :published_at
    column :created_at
    actions
  end

  form do |f|
    f.inputs do
      f.input :user
      f.input :title
      f.input :body
      f.input :status, as: :select, collection: Article.statuses.keys
      f.input :published_at
    end
    f.actions
  end
end