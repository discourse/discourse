# frozen_string_literal: true

RSpec.describe Jobs::MigrateUploadScheme do
  describe "#execute" do
    fab!(:failed_upload) { Fabricate(:upload, url: "", created_at: 2.hours.ago) }
    fab!(:video_asset) do
      SiteSetting.authorized_extensions = "mp4"
      Fabricate(:direct_video_asset, state: :ready)
    end

    before do
      SiteSetting.migrate_to_new_scheme = true
      video_asset.upload.update_columns(created_at: 2.hours.ago)
    end

    it "removes uploads that failed, and not the upload of a video hosted elsewhere" do
      upload_ids = [failed_upload.id, video_asset.upload_id]

      described_class.new.execute({})

      expect(Upload.where(id: upload_ids).pluck(:id)).to contain_exactly(video_asset.upload_id)
    end
  end
end
