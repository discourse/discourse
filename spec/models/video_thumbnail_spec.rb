# frozen_string_literal: true

RSpec.describe VideoThumbnail do
  fab!(:video) { Fabricate(:upload, extension: "mp4") }

  describe ".link" do
    it "links a thumbnail named after a video's SHA1 to that video" do
      thumbnail = Fabricate(:image_upload, user: video.user, original_filename: "#{video.sha1}.png")

      described_class.link(thumbnail)

      expect(described_class.for_video(video)).to eq(thumbnail)
    end

    it "keeps the first thumbnail when another one is uploaded for the same video" do
      first = Fabricate(:image_upload, user: video.user, original_filename: "#{video.sha1}.png")
      second = Fabricate(:image_upload, user: video.user, original_filename: "#{video.sha1}.png")

      described_class.link(first)
      described_class.link(second)

      expect(described_class.for_video(video)).to eq(first)
    end

    it "links a new thumbnail once the first one has been destroyed" do
      Fabricate(:video_thumbnail, upload: video).thumbnail_upload.destroy!
      thumbnail = Fabricate(:image_upload, user: video.user, original_filename: "#{video.sha1}.png")

      described_class.link(thumbnail)

      expect(described_class.for_video(video)).to eq(thumbnail)
    end

    it "does not link a thumbnail named after an upload that is not a video" do
      image = Fabricate(:image_upload)
      thumbnail = Fabricate(:image_upload, user: image.user, original_filename: "#{image.sha1}.png")

      described_class.link(thumbnail)

      expect(described_class.for_video(image)).to eq(nil)
    end

    it "does not link a thumbnail whose name matches no upload" do
      thumbnail = Fabricate(:image_upload, original_filename: "screenshot.png")

      expect { described_class.link(thumbnail) }.not_to change { described_class.count }
    end
  end

  describe ".by_video_sha1" do
    fab!(:other_video) { Fabricate(:upload, extension: "mp4") }

    it "returns the thumbnail of each video that has one" do
      thumbnail = Fabricate(:video_thumbnail, upload: video).thumbnail_upload

      expect(described_class.by_video_sha1([video.sha1, other_video.sha1])).to eq(
        video.sha1 => thumbnail,
      )
    end
  end
end
