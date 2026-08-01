class DifyService
  DIFY_API_URL = ENV.fetch("DIFY_API_URL", "http://docker-nginx-1/v1")
  DIFY_API_KEY = ENV.fetch("DIFY_API_KEY", "")

  # ----------------------------------------
  # 下書き生成（既存）
  # ----------------------------------------
  def self.generate_draft(keywords:, style:, dataset_ids: [])
    conn = build_conn

    body = {
      inputs: { style: style },
      query: "テーマ・キーワード: #{keywords}",
      response_mode: "blocking",
      conversation_id: "",
      user: "cms-user"
    }

    response = conn.post("/v1/chat-messages") do |req|
      req.headers["Authorization"] = "Bearer #{DIFY_API_KEY}"
      req.headers["Content-Type"] = "application/json"
      req.body = body.to_json
    end

    if response.success?
      response.body.dig("answer")
    else
      raise "Dify API Error: #{response.status} - #{response.body}"
    end
  end

  # ----------------------------------------
  # ナレッジ（Dataset）一覧取得
  # ----------------------------------------
  def self.list_datasets
    conn = build_conn

    response = conn.get("/v1/datasets") do |req|
      req.headers["Authorization"] = "Bearer #{ENV.fetch('DIFY_DATASET_API_KEY', DIFY_API_KEY)}"
      req.params["page"] = 1
      req.params["limit"] = 100
    end

    if response.success?
      response.body.dig("data") || []
    else
      raise "Dify API Error: #{response.status} - #{response.body}"
    end
  end

  # ----------------------------------------
  # ナレッジにファイルをアップロード
  # ----------------------------------------
  def self.upload_document(dataset_id:, file_path:, file_name:)
    # ファイルアップロードは multipart/form-data のため別途 Net::HTTP を使用
    require "net/http"
    require "uri"

    uri = URI.parse("#{DIFY_API_URL}/datasets/#{dataset_id}/document/create_by_file")
    http = Net::HTTP.new(uri.host, uri.port)

    request = Net::HTTP::Post.new(uri.request_uri)
    request["Authorization"] = "Bearer #{ENV.fetch('DIFY_DATASET_API_KEY', DIFY_API_KEY)}"

    boundary = "----FormBoundary#{SecureRandom.hex(8)}"
    request["Content-Type"] = "multipart/form-data; boundary=#{boundary}"

    file_content = File.read(file_path)
    process_rule_json = { mode: "automatic" }.to_json

    body = []
    body << "--#{boundary}\r\n"
    body << "Content-Disposition: form-data; name=\"data\"\r\n\r\n"
    body << '{"indexing_technique":"high_quality","process_rule":{"mode":"automatic"}}' + "\r\n"
    body << "--#{boundary}\r\n"
    body << "Content-Disposition: form-data; name=\"file\"; filename=\"#{file_name}\"\r\n"
    body << "Content-Type: text/plain\r\n\r\n"
    body << file_content + "\r\n"
    body << "--#{boundary}--\r\n"

    request.body = body.join

    response = http.request(request)
    result = JSON.parse(response.body)

    if response.code.to_i == 200
      result
    else
      raise "Dify Upload Error: #{response.code} - #{response.body}"
    end
  end

  # ----------------------------------------
  # ナレッジからドキュメントを削除
  # ----------------------------------------
  def self.delete_document(dataset_id:, document_id:)
    conn = build_conn

    response = conn.delete("/v1/datasets/#{dataset_id}/documents/#{document_id}") do |req|
      req.headers["Authorization"] = "Bearer #{ENV.fetch('DIFY_DATASET_API_KEY', DIFY_API_KEY)}"
    end

    response.success?
  end

  private

  def self.build_conn
    Faraday.new(url: DIFY_API_URL) do |f|
      f.request :json
      f.response :json
      f.options.timeout = 120
      f.options.open_timeout = 10
      f.adapter Faraday.default_adapter
    end
  end
end