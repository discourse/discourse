# frozen_string_literal: true

RSpec.describe DiscourseNarrativeBot::NewUserNarrative do
  fab!(:welcome_topic) { Fabricate(:topic, title: "Welcome to Discourse") }
  fab!(:narrative_bot) { DiscourseNarrativeBot::Base.new }
  fab!(:discobot_user) { narrative_bot.discobot_user }
  fab!(:discobot_username) { narrative_bot.discobot_username }
  fab!(:first_post) { Fabricate(:post, user: discobot_user) }
  fab!(:user)

  fab!(:topic) do
    Fabricate(
      :private_message_topic,
      first_post: first_post,
      topic_allowed_users: [
        Fabricate.build(:topic_allowed_user, user: discobot_user),
        Fabricate.build(:topic_allowed_user, user: user),
      ],
    )
  end

  fab!(:post) { Fabricate(:post, topic: topic, user: user) }
  fab!(:narrative) { described_class.new }
  fab!(:other_topic, :topic)
  fab!(:other_post) { Fabricate(:post, topic: other_topic) }
  fab!(:skip_trigger) { DiscourseNarrativeBot::TrackSelector.skip_trigger }

  before do
    stub_image_size
    Jobs.run_immediately!
    SiteSetting.discourse_narrative_bot_enabled = true
    Group.refresh_automatic_groups!
  end

  describe "#input" do
    before do
      SiteSetting.title = "This is an awesome site!"
      narrative.set_data(user, state: :begin)
    end

    describe "formatting tutorial" do
      before { narrative.set_data(user, state: :tutorial_formatting, topic_id: topic.id) }

      describe "when post is not in the right topic" do
        it "leaves the formatting tutorial unchanged" do
          other_post
          narrative.expects(:enqueue_timeout_job).with(user).never

          expect { narrative.input(:reply, user, post: other_post) }.to_not change { Post.count }
          expect(narrative.get_data(user)[:state].to_sym).to eq(:tutorial_formatting)
        end
      end

      describe "when post does not contain any formatting" do
        it "reminds the user to format their reply" do
          narrative.expects(:enqueue_timeout_job).with(user)
          narrative.input(:reply, user, post: post)

          expect(Post.last.raw).to eq(
            I18n.t("discourse_narrative_bot.new_user_narrative.formatting.not_found", base_uri: ""),
          )
          expect(narrative.get_data(user)[:state].to_sym).to eq(:tutorial_formatting)
        end
      end

      describe "when user replies to the topic" do
        describe "when reply contains the skip trigger" do
          it "posts the quoting tutorial instructions" do
            post.update!(raw: skip_trigger)
            described_class.any_instance.expects(:enqueue_timeout_job).with(user)

            DiscourseNarrativeBot::TrackSelector.new(:reply, user, post_id: post.id).select

            new_post = Post.last

            expect(new_post.raw).to eq(
              I18n.t(
                "discourse_narrative_bot.new_user_narrative.quoting.instructions",
                base_uri: "",
              ),
            )

            expect(narrative.get_data(user)[:state].to_sym).to eq(:tutorial_quote)
          end
        end
      end

      shared_examples "advancing the formatting tutorial" do |raw:|
        it "acknowledges formatting and starts the quoting tutorial" do
          post.update!(raw: raw)

          narrative.expects(:enqueue_timeout_job).with(user)
          narrative.input(:reply, user, post: post)
          new_post = Post.last

          expected_raw = <<~RAW
            #{I18n.t("discourse_narrative_bot.new_user_narrative.formatting.reply", base_uri: "")}

            #{I18n.t("discourse_narrative_bot.new_user_narrative.quoting.instructions", base_uri: "")}
          RAW

          expect(new_post.raw).to eq(expected_raw.chomp)
          expect(narrative.get_data(user)[:state].to_sym).to eq(:tutorial_quote)
        end
      end

      context "with Markdown bold" do
        include_examples "advancing the formatting tutorial", raw: "**bold**"
      end

      context "with double underscore formatting" do
        include_examples "advancing the formatting tutorial", raw: "__italic__"
      end

      context "with BBCode bold" do
        include_examples "advancing the formatting tutorial", raw: "[b]bold[/b]"
      end

      context "with BBCode italic" do
        include_examples "advancing the formatting tutorial", raw: "[i]italic[/i]"
      end
    end

    describe "quote tutorial" do
      before { narrative.set_data(user, state: :tutorial_quote, topic_id: topic.id) }

      describe "when post is not in the right topic" do
        it "leaves the quoting tutorial unchanged" do
          other_post
          narrative.expects(:enqueue_timeout_job).with(user).never

          expect { narrative.input(:reply, user, post: other_post) }.to_not change { Post.count }
          expect(narrative.get_data(user)[:state].to_sym).to eq(:tutorial_quote)
        end
      end

      describe "when post does not contain any quotes" do
        it "reminds the user to include a quote" do
          narrative.expects(:enqueue_timeout_job).with(user)
          narrative.input(:reply, user, post: post)

          expect(Post.last.raw).to eq(
            I18n.t("discourse_narrative_bot.new_user_narrative.quoting.not_found", base_uri: ""),
          )
          expect(narrative.get_data(user)[:state].to_sym).to eq(:tutorial_quote)
        end
      end

      describe "when user replies to the topic" do
        describe "when reply contains the skip trigger" do
          it "posts the images tutorial instructions" do
            post.update!(raw: skip_trigger)
            described_class.any_instance.expects(:enqueue_timeout_job).with(user)

            DiscourseNarrativeBot::TrackSelector.new(:reply, user, post_id: post.id).select

            new_post = Post.last

            expect(new_post.raw).to eq(
              I18n.t(
                "discourse_narrative_bot.new_user_narrative.images.instructions",
                base_uri: "",
              ),
            )

            expect(narrative.get_data(user)[:state].to_sym).to eq(:tutorial_images)
          end

          it "includes the subfolder in image paths" do
            GlobalSetting.stubs(:relative_url_root).returns("/forum")
            Discourse.stubs(:base_path).returns("/forum")

            post.update!(raw: skip_trigger)

            DiscourseNarrativeBot::TrackSelector.new(:reply, user, post_id: post.id).select

            new_post = Post.last

            expect(new_post.raw).to include("/forum/plugins/discourse-narrative-bot/images")
          end
        end

        describe "when embedded_media_post_allowed_groups does not include the user" do
          before do
            SiteSetting.embedded_media_post_allowed_groups = Group::AUTO_GROUPS[:trust_level_4]
            Group.refresh_automatic_groups!
          end

          it "skips the images tutorial step" do
            post.update!(
              raw:
                "[quote=\"#{post.user}, post:#{post.post_number}, topic:#{topic.id}\"]\n:monkey: :fries:\n[/quote]",
            )

            narrative.expects(:enqueue_timeout_job).with(user)
            narrative.input(:reply, user, post: post)

            expect(narrative.get_data(user)[:state].to_sym).to eq(:tutorial_likes)
          end
        end

        it "acknowledges the quote and starts the images tutorial" do
          post.update!(
            raw:
              "[quote=\"#{post.user}, post:#{post.post_number}, topic:#{topic.id}\"]\n:monkey: :fries:\n[/quote]",
          )

          narrative.expects(:enqueue_timeout_job).with(user)
          narrative.input(:reply, user, post: post)
          new_post = Post.last

          expected_raw = <<~RAW
            #{I18n.t("discourse_narrative_bot.new_user_narrative.quoting.reply", base_uri: "")}

            #{I18n.t("discourse_narrative_bot.new_user_narrative.images.instructions", base_uri: "")}
          RAW

          expect(new_post.raw).to eq(expected_raw.chomp)
          expect(narrative.get_data(user)[:state].to_sym).to eq(:tutorial_images)
        end
      end
    end

    describe "emoji tutorial" do
      before { narrative.set_data(user, state: :tutorial_emoji, topic_id: topic.id) }

      describe "when post is not in the right topic" do
        it "leaves the emoji tutorial unchanged" do
          other_post
          narrative.expects(:enqueue_timeout_job).with(user).never

          expect { narrative.input(:reply, user, post: other_post) }.to_not change { Post.count }
          expect(narrative.get_data(user)[:state].to_sym).to eq(:tutorial_emoji)
        end
      end

      describe "when post does not contain any emoji" do
        it "reminds the user to include an emoji" do
          narrative.expects(:enqueue_timeout_job).with(user)
          narrative.input(:reply, user, post: post)

          expect(Post.last.raw).to eq(
            I18n.t("discourse_narrative_bot.new_user_narrative.emoji.not_found", base_uri: ""),
          )
          expect(narrative.get_data(user)[:state].to_sym).to eq(:tutorial_emoji)
        end
      end

      describe "when user replies to the topic" do
        describe "when reply contains the skip trigger" do
          it "posts the mention tutorial instructions" do
            post.update!(raw: skip_trigger)
            described_class.any_instance.expects(:enqueue_timeout_job).with(user)

            DiscourseNarrativeBot::TrackSelector.new(:reply, user, post_id: post.id).select

            new_post = Post.last

            expect(new_post.raw).to eq(
              I18n.t(
                "discourse_narrative_bot.new_user_narrative.mention.instructions",
                discobot_username: discobot_username,
                base_uri: "",
              ),
            )

            expect(narrative.get_data(user)[:state].to_sym).to eq(:tutorial_mention)
          end
        end
      end

      describe "when user mentions is disabled" do
        before { SiteSetting.enable_mentions = false }

        it "skips the mention tutorial step" do
          post.update!(raw: ":monkey: :fries:")

          narrative.expects(:enqueue_timeout_job).with(user)
          narrative.input(:reply, user, post: post)

          expect(narrative.get_data(user)[:state].to_sym).to eq(:tutorial_formatting)
        end
      end

      it "acknowledges the emoji and starts the mention tutorial" do
        post.update!(raw: ":monkey: :fries:")

        narrative.expects(:enqueue_timeout_job).with(user)
        narrative.input(:reply, user, post: post)
        new_post = Post.last

        expected_raw = <<~RAW
          #{I18n.t("discourse_narrative_bot.new_user_narrative.emoji.reply", base_uri: "")}

          #{
          I18n.t(
            "discourse_narrative_bot.new_user_narrative.mention.instructions",
            discobot_username: discobot_username,
            base_uri: "",
          )
        }
        RAW

        expect(new_post.raw).to eq(expected_raw.chomp)
        expect(narrative.get_data(user)[:state].to_sym).to eq(:tutorial_mention)
      end
    end

    describe "mention tutorial" do
      before { narrative.set_data(user, state: :tutorial_mention, topic_id: topic.id) }

      describe "when post is not in the right topic" do
        it "leaves the mention tutorial unchanged" do
          other_post
          narrative.expects(:enqueue_timeout_job).with(user).never

          expect { narrative.input(:reply, user, post: other_post) }.to_not change { Post.count }
          expect(narrative.get_data(user)[:state].to_sym).to eq(:tutorial_mention)
        end
      end

      describe "when post does not contain any mentions" do
        it "reminds the user to mention discobot" do
          narrative.expects(:enqueue_timeout_job).with(user)
          narrative.input(:reply, user, post: post)

          expect(Post.last.raw).to eq(
            I18n.t(
              "discourse_narrative_bot.new_user_narrative.mention.not_found",
              username: user.username,
              discobot_username: discobot_username,
              base_uri: "",
            ),
          )

          expect(narrative.get_data(user)[:state].to_sym).to eq(:tutorial_mention)
        end
      end

      describe "when reply contains the skip trigger" do
        it "posts the formatting tutorial instructions" do
          post.update!(raw: skip_trigger)
          described_class.any_instance.expects(:enqueue_timeout_job).with(user)

          DiscourseNarrativeBot::TrackSelector.new(:reply, user, post_id: post.id).select

          new_post = Post.last

          expect(new_post.raw).to eq(
            I18n.t(
              "discourse_narrative_bot.new_user_narrative.formatting.instructions",
              discobot_username: discobot_username,
              base_uri: "",
            ),
          )

          expect(narrative.get_data(user)[:state].to_sym).to eq(:tutorial_formatting)
        end
      end

      it "acknowledges the mention and starts the formatting tutorial" do
        post.update!(raw: "@disCoBot hello how are you doing today?")

        narrative.expects(:enqueue_timeout_job).with(user)
        narrative.input(:reply, user, post: post)
        new_post = Post.last

        expected_raw = <<~RAW
          #{I18n.t("discourse_narrative_bot.new_user_narrative.mention.reply", base_uri: "")}

          #{
          I18n.t("discourse_narrative_bot.new_user_narrative.formatting.instructions", base_uri: "")
        }
        RAW

        expect(new_post.raw).to eq(expected_raw.chomp)
        expect(narrative.get_data(user)[:state].to_sym).to eq(:tutorial_formatting)
      end
    end

    describe "flag tutorial" do
      let(:post) { Fabricate(:post, user: discobot_user, topic: topic) }
      let(:another_post) { Fabricate(:post, user: discobot_user, topic: topic) }
      let(:flag) do
        Fabricate(
          :flag_post_action,
          post: post,
          user: user,
          post_action_type_id: PostActionType.types[:inappropriate],
        )
      end
      let(:other_flag) do
        Fabricate(
          :flag_post_action,
          post: another_post,
          user: user,
          post_action_type_id: PostActionType.types[:spam],
        )
      end
      let(:other_post) { Fabricate(:post, user: user, topic: topic) }

      before do
        flag
        narrative.set_data(user, state: :tutorial_flag, topic_id: topic.id)
      end

      describe "when post flagged is not for the right topic" do
        it "leaves the flag tutorial unchanged" do
          narrative.expects(:enqueue_timeout_job).with(user).never
          flag.update!(post: other_post)

          expect { narrative.input(:flag, user, post: flag.post) }.to_not change { Post.count }
          expect(narrative.get_data(user)[:state].to_sym).to eq(:tutorial_flag)
        end
      end

      describe "when post is flagged incorrectly" do
        it "posts the flag reminder and stays on the same step" do
          narrative.expects(:enqueue_timeout_job).with(user).never
          other_flag.update!(post: another_post)
          new_post = Post.last

          expect(new_post.raw).to eq(
            I18n.t("discourse_narrative_bot.new_user_narrative.flag.not_found", base_uri: ""),
          )
          expect(narrative.get_data(user)[:state].to_sym).to eq(:tutorial_flag)
        end
      end

      describe "when post being flagged does not belong to discobot " do
        it "ignores flags on posts that do not belong to discobot" do
          narrative.expects(:enqueue_timeout_job).with(user).never
          flag.update!(post: other_post)

          expect { narrative.input(:flag, user, post: flag.post) }.to_not change { Post.count }
          expect(narrative.get_data(user)[:state].to_sym).to eq(:tutorial_flag)
        end
      end

      describe "when user replies to the topic" do
        it "reminds the user to flag the post" do
          narrative.input(:reply, user, post: other_post)
          new_post = Post.last

          expect(new_post.raw).to eq(
            I18n.t("discourse_narrative_bot.new_user_narrative.flag.not_found", base_uri: ""),
          )
          expect(narrative.get_data(user)[:state].to_sym).to eq(:tutorial_flag)
        end

        describe "when reply contains the skip trigger" do
          it "posts the search tutorial instructions" do
            other_post.update!(raw: skip_trigger)
            described_class.any_instance.expects(:enqueue_timeout_job).with(user)

            DiscourseNarrativeBot::TrackSelector.new(:reply, user, post_id: other_post.id).select

            new_post = Post.last

            expect(new_post.raw).to eq(
              I18n.t(
                "discourse_narrative_bot.new_user_narrative.search.instructions",
                base_uri: "",
              ),
            )

            expect(narrative.get_data(user)[:state].to_sym).to eq(:tutorial_search)
          end
        end
      end

      it "acknowledges and removes the flag before starting the search tutorial" do
        narrative.expects(:enqueue_timeout_job).with(user)

        expect { narrative.input(:flag, user, post: flag.post) }.to change { PostAction.count }.by(
          -1,
        )

        new_post = Post.last

        expected_raw = <<~RAW
          #{
          I18n.t(
            "discourse_narrative_bot.new_user_narrative.flag.reply",
            base_uri: "",
            group_url: Group.find(Group::AUTO_GROUPS[:staff]).full_url,
          )
        }

          #{I18n.t("discourse_narrative_bot.new_user_narrative.search.instructions", base_uri: "")}
        RAW

        expect(new_post.raw).to eq(expected_raw.chomp)
        expect(narrative.get_data(user)[:state].to_sym).to eq(:tutorial_search)
      end
    end

    describe "search tutorial" do
      before { narrative.set_data(user, state: :tutorial_search, topic_id: topic.id) }

      describe "when post is not in the right topic" do
        it "leaves the search tutorial unchanged" do
          other_post
          narrative.expects(:enqueue_timeout_job).with(user).never

          expect { narrative.input(:reply, user, post: other_post) }.to_not change { Post.count }
          expect(narrative.get_data(user)[:state].to_sym).to eq(:tutorial_search)
        end
      end

      describe "when post does not contain the right answer" do
        it "reminds the user to find the search answer" do
          narrative.expects(:enqueue_timeout_job).with(user)
          narrative.input(:reply, user, post: post)

          expect(Post.last.raw).to eq(
            I18n.t("discourse_narrative_bot.new_user_narrative.search.not_found", base_uri: ""),
          )

          expect(narrative.get_data(user)[:state].to_sym).to eq(:tutorial_search)
        end
      end

      describe "when post contain the right answer" do
        let(:post) { Fabricate(:post, user: discobot_user, topic: topic) }
        let(:flag) { Fabricate(:flag_post_action, post: post, user: user) }

        before do
          narrative.set_data(user, state: :tutorial_flag, topic_id: topic.id)

          DiscourseNarrativeBot::TrackSelector.new(:flag, user, post_id: flag.post_id).select

          expect(narrative.get_data(user)[:state].to_sym).to eq(:tutorial_search)

          expect(post.reload.topic.first_post.raw).to include(
            I18n.t(
              "discourse_narrative_bot.new_user_narrative.search.hidden_message",
              base_uri: "",
              search_answer: described_class.search_answer,
            ),
          )
        end

        it "cleans up if the tutorial is skipped" do
          post.update!(raw: skip_trigger)

          expect do
            DiscourseNarrativeBot::TrackSelector.new(:reply, user, post_id: post.id).select
          end.to change { Post.count }.by(1)

          expect(first_post.reload.raw).to eq("Hello world")
          expect(narrative.get_data(user)[:state].to_sym).to eq(:end)
        end

        it "acknowledges the answer and awards the tutorial badge" do
          post.update!(raw: "#{described_class.search_answer} this is a capybara")

          expect do
            DiscourseNarrativeBot::TrackSelector.new(:reply, user, post_id: post.id).select
          end.to change { Post.count }.by(2)

          new_post = topic.ordered_posts.last(2).first

          expect(new_post.raw).to eq(
            I18n.t(
              "discourse_narrative_bot.new_user_narrative.search.reply",
              search_url: "#{Discourse.base_url}/search",
              base_uri: "",
            ).chomp,
          )

          expect(first_post.reload.raw).to eq("Hello world")

          expect(narrative.get_data(user)).to include(
            "state" => "end",
            "topic_id" => new_post.topic_id,
            "track" => described_class.to_s,
          )

          expect(
            user.badges.where(name: DiscourseNarrativeBot::NewUserNarrative.badge_name).exists?,
          ).to eq(true)
        end

        it "accepts a raw emoji" do
          post.update!(
            raw: "#{described_class.search_answer_emoji} this is the emoji you mentioned",
          )

          expect do
            DiscourseNarrativeBot::TrackSelector.new(:reply, user, post_id: post.id).select
          end.to change { Post.count }.by(2)

          new_post = topic.ordered_posts.last(2).first

          expect(new_post.raw).to eq(
            I18n.t(
              "discourse_narrative_bot.new_user_narrative.search.reply",
              search_url: "#{Discourse.base_url}/search",
              base_uri: "",
            ).chomp,
          )
        end
      end
    end
  end
end
