# frozen_string_literal: true

RSpec.describe DiscourseAi::Admin::RagDocumentFragmentsController do
  fab!(:admin)
  fab!(:ai_agent)

  fab!(:vector_def, :embedding_definition)

  before do
    enable_current_plugin
    sign_in(admin)
    SiteSetting.ai_embeddings_selected_model = vector_def.id
    SiteSetting.ai_embeddings_enabled = true
  end

  describe "GET #indexing_status_check" do
    it "works for AiAgent" do
      get "/admin/plugins/discourse-ai/rag-document-fragments/files/status.json?target_type=AiAgent&target_id=#{ai_agent.id}"

      expect(response.parsed_body).to eq({})
      expect(response.status).to eq(200)
    end

    # parity: plugin-ai.rag.status.invalid-target
    it "returns 400 for a status check on an unknown target type" do
      get "/admin/plugins/discourse-ai/rag-document-fragments/files/status.json?target_type=User&target_id=1"

      expect(response.status).to eq(400)
    end
  end

  describe "POST #upload_file" do
    let(:image) do
      Rack::Test::UploadedFile.new(Rails.root.join("spec/fixtures/images/logo.png"), "image/png")
    end

    it "uploads the document fragment file" do
      post "/admin/plugins/discourse-ai/rag-document-fragments/files/upload.json",
           params: {
             file: Rack::Test::UploadedFile.new(file_from_fixtures("spec.txt", "md")),
           }

      expect(response.status).to eq(200)

      upload = Upload.find(response.parsed_body.dig("upload", "id"))
      expect(upload.original_filename).to end_with("spec.txt")
    end

    # parity: plugin-ai.rag.upload.embeddings-off
    it "refuses uploads while embeddings are disabled" do
      SiteSetting.ai_embeddings_enabled = false

      post "/admin/plugins/discourse-ai/rag-document-fragments/files/upload.json",
           params: {
             file: Rack::Test::UploadedFile.new(file_from_fixtures("spec.txt", "md")),
           }

      expect(response.status).to eq(403)
    end

    it "rejects image files if site setting is not enabled" do
      SiteSetting.ai_rag_images_enabled = false

      post "/admin/plugins/discourse-ai/rag-document-fragments/files/upload.json",
           params: {
             file: image,
           }

      expect(response.status).to eq(400)
    end

    it "allows image files if site setting is enabled" do
      SiteSetting.ai_rag_images_enabled = true

      post "/admin/plugins/discourse-ai/rag-document-fragments/files/upload.json",
           params: {
             file: image,
           }

      expect(response.status).to eq(200)
      upload = Upload.find(response.parsed_body.dig("upload", "id"))
      expect(upload.original_filename).to eq(image.original_filename)
    end
  end
end
