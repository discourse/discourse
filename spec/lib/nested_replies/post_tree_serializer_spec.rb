# frozen_string_literal: true

RSpec.describe NestedReplies::PostTreeSerializer do
  fab!(:user)
  fab!(:ignored_user, :user)
  fab!(:topic) { Fabricate(:topic, user: user) }
  fab!(:op) { Fabricate(:post, topic: topic, user: user, post_number: 1) }

  let(:topic_view) do
    TopicView.new(topic.id, user, skip_custom_fields: true, skip_post_loading: true)
  end

  before { SiteSetting.nested_replies_enabled = true }

  def serializer_for(viewer)
    described_class.new(topic: topic, topic_view: topic_view, guardian: Guardian.new(viewer))
  end

  describe "#serialize_post" do
    fab!(:reply) do
      Fabricate(:post, topic: topic, user: ignored_user, reply_to_post_number: 1, raw: "secret")
    end

    context "when the viewer has ignored the author" do
      before { Fabricate(:ignored_user, user: user, ignored_user: ignored_user) }

      it "marks it as an ignored_post_placeholder, clears content, keeps metadata" do
        json = serializer_for(user).serialize_post(reply, {})

        expect(json[:ignored_post_placeholder]).to eq(true)
        expect(json[:cooked]).to eq("")
        expect(json[:raw]).to be_nil
        expect(json[:actions_summary]).to eq([])
        expect(json[:username]).to eq(ignored_user.username)
        expect(json).to include(:id, :post_number, :reply_to_post_number, :avatar_template)
      end
    end

    context "when the viewer has not ignored the author" do
      it "returns the full post JSON" do
        json = serializer_for(user).serialize_post(reply, {})

        expect(json).not_to have_key(:ignored_post_placeholder)
        expect(json[:cooked]).to include("secret")
      end
    end

    context "when the viewer is anonymous" do
      it "returns the full post JSON" do
        json = serializer_for(nil).serialize_post(reply, {})

        expect(json).not_to have_key(:ignored_post_placeholder)
        expect(json[:cooked]).to include("secret")
      end
    end

    context "when the ignored author wrote the OP (post_number == 1)" do
      before { Fabricate(:ignored_user, user: user, ignored_user: ignored_user) }

      it "does not placeholder the OP (client-side firstPost handles it)" do
        op.update!(user: ignored_user)

        json = serializer_for(user).serialize_post(op, {})

        expect(json).not_to have_key(:ignored_post_placeholder)
        expect(json[:cooked]).to be_present
      end
    end

    context "when the post is both deleted and from an ignored author" do
      before { Fabricate(:ignored_user, user: user, ignored_user: ignored_user) }

      it "prefers the deleted_post_placeholder path" do
        reply.trash!(user)

        json = serializer_for(user).serialize_post(reply.reload, {})

        expect(json[:deleted_post_placeholder]).to eq(true)
        expect(json).not_to have_key(:ignored_post_placeholder)
      end
    end

    describe "avatar_color" do
      it "uses the letter avatar colour when the author has no uploaded avatar" do
        json = serializer_for(user).serialize_post(reply, {})

        expect(json[:avatar_color]).to eq(
          User.letter_avatar_color(User.normalize_username(ignored_user.username)),
        )
      end

      it "uses the dominant colour of an uploaded avatar" do
        upload = Fabricate(:image_upload, dominant_color: "a1b2c3")
        ignored_user.update!(uploaded_avatar: upload)

        json = serializer_for(user).serialize_post(reply.reload, {})

        expect(json[:avatar_color]).to eq("a1b2c3")
      end

      it "is nil when the uploaded avatar has no dominant colour yet" do
        upload = Fabricate(:image_upload)
        upload.update_column(:dominant_color, nil)
        ignored_user.update!(uploaded_avatar: upload)

        json = serializer_for(user).serialize_post(reply.reload, {})

        expect(json[:avatar_color]).to be_nil
      end

      it "is nil when custom default avatars are configured" do
        SiteSetting.default_avatars = "https://example.com/avatar.png"

        json = serializer_for(user).serialize_post(reply, {})

        expect(json[:avatar_color]).to be_nil
      end
    end
  end

  describe "#serialize_tree" do
    fab!(:root_post) { Fabricate(:post, topic: topic, user: user, reply_to_post_number: nil) }
    fab!(:child_post) do
      Fabricate(:post, topic: topic, user: user, reply_to_post_number: root_post.post_number)
    end
    fab!(:grandchild_post) do
      Fabricate(:post, topic: topic, user: user, reply_to_post_number: child_post.post_number)
    end

    it "serializes a normal tree unchanged" do
      children_map = {
        root_post.post_number => [child_post],
        child_post.post_number => [grandchild_post],
      }

      json = serializer_for(user).serialize_tree(root_post, children_map, {})

      expect(json[:post_number]).to eq(root_post.post_number)
      expect(json[:children].map { |child| child[:post_number] }).to eq([child_post.post_number])
      expect(json[:children].first[:children].map { |child| child[:post_number] }).to eq(
        [grandchild_post.post_number],
      )
      expect(json[:children].first[:children].first[:children]).to eq([])
    end

    it "drops a post that is its own parent" do
      children_map = { root_post.post_number => [root_post] }

      json = serializer_for(user).serialize_tree(root_post, children_map, {})

      expect(json[:post_number]).to eq(root_post.post_number)
      expect(json[:children]).to eq([])
    end

    it "cuts off a multi-post cycle" do
      children_map = {
        root_post.post_number => [child_post],
        child_post.post_number => [root_post],
      }

      json = serializer_for(user).serialize_tree(root_post, children_map, {})

      expect(json[:children].map { |child| child[:post_number] }).to eq([child_post.post_number])
      expect(json[:children].first[:children]).to eq([])
    end
  end

  describe "#serialize_topic" do
    fab!(:reply) { Fabricate(:post, topic: topic, user: user, reply_to_post_number: 1) }

    it "does not serialize post_stream posts when topic_view has preloaded posts" do
      topic_view.reset_post_collection(posts: [op, reply])
      allow(PostSerializer).to receive(:new).and_call_original

      json = serializer_for(user).serialize_topic

      expect(PostSerializer).not_to have_received(:new)
      expect(json).not_to have_key(:post_stream)
      expect(json).not_to have_key(:timeline_lookup)
      expect(json).not_to have_key(:user_badges)
      expect(json[:id]).to eq(topic.id)
    end
  end

  describe "#serialize_post base_can_act_opts memoization" do
    fab!(:reply_1) { Fabricate(:post, topic: topic, user: user, reply_to_post_number: 1) }
    fab!(:reply_2) { Fabricate(:post, topic: topic, user: user, reply_to_post_number: 1) }

    it "builds base_can_act_opts once and reuses it across posts" do
      allow(PostStreamSerializerMixin).to receive(:build_base_can_act_opts).and_call_original

      serializer = serializer_for(user)
      serializer.serialize_post(reply_1, {})
      serializer.serialize_post(reply_2, {})

      expect(PostStreamSerializerMixin).to have_received(:build_base_can_act_opts).once
    end
  end
end
