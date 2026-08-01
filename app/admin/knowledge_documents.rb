ActiveAdmin.register KnowledgeDocument do
  permit_params :name, :description, :dify_dataset_id, :dify_document_id, :file_name

  menu label: "ナレッジ管理", priority: 5

  index do
    selectable_column
    id_column
    column :name
    column :description
    column :file_name
    column :dify_dataset_id
    column :created_at
    actions
  end

  filter :name
  filter :created_at

  show do
    attributes_table do
      row :id
      row :name
      row :description
      row :file_name
      row :dify_dataset_id
      row :dify_document_id
      row :created_at
      row :updated_at
    end
  end

  # 新規登録フォーム（ファイルアップロード付き）
  form do |f|
    f.inputs "ナレッジ情報" do
      f.input :name, label: "資料名"
      f.input :description, label: "説明", as: :text, input_html: { rows: 3 }
      f.input :dify_dataset_id, label: "Dify Dataset ID",
              hint: "Dify管理画面のナレッジURLから取得（例: 374e9f1c-...）"
    end
    f.actions
  end

  # ファイルアップロードアクション
  action_item :upload_file, only: :show do
    link_to "ファイルをアップロード",
            upload_file_admin_knowledge_document_path(resource),
            class: "button"
  end

  member_action :upload_file, method: [:get, :post] do
    @knowledge_document = KnowledgeDocument.find(params[:id])

    if request.post?
      uploaded_file = params[:file]

      if uploaded_file.blank?
        flash[:error] = "ファイルを選択してください"
        render :upload_file and return
      end

      begin
        # 一時ファイルに保存
        tmp_path = uploaded_file.tempfile.path
        file_name = uploaded_file.original_filename

        result = DifyService.upload_document(
          dataset_id: @knowledge_document.dify_dataset_id,
          file_path: tmp_path,
          file_name: file_name
        )

        @knowledge_document.update!(
          file_name: file_name,
          dify_document_id: result.dig("document", "id") || result.dig("id")
        )

        redirect_to admin_knowledge_document_path(@knowledge_document),
                    notice: "「#{file_name}」をアップロードしました"
      rescue => e
        flash[:error] = "アップロードに失敗しました: #{e.message}"
        render :upload_file
      end
    end
  end

  # ドキュメント削除アクション
  action_item :delete_document, only: :show do
    if resource.dify_document_id.present?
      link_to "Difyからドキュメントを削除",
              delete_document_admin_knowledge_document_path(resource),
              method: :post,
              data: { confirm: "Difyからドキュメントを削除しますか？" },
              class: "button"
    end
  end

  member_action :delete_document, method: :post do
    @knowledge_document = KnowledgeDocument.find(params[:id])

    begin
      DifyService.delete_document(
        dataset_id: @knowledge_document.dify_dataset_id,
        document_id: @knowledge_document.dify_document_id
      )
      @knowledge_document.update!(dify_document_id: nil, file_name: nil)
      redirect_to admin_knowledge_document_path(@knowledge_document),
                  notice: "Difyからドキュメントを削除しました"
    rescue => e
      redirect_to admin_knowledge_document_path(@knowledge_document),
                  alert: "削除に失敗しました: #{e.message}"
    end
  end
end