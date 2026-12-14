# frozen_string_literal: true

RSpec.describe PostSerializer do
  describe "#video_assets" do
    fab!(:reader, :user)
    fab!(:asset) do
      SiteSetting.authorized_extensions = "mp4"
      Fabricate(:direct_video_asset, state: :ready)
    end
    fab!(:public_post) do
      Fabricate(:post, cooked: "<div class=\"video-placeholder-container\"></div>")
    end
    fab!(:private_message_post)

    before { UploadReference.create!(upload: asset.upload, target: public_post) }

    def serialized_video_assets(topic_view: nil)
      described_class
        .new(public_post, scope: reader.guardian, root: false)
        .tap { |serializer| serializer.topic_view = topic_view }
        .as_json[
        :video_assets
      ]
    end

    it "has the videos the post shows, alone or in a topic" do
      expect(serialized_video_assets.map { |video| video[:token] }).to contain_exactly(asset.token)

      topic_view = TopicView.new(public_post.topic_id, reader)
      expect(serialized_video_assets(topic_view:).map { |video| video[:token] }).to contain_exactly(
        asset.token,
      )
    end

    it "leaves out a video kept for a post the reader does not see" do
      asset.upload.update_columns(access_control_post_id: private_message_post.id)

      expect(serialized_video_assets).to be_nil
      expect(
        serialized_video_assets(topic_view: TopicView.new(public_post.topic_id, reader)),
      ).to be_nil
    end

    it "leaves out videos on a hidden post the reader cannot see" do
      public_post.update_columns(hidden: true, hidden_reason_id: 1)

      expect(serialized_video_assets).to be_nil
      expect(
        serialized_video_assets(topic_view: TopicView.new(public_post.topic_id, reader)),
      ).to be_nil
    end

    it "skips an asset removed between topic preload queries" do
      topic_view = TopicView.new(public_post.topic_id, reader)
      VideoAsset.stubs(:where).with(id: [asset.id]).returns(VideoAsset.none)

      expect(topic_view.post_video_assets[public_post.id]).to be_blank
    end

    it "looks for no videos in a topic whose posts show none" do
      public_post.update_columns(cooked: "<p>No video here</p>")
      topic_view = TopicView.new(public_post.topic_id, reader)

      queries = track_sql_queries { topic_view.post_video_assets }

      expect(queries.grep(/video_assets/)).to be_empty
    end
  end
end
