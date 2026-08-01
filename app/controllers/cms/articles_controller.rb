class Cms::ArticlesController < ApplicationController
  layout "cms" 
  before_action :authenticate_user!
  before_action :set_article, only: [:show, :edit, :update, :destroy]

  def index
    @articles = current_user.articles.order(created_at: :desc)
  end

  def show
  end

  def new
    @article = current_user.articles.build
    @knowledge_documents = KnowledgeDocument.all.order(:name)  # ← 追加
  end

  def create
    @article = current_user.articles.build(article_params)
    if @article.save
      redirect_to cms_article_path(@article), notice: "記事を作成しました"
    else
      @knowledge_documents = KnowledgeDocument.all.order(:name)
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    @knowledge_documents = KnowledgeDocument.all.order(:name)  # ← 追加
  end

  def update
    if @article.update(article_params)
      redirect_to cms_article_path(@article), notice: "記事を更新しました"
    else
      @knowledge_documents = KnowledgeDocument.all.order(:name)
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @article.destroy
    redirect_to cms_articles_path, notice: "記事を削除しました"
  end

  def generate_draft
    keywords = params[:keywords]
    style    = params[:style]
    # 選択された dataset_ids を受け取る（将来の拡張用。現在は Dify アプリ側で紐付け済み）
    dataset_ids = params[:dataset_ids] || []

    draft = DifyService.generate_draft(
      keywords: keywords,
      style: style,
      dataset_ids: dataset_ids
    )
    render json: { draft: draft }
  rescue => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  private

  def set_article
    @article = current_user.articles.find(params[:id])
  end

  def article_params
    params.require(:article).permit(:title, :body, :status, :published_at,
                                    category_ids: [], tag_ids: [])
  end
end