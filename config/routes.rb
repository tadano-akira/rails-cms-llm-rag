Rails.application.routes.draw do
  devise_for :users
  ActiveAdmin.routes(self)

  # CMS（編集者向け）
  namespace :cms do
    root to: "articles#index"
    resources :articles do
      collection do
        post :generate_draft
      end
    end
  end

  # 公開サイト（読者向け）
  root to: "public/articles#index"
  namespace :public do
    resources :articles, only: [:index, :show]
  end
end