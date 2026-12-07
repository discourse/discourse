# frozen_string_literal: true

RSpec.describe VideoTrack do
  describe "the upload of a track" do
    fab!(:asset) do
      SiteSetting.authorized_extensions = "mp4|vtt"
      Fabricate(:video_asset, state: :ready)
    end
    fab!(:captions) { Fabricate(:upload, extension: "vtt", original_filename: "en.vtt") }
    fab!(:track) do
      described_class.create!(
        video_asset: asset,
        upload: captions,
        language: "en",
        label: "English",
      )
    end

    before { SiteSetting.authorized_extensions = "mp4|vtt" }

    def uploads_kept_for_the_video
      UploadReference.where(target_type: "Upload", target_id: asset.upload_id).pluck(:upload_id)
    end

    it "is kept for as long as the track uses it" do
      expect(uploads_kept_for_the_video).to contain_exactly(captions.id)
    end

    it "is let go of when the track is given another" do
      corrected = Fabricate(:upload, extension: "vtt", original_filename: "en.vtt")

      track.update!(upload: corrected)

      expect(uploads_kept_for_the_video).to contain_exactly(corrected.id)
    end

    it "is let go of with the video" do
      asset.destroy!

      expect(uploads_kept_for_the_video).to be_empty
    end

    it "is kept while another track of the video uses it" do
      described_class.create!(
        video_asset: asset,
        upload: captions,
        kind: :subtitles,
        language: "en",
        label: "English",
      )

      track.destroy!

      expect(uploads_kept_for_the_video).to contain_exactly(captions.id)
    end
  end

  describe "#public_url" do
    before { SiteSetting.authorized_extensions = "mp4|vtt" }

    it "is an address on the site for a track kept on S3, which a browser would not load from there" do
      setup_s3
      asset = Fabricate(:video_asset, state: :ready)
      track =
        described_class.create!(
          video_asset: asset,
          upload: Fabricate(:upload_s3, extension: "vtt", original_filename: "en.vtt"),
          language: "en",
          label: "English",
        )

      expect(track.public_url).to eq(
        "#{Discourse.base_url}/videos/#{asset.token}/tracks/#{track.id}",
      )
    end
  end
end
