# frozen_string_literal: true

require_relative "../fabricators/reaction_fabricator"
require_relative "../fabricators/reaction_user_fabricator"

describe TopicViewSerializer do
  before { SiteSetting.discourse_reactions_enabled = true }

  context "with reactions and shadow like" do
    fab!(:user_1, :user)
    fab!(:user_2, :user)
    fab!(:post_1) { Fabricate(:post, user: user_1) }
    fab!(:post_2) { Fabricate(:post, user: user_1, topic: post_1.topic) }
    fab!(:otter) { Fabricate(:reaction, post: post_1, reaction_value: "otter") }
    fab!(:reaction_user1) { Fabricate(:reaction_user, reaction: otter, user: user_1) }
    fab!(:reaction_user2) { Fabricate(:reaction_user, reaction: otter, user: user_2) }
    fab!(:like_1) do
      Fabricate(
        :post_action,
        post: post_1,
        user: user_1,
        post_action_type_id: PostActionType::LIKE_POST_ACTION_ID,
      )
    end
    fab!(:like_2) do
      Fabricate(
        :post_action,
        post: post_1,
        user: user_2,
        post_action_type_id: PostActionType::LIKE_POST_ACTION_ID,
      )
    end
    let(:topic) { post_1.topic }
    let(:topic_view) { TopicView.new(topic) }

    it "shows valid reactions and user reactions" do
      SiteSetting.discourse_reactions_like_icon = "heart"
      SiteSetting.discourse_reactions_enabled_reactions =
        "laughing|heart|open_mouth|cry|angry|thumbsup|thumbsdown"
      json = TopicViewSerializer.new(topic_view, scope: Guardian.new(user_1), root: false).as_json
      expect(json[:valid_reactions]).to eq(
        %w[laughing heart open_mouth cry angry thumbsup thumbsdown].to_set,
      )
      expect(json[:post_stream][:posts][0][:reactions]).to eq(
        [{ id: "otter", type: :emoji, count: 2 }],
      )

      expect(json[:post_stream][:posts][0][:reaction_users_count]).to eq(2)
    end

    it "doesn't count deleted likes" do
      SiteSetting.discourse_reactions_like_icon = "heart"

      json = TopicViewSerializer.new(topic_view, scope: Guardian.new(user_2), root: false).as_json

      expect(json[:post_stream][:posts][1][:reaction_users_count]).to eq(0)

      DiscourseReactions::ReactionManager.new(
        reaction_value: "heart",
        user: user_2,
        post: post_2,
      ).toggle!
      json =
        TopicViewSerializer.new(
          TopicView.new(topic),
          scope: Guardian.new(user_2),
          root: false,
        ).as_json

      expect(json[:post_stream][:posts][1][:reaction_users_count]).to eq(1)

      DiscourseReactions::ReactionManager.new(
        reaction_value: "heart",
        user: user_2,
        post: post_2,
      ).toggle!
      json =
        TopicViewSerializer.new(
          TopicView.new(topic),
          scope: Guardian.new(user_2),
          root: false,
        ).as_json

      expect(json[:post_stream][:posts][1][:reaction_users_count]).to eq(0)
    end
  end

  context "with ignored users" do
    fab!(:viewer, :user)
    fab!(:other_user, :user)
    fab!(:ignored, :user)
    fab!(:another_ignored, :user)
    fab!(:post_1, :post)
    fab!(:post_2) { Fabricate(:post, topic: post_1.topic) }
    fab!(:otter) { Fabricate(:reaction, post: post_1, reaction_value: "otter") }
    fab!(:heart) { Fabricate(:reaction, post: post_1, reaction_value: "heart") }
    fab!(:reaction_user_other) { Fabricate(:reaction_user, reaction: otter, user: other_user) }
    fab!(:reaction_user_ignored) { Fabricate(:reaction_user, reaction: otter, user: ignored) }
    fab!(:reaction_user_heart_ignored) do
      Fabricate(:reaction_user, reaction: heart, user: another_ignored)
    end
    fab!(:ignored_user_record) { Fabricate(:ignored_user, user: viewer, ignored_user: ignored) }
    fab!(:another_ignored_user_record) do
      Fabricate(:ignored_user, user: viewer, ignored_user: another_ignored)
    end
    fab!(:like_other_post_2) do
      Fabricate(
        :post_action,
        post: post_2,
        user: other_user,
        post_action_type_id: PostActionType::LIKE_POST_ACTION_ID,
      )
    end
    fab!(:like_ignored_post_2) do
      Fabricate(
        :post_action,
        post: post_2,
        user: ignored,
        post_action_type_id: PostActionType::LIKE_POST_ACTION_ID,
      )
    end

    let(:topic) { post_1.topic }
    let(:serialized_topic_view) do
      described_class.new(
        TopicView.new(topic, viewer),
        scope: Guardian.new(viewer),
        root: false,
      ).as_json
    end

    before do
      SiteSetting.discourse_reactions_like_icon = "heart"
      SiteSetting.discourse_reactions_enabled_reactions = "otter|heart"
    end

    it "excludes ignored users from preloaded :reactions" do
      posts = serialized_topic_view[:post_stream][:posts]
      expect(posts[0][:reactions]).to contain_exactly({ id: "otter", type: :emoji, count: 1 })
      expect(posts[1][:reactions]).to contain_exactly({ id: "heart", type: :emoji, count: 1 })
    end

    it "excludes ignored users from preloaded :reaction_users_count" do
      posts = serialized_topic_view[:post_stream][:posts]
      expect(posts[0][:reaction_users_count]).to eq(1)
      expect(posts[1][:reaction_users_count]).to eq(1)
    end

    it "still shows global counts for anonymous viewers" do
      json = TopicViewSerializer.new(TopicView.new(topic), scope: Guardian.new, root: false).as_json

      posts = json[:post_stream][:posts]
      expect(posts[0][:reactions]).to contain_exactly(
        { id: "otter", type: :emoji, count: 2 },
        { id: "heart", type: :emoji, count: 1 },
      )
      expect(posts[0][:reaction_users_count]).to eq(3)
      expect(posts[1][:reaction_users_count]).to eq(2)
    end

    it "still shows global counts for viewers with no ignored users" do
      json =
        described_class.new(
          TopicView.new(topic, other_user),
          scope: Guardian.new(other_user),
          root: false,
        ).as_json

      posts = json[:post_stream][:posts]
      expect(posts[0][:reactions]).to contain_exactly(
        { id: "otter", type: :emoji, count: 2 },
        { id: "heart", type: :emoji, count: 1 },
      )
      expect(posts[0][:reaction_users_count]).to eq(3)
      expect(posts[1][:reaction_users_count]).to eq(2)
    end
  end

  describe "only shadow like" do
    fab!(:user_1, :user)
    fab!(:post_1) { Fabricate(:post, user: user_1) }
    fab!(:like_1) do
      Fabricate(
        :post_action,
        post: post_1,
        user: user_1,
        post_action_type_id: PostActionType::LIKE_POST_ACTION_ID,
      )
    end
    let(:topic) { post_1.topic }
    let(:topic_view) { TopicView.new(topic) }

    it "shows valid reactions and user reactions" do
      SiteSetting.discourse_reactions_like_icon = "heart"
      json = TopicViewSerializer.new(topic_view, scope: Guardian.new(user_1), root: false).as_json
      expect(json[:post_stream][:posts][0][:reactions]).to eq(
        [{ id: "heart", type: :emoji, count: 1 }],
      )

      expect(json[:post_stream][:posts][0][:reaction_users_count]).to eq(1)
    end
  end

  describe "preload query avoidance" do
    fab!(:viewer, :user)
    fab!(:post_1, :post)
    fab!(:post_2) { Fabricate(:post, topic: post_1.topic) }

    it "skips ignored_users and aggregate reaction queries when posts have no likes or reactions" do
      posts = Post.where(id: [post_1.id, post_2.id]).to_a
      fresh_viewer = User.find(viewer.id)

      queries =
        track_sql_queries do
          result =
            DiscourseReactions::ReactionsSerializerHelpers.preload_post_reactions(
              posts,
              fresh_viewer,
            )
          expect(result[:reactions]).to eq({ post_1.id => [], post_2.id => [] })
          expect(result[:reaction_users_count]).to eq({ post_1.id => 0, post_2.id => 0 })
        end

      expect(queries.length).to eq(2)
      expect(queries.any? { |q| q.include?("ignored_users") }).to eq(false)
      expect(queries.any? { |q| q.include?("UNION ALL") }).to eq(false)
      posts.each do |post|
        expect(post.reaction_users_count).to eq(0)
        expect(post.post_actions_with_reaction_users).to eq({})
        expect(post.precomputed_reactions).to eq([])
      end
    end

    it "skips reaction-user join query when posts only have likes" do
      Fabricate(
        :post_action,
        post: post_1,
        user: viewer,
        post_action_type_id: PostActionType::LIKE_POST_ACTION_ID,
      )
      posts = Post.where(id: [post_1.id, post_2.id]).to_a
      fresh_viewer = User.find(viewer.id)

      queries =
        track_sql_queries do
          result =
            DiscourseReactions::ReactionsSerializerHelpers.preload_post_reactions(
              posts,
              fresh_viewer,
            )
          expect(result[:reactions][post_1.id]).to eq(
            [{ id: DiscourseReactions::Reaction.main_reaction_id, type: :emoji, count: 1 }],
          )
          expect(result[:reactions][post_2.id]).to eq([])
          expect(result[:reaction_users_count][post_1.id]).to eq(1)
        end

      expect(
        queries.grep(/LEFT JOIN discourse_reactions_reaction_users ON .*post_actions/),
      ).to be_empty
    end

    it "skips likes queries when posts only have custom reactions" do
      otter = Fabricate(:reaction, post: post_1, reaction_value: "otter")
      Fabricate(:reaction_user, reaction: otter, user: viewer)
      posts = Post.where(id: [post_1.id, post_2.id]).to_a
      fresh_viewer = User.find(viewer.id)

      queries =
        track_sql_queries do
          result =
            DiscourseReactions::ReactionsSerializerHelpers.preload_post_reactions(
              posts,
              fresh_viewer,
            )
          expect(result[:reactions][post_1.id]).to eq([{ id: "otter", type: :emoji, count: 1 }])
          expect(result[:reactions][post_2.id]).to eq([])
          expect(result[:reaction_users_count][post_1.id]).to eq(1)
        end

      expect(
        queries.grep(/NOT EXISTS|LEFT JOIN discourse_reactions_reaction_users ON .*post_actions/),
      ).to be_empty
    end

    it "counts likes added after a post's actions were loaded" do
      loaded_post = Post.includes(:post_actions, :reactions).find(post_1.id)
      Fabricate(
        :post_action,
        post: post_1,
        user: viewer,
        post_action_type_id: PostActionType::LIKE_POST_ACTION_ID,
      )

      result =
        DiscourseReactions::ReactionsSerializerHelpers.preload_post_reactions([loaded_post], nil)

      expect(result[:reaction_users_count][loaded_post.id]).to eq(1)
    end
  end
end
