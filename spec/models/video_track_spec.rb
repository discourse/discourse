# frozen_string_literal: true

RSpec.describe VideoTrack do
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
