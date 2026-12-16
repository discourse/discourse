# frozen_string_literal: true

RSpec.describe VideoThumbnail do
  fab!(:video) { Fabricate(:upload, extension: "mp4") }

  describe ".link" do
    it "links a thumbnail named after a video's SHA1 to that video" do
      thumbnail = Fabricate(:image_upload, original_filename: "#{video.sha1}.png")

      described_class.link(thumbnail)

      expect(described_class.latest_for(video)).to eq(thumbnail)
    end

    it "does not link a thumbnail named after an upload that is not a video" do
      image = Fabricate(:image_upload)
      thumbnail = Fabricate(:image_upload, original_filename: "#{image.sha1}.png")

      described_class.link(thumbnail)

      expect(described_class.latest_for(image)).to eq(nil)
    end

    it "does not link a thumbnail whose name matches no upload" do
      thumbnail = Fabricate(:image_upload, original_filename: "screenshot.png")

      expect { described_class.link(thumbnail) }.not_to change { described_class.count }
    end
  end

  describe ".latest_by_video_sha1" do
    fab!(:other_video) { Fabricate(:upload, extension: "mp4") }

    it "returns the newest thumbnail of each video that has one" do
      Fabricate(:video_thumbnail, upload: video)
      newest = Fabricate(:video_thumbnail, upload: video).thumbnail_upload

      expect(described_class.latest_by_video_sha1([video.sha1, other_video.sha1])).to eq(
        video.sha1 => newest,
      )
    end

    it "falls back to an older thumbnail when the newest upload is destroyed" do
      older = Fabricate(:video_thumbnail, upload: video).thumbnail_upload
      Fabricate(:video_thumbnail, upload: video).thumbnail_upload.destroy!

      expect(described_class.latest_by_video_sha1([video.sha1])).to eq(video.sha1 => older)
    end
  end
end
