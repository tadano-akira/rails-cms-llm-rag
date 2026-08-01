class Public::ArticlesController < ApplicationController
  def index
    @articles = Article.published_order
    if params[:q].present?
      @articles = @articles.search_fulltext(params[:q])
    end
    @articles = @articles.page(params[:page]).per(10)
  end

  def show
    @article = Article.published.find(params[:id])
  end
end