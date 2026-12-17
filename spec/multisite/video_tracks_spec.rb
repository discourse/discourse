# frozen_string_literal: true

RSpec.describe "Video captions kept on S3", type: :multisite do
  let(:vtt) { "WEBVTT\n\n00:00:00.000 --> 00:00:02.000\nHello Discourse!\n" }

  before do
    setup_s3
    SiteSetting.video_platform_enabled = true
    SiteSetting.authorized_extensions = "mp4|vtt"
  end

  it "reads an uploaded caption file from the site's own part of the bucket" do
    asset = Fabricate(:video_asset, state: :ready)
    captions = Fabricate(:upload_s3, extension: "vtt", original_filename: "en.vtt")
    track =
      VideoTrack.create!(video_asset: asset, upload: captions, language: "en", label: "English")
    stub_request(:get, "#{SiteSetting.scheme}:#{captions.url}").to_return(status: 200, body: vtt)

    expect(track.content).to eq(vtt)
  end
end
