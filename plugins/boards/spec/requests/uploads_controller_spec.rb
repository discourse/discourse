# frozen_string_literal: true

RSpec.describe UploadsController do
  fab!(:admin)

  describe "#create" do
    let(:file) { Rack::Test::UploadedFile.new(file_from_fixtures("small.pdf", "pdf")) }

    before do
      SiteSetting.boards_enabled = true
      enable_secure_uploads
      stub_s3_store
      sign_in(admin)
    end

    it "stores a board card attachment securely before it is linked to a card" do
      SiteSetting.authorized_extensions = "pdf"

      post "/uploads.json", params: { file:, upload_type: "boards_card" }

      expect(response.status).to eq(200)
      expect(Upload.find(response.parsed_body["id"])).to be_secure
    end

    it "enforces authorized extensions even when staff can upload any file in PMs" do
      SiteSetting.allow_staff_to_upload_any_file_in_pm = true
      SiteSetting.authorized_extensions = "jpg"

      post "/uploads.json", params: { file:, upload_type: "boards_card" }

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"]).to include(
        I18n.t("upload.unauthorized", authorized_extensions: "jpg"),
      )
    end
  end
end
