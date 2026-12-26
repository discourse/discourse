# coding: utf-8
# frozen_string_literal: true

RSpec.describe TopicsController do
  fab!(:topic)
  fab!(:dest_topic, :topic)
  fab!(:invisible_topic) { Fabricate(:topic, visible: false) }

  fab!(:pm, :private_message_topic)

  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:user_2) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:post_author1) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:post_author2, :user)
  fab!(:post_author3, :user)
  fab!(:post_author4, :user)
  fab!(:post_author5, :user)
  fab!(:post_author6, :user)
  fab!(:moderator)
  fab!(:admin)
  fab!(:trust_level_0)
  fab!(:trust_level_1)
  fab!(:trust_level_4)

  fab!(:category)
  fab!(:tracked_category, :category)
  fab!(:shared_drafts_category, :category)
  fab!(:staff_category) do
    Fabricate(:category).tap do |staff_category|
      staff_category.set_permissions(staff: :full)
      staff_category.save!
    end
  end

  fab!(:group_user) { Fabricate(:group_user, user:) }
  fab!(:tag)

  before { SiteSetting.personal_message_enabled_groups = Group::AUTO_GROUPS[:everyone] }

  describe "#reset_new" do
    def dismissed_topic_ids(messages)
      message =
        messages.find do |published|
          published.data["message_type"] == TopicTrackingState::DISMISS_NEW_MESSAGE_TYPE
        end
      message&.data&.dig("payload", "topic_ids")
    end

    context "when a user is not signed in" do
      it "requires authentication" do
        put "/topics/reset-new.json"
        expect(response.status).to eq(403)
      end
    end

    context "when a user is signed in" do
      before do
        user.user_stat.update_column(:new_since, 2.years.ago)
        CategoryUser.set_notification_level_for_category(
          user,
          NotificationLevels.all[:tracking],
          tracked_category.id,
        )
        sign_in(user)
      end

      let(:old_date) { 2.years.ago }

      it "only changes `new_since` when tracked is not requested" do
        messages =
          MessageBus.track_publish(TopicTrackingState.unread_channel_key(user.id)) do
            put "/topics/reset-new.json?tracked=true"
            expect(response.status).to eq(200)
          end

        expect(dismissed_topic_ids(messages)).to be_nil
        expect(user.reload.user_stat.new_since.to_date).to eq(old_date.to_date)
        expect(DismissedTopicUser.where(user: user)).to be_empty

        messages =
          MessageBus.track_publish(TopicTrackingState.unread_channel_key(user.id)) do
            put "/topics/reset-new.json"
            expect(response.status).to eq(200)
          end

        expect(dismissed_topic_ids(messages)).to be_nil
        expect(user.reload.user_stat.new_since.to_date).not_to eq(old_date.to_date)
      end

      it "creates dismissed topic records only for tracked new topics" do
        tracked_topic = create_post(category: tracked_category, user: post_author1).topic
        create_post(user: post_author1)

        expect do
          put "/topics/reset-new.json?tracked=true", params: { dismiss_topics: true }
        end.to change {
          DismissedTopicUser.where(user_id: user.id, topic_id: tracked_topic.id).count
        }.by(1)
        expect(DismissedTopicUser.where(user: user).count).to eq(1)
      end

      it "dismisses tracked new topics across pagination, explicit ids and tracked=false" do
        tracked_topics =
          Array.new(5) { create_post(category: tracked_category, user: post_author1).topic }
        extra_topics = [
          create_post(user: post_author1).topic,
          create_post(user: post_author1).topic,
        ]
        tracked_topic_ids = tracked_topics.map(&:id)
        all_topic_ids = tracked_topic_ids + extra_topics.map(&:id)

        stub_const(TopicQuery, "DEFAULT_PER_PAGE_COUNT", 2) do
          put "/topics/reset-new.json?tracked=true",
              params: {
                dismiss_topics: true,
                topic_ids: tracked_topic_ids.first(4),
              }
        end
        expect(DismissedTopicUser.where(user: user, topic_id: tracked_topic_ids).count).to eq(4)
        DismissedTopicUser.where(user: user).delete_all

        stub_const(TopicQuery, "DEFAULT_PER_PAGE_COUNT", 2) do
          put "/topics/reset-new.json?tracked=true", params: { dismiss_topics: true }
        end
        expect(DismissedTopicUser.where(user: user, topic_id: tracked_topic_ids).count).to eq(5)
        DismissedTopicUser.where(user: user).delete_all

        DismissedTopicUser.create!(user_id: user.id, topic_id: all_topic_ids[0])
        DismissedTopicUser.create!(user_id: user.id, topic_id: all_topic_ids[1])
        old_new_since = user.user_stat.new_since

        expect do
          put "/topics/reset-new.json?tracked=false", params: { dismiss_topics: true }
        end.to change {
          DismissedTopicUser.where(user_id: user.id, topic_id: all_topic_ids).count
        }.by(5)

        expect(DismissedTopicUser.where(user: user, topic_id: all_topic_ids).count).to eq(7)
        expect(user.reload.user_stat.new_since > old_new_since).to eq(true)
      end

      it "dismisses new topics for a category and its descendants" do
        SiteSetting.max_category_nesting = 3
        subcategory = Fabricate(:category, parent_category_id: category.id)
        sub_subcategory = Fabricate(:category, parent_category_id: subcategory.id)
        category_topic = Fabricate(:topic, category: category)
        subcategory_topic = Fabricate(:topic, category: subcategory)
        sub_subcategory_topic = Fabricate(:topic, category: sub_subcategory)
        channel = TopicTrackingState.unread_channel_key(user.id)

        messages =
          MessageBus.track_publish(channel) do
            put "/topics/reset-new.json", params: { dismiss_topics: true, category_id: category.id }
            expect(response.status).to eq(200)
          end
        expect(dismissed_topic_ids(messages)).to eq([category_topic.id])
        expect(DismissedTopicUser.where(user: user).pluck(:topic_id)).to eq([category_topic.id])

        DismissedTopicUser.where(user: user).delete_all
        SiteSetting.max_category_nesting = 2

        messages =
          MessageBus.track_publish(channel) do
            put "/topics/reset-new.json",
                params: {
                  dismiss_topics: true,
                  category_id: category.id,
                  include_subcategories: true,
                }
            expect(response.status).to eq(200)
          end
        expect(dismissed_topic_ids(messages)).to contain_exactly(
          category_topic.id,
          subcategory_topic.id,
        )
        expect(DismissedTopicUser.where(user: user).pluck(:topic_id)).to contain_exactly(
          category_topic.id,
          subcategory_topic.id,
        )

        DismissedTopicUser.where(user: user).delete_all
        SiteSetting.max_category_nesting = 3

        messages =
          MessageBus.track_publish(channel) do
            put "/topics/reset-new.json",
                params: {
                  dismiss_topics: true,
                  category_id: category.id,
                  include_subcategories: true,
                }
            expect(response.status).to eq(200)
          end
        expect(dismissed_topic_ids(messages)).to contain_exactly(
          category_topic.id,
          subcategory_topic.id,
          sub_subcategory_topic.id,
        )
        expect(DismissedTopicUser.where(user: user).pluck(:topic_id)).to contain_exactly(
          category_topic.id,
          subcategory_topic.id,
          sub_subcategory_topic.id,
        )
      end

      context "when the category has private child categories" do
        fab!(:category)
        fab!(:group)
        fab!(:private_child_category) do
          Fabricate(:private_category, parent_category: category, group: group)
        end
        fab!(:public_child_category) { Fabricate(:category, parent_category: category) }
        fab!(:topic_in_private_child_category) do
          Fabricate(:topic, category: private_child_category)
        end
        fab!(:topic_in_public_child_category) { Fabricate(:topic, category: public_child_category) }

        it "only dismisses topics in private child categories the user can see" do
          channel = TopicTrackingState.unread_channel_key(user.id)

          messages =
            MessageBus.track_publish(channel) do
              put "/topics/reset-new.json",
                  params: {
                    dismiss_topics: true,
                    category_id: category.id,
                    include_subcategories: true,
                  }
              expect(response.status).to eq(200)
            end
          expect(messages.size).to eq(1)
          expect(messages[0].user_ids).to eq([user.id])
          expect(dismissed_topic_ids(messages)).to eq([topic_in_public_child_category.id])
          expect(DismissedTopicUser.where(user: user).pluck(:topic_id)).to eq(
            [topic_in_public_child_category.id],
          )

          group.add(user)
          DismissedTopicUser.where(user: user).delete_all

          messages =
            MessageBus.track_publish(channel) do
              put "/topics/reset-new.json",
                  params: {
                    dismiss_topics: true,
                    category_id: category.id,
                    include_subcategories: true,
                  }
              expect(response.status).to eq(200)
            end
          expect(messages.size).to eq(1)
          expect(messages[0].user_ids).to eq([user.id])
          expect(dismissed_topic_ids(messages)).to contain_exactly(
            topic_in_public_child_category.id,
            topic_in_private_child_category.id,
          )
          expect(DismissedTopicUser.where(user: user).pluck(:topic_id)).to contain_exactly(
            topic_in_public_child_category.id,
            topic_in_private_child_category.id,
          )
        end
      end

      context "when the category is private" do
        fab!(:group)
        fab!(:private_category) { Fabricate(:private_category, group: group) }
        fab!(:topic_in_private_category) { Fabricate(:topic, category: private_category) }

        it "dismisses and publishes only when the user can access the category" do
          messages =
            MessageBus.track_publish do
              put "/topics/reset-new.json",
                  params: {
                    dismiss_topics: true,
                    category_id: private_category.id,
                  }
              expect(response.status).to eq(200)
            end
          expect(messages.size).to eq(0)
          expect(DismissedTopicUser.where(user: user).count).to eq(0)

          group.add(user)

          messages =
            MessageBus.track_publish do
              put "/topics/reset-new.json",
                  params: {
                    dismiss_topics: true,
                    category_id: private_category.id,
                  }
            end
          expect(response.status).to eq(200)
          expect(messages.size).to eq(1)
          expect(messages[0].channel).to eq(TopicTrackingState.unread_channel_key(user.id))
          expect(messages[0].user_ids).to eq([user.id])
          expect(dismissed_topic_ids(messages)).to eq([topic_in_private_category.id])
          expect(DismissedTopicUser.where(user: user).pluck(:topic_id)).to eq(
            [topic_in_private_category.id],
          )
        end
      end

      context "with tag" do
        fab!(:tag_topic, :topic)
        fab!(:topic_tag) { Fabricate(:topic_tag, topic: tag_topic, tag: tag) }

        it "dismisses topics for tag" do
          messages =
            MessageBus.track_publish(TopicTrackingState.unread_channel_key(user.id)) do
              put "/topics/reset-new.json?tag_name=#{tag.name}", params: { dismiss_topics: true }
              expect(response.status).to eq(200)
            end
          expect(dismissed_topic_ids(messages)).to eq([tag_topic.id])
          expect(DismissedTopicUser.where(user: user).pluck(:topic_id)).to eq([tag_topic.id])
        end

        context "when the tag is restricted" do
          fab!(:restricted_tag) { Fabricate(:tag, name: "restricted-tag") }
          fab!(:topic_with_restricted_tag) { Fabricate(:topic, tags: [restricted_tag]) }
          fab!(:group)
          fab!(:topic_without_tag, :topic)
          fab!(:tag_group) do
            Fabricate(
              :tag_group,
              name: "Restricted Tag Group",
              tag_names: ["restricted-tag"],
              permissions: [[group, TagGroupPermission.permission_types[:full]]],
            )
          end

          it "respects the tag param only when the user can see the tag" do
            messages =
              MessageBus.track_publish do
                put "/topics/reset-new.json",
                    params: {
                      dismiss_topics: true,
                      tag_name: restricted_tag.name,
                    }
              end
            expect(messages.size).to eq(1)
            expect(dismissed_topic_ids(messages)).to contain_exactly(
              topic_with_restricted_tag.id,
              tag_topic.id,
              topic_without_tag.id,
            )
            expect(DismissedTopicUser.where(user: user).pluck(:topic_id)).to contain_exactly(
              topic_with_restricted_tag.id,
              tag_topic.id,
              topic_without_tag.id,
            )

            group.add(user)
            DismissedTopicUser.where(user: user).delete_all

            messages =
              MessageBus.track_publish do
                put "/topics/reset-new.json",
                    params: {
                      dismiss_topics: true,
                      tag_name: restricted_tag.name,
                    }
              end
            expect(messages.size).to eq(1)
            expect(dismissed_topic_ids(messages)).to contain_exactly(topic_with_restricted_tag.id)
            expect(DismissedTopicUser.where(user: user).pluck(:topic_id)).to contain_exactly(
              topic_with_restricted_tag.id,
            )
          end
        end
      end

      context "with tag and category" do
        fab!(:tag_topic, :topic)
        fab!(:topic_tag) { Fabricate(:topic_tag, topic: tag_topic, tag: tag) }
        fab!(:tag_and_category_topic) { Fabricate(:topic, category: category) }
        fab!(:topic_tag2) { Fabricate(:topic_tag, topic: tag_and_category_topic, tag: tag) }

        it "dismisses topics matching both tag and category" do
          messages =
            MessageBus.track_publish(TopicTrackingState.unread_channel_key(user.id)) do
              put "/topics/reset-new.json?tag_name=#{tag.name}&category_id=#{category.id}",
                  params: {
                    dismiss_topics: true,
                  }
            end
          expect(dismissed_topic_ids(messages)).to eq([tag_and_category_topic.id])
          expect(DismissedTopicUser.where(user: user).pluck(:topic_id)).to eq(
            [tag_and_category_topic.id],
          )
        end
      end

      context "with specific topics" do
        fab!(:topic2, :topic)
        fab!(:topic3, :topic)

        it "dismisses explicit topics and validates the topic_ids param" do
          put "/topics/reset-new.json", params: { topic_ids: topic2.id }
          expect(response.parsed_body["errors"].first).to match(
            /Expecting topic_ids to contain a list/,
          )

          messages =
            MessageBus.track_publish(TopicTrackingState.unread_channel_key(user.id)) do
              put "/topics/reset-new.json",
                  params: {
                    dismiss_topics: true,
                    topic_ids: [topic2.id, topic3.id],
                  }
              expect(response.status).to eq(200)
            end

          expect(user.reload.user_stat.new_since.to_date).not_to eq(old_date.to_date)
          expect(dismissed_topic_ids(messages)).to match_array([topic2.id, topic3.id])
          expect(DismissedTopicUser.where(user: user).pluck(:topic_id)).to match_array(
            [topic2.id, topic3.id],
          )
        end

        it "doesn't dismiss topics that the user can't see" do
          private_category = Fabricate(:private_category, group: Fabricate(:group))
          topic2.update!(category_id: private_category.id)

          messages =
            MessageBus.track_publish do
              put "/topics/reset-new.json",
                  params: {
                    dismiss_topics: true,
                    topic_ids: [topic2.id, topic3.id],
                  }
            end
          expect(messages.size).to eq(1)
          expect(messages[0].channel).to eq(TopicTrackingState.unread_channel_key(user.id))
          expect(messages[0].user_ids).to eq([user.id])
          expect(dismissed_topic_ids(messages)).to eq([topic3.id])
          expect(DismissedTopicUser.where(user: user).pluck(:topic_id)).to eq([topic3.id])
        end

        describe "when tracked param is true" do
          it "does not update new_since and dismisses only tracked topics" do
            put "/topics/reset-new.json?tracked=true", params: { topic_ids: [topic2.id, topic3.id] }
            expect(response.status).to eq(200)
            expect(user.reload.user_stat.new_since.to_date).to eq(old_date.to_date)
            expect(DismissedTopicUser.where(user: user).pluck(:topic_id)).to be_empty

            tracked_topic = create_post(category: tracked_category, user: post_author1).topic
            topic2.update!(category_id: tracked_category.id)

            put "/topics/reset-new.json?tracked=true",
                params: {
                  dismiss_topics: true,
                  topic_ids: [tracked_topic.id, topic2.id, topic3.id],
                }
            expect(response.status).to eq(200)
            expect(DismissedTopicUser.where(user: user).pluck(:topic_id)).to match_array(
              [tracked_topic.id, topic2.id],
            )
          end
        end
      end

      describe "new and unread" do
        fab!(:new_topic, :topic)
        fab!(:unread_topic) { Fabricate(:topic, highest_post_number: 3) }
        fab!(:unread_posts) do
          [
            create_post(topic: unread_topic, user: post_author1),
            create_post(topic: unread_topic, user: post_author2),
          ]
        end
        fab!(:topic_user) do
          Fabricate(
            :topic_user,
            topic: unread_topic,
            user: user,
            notification_level: NotificationLevels.topic_levels[:tracking],
            last_read_post_number: 1,
          )
        end

        before { SiteSetting.enable_unified_new = true }

        it "dismisses new topics" do
          put "/topics/reset-new.json"
          topics = TopicQuery.new(user).new_and_unread_results(limit: false)
          expect(topics).to eq([unread_topic, new_topic])
          expect(response.status).to eq(200)
          expect(response.parsed_body["topic_ids"]).to eq([])

          put "/topics/reset-new.json", params: { dismiss_topics: true }
          expect(response.status).to eq(200)
          expect(response.parsed_body["topic_ids"]).to eq([new_topic.id])

          topics = TopicQuery.new(user).new_and_unread_results(limit: false)
          expect(topics).to eq([unread_topic])
          expect(DismissedTopicUser.where(user: user).count).to eq(1)
          expect(DismissedTopicUser.where(user: user).first.topic_id).to eq(new_topic.id)
          expect(topic_user.reload.notification_level).to eq(
            NotificationLevels.topic_levels[:tracking],
          )
        end

        it "dismisses unread topics" do
          put "/topics/reset-new.json"
          expect(response.status).to eq(200)
          expect(response.parsed_body["topic_ids"]).to eq([])
          topics = TopicQuery.new(user).new_and_unread_results(limit: false)
          expect(topics).to eq([unread_topic, new_topic])

          put "/topics/reset-new.json", params: { dismiss_posts: true }
          expect(response.status).to eq(200)
          expect(response.parsed_body["topic_ids"]).to eq([unread_topic.id])

          topics = TopicQuery.new(user).new_and_unread_results(limit: false)
          expect(topics).to eq([new_topic])
          expect(DismissedTopicUser.count).to eq(0)
          expect(topic_user.reload.notification_level).to eq(
            NotificationLevels.topic_levels[:tracking],
          )
        end

        it "untrack topics" do
          expect(topic_user.notification_level).to eq(NotificationLevels.topic_levels[:tracking])
          put "/topics/reset-new.json", params: { dismiss_posts: true, untrack: true }
          expect(response.status).to eq(200)
          expect(response.parsed_body["topic_ids"]).to eq([unread_topic.id])

          expect(topic_user.reload.notification_level).to eq(
            NotificationLevels.topic_levels[:regular],
          )
        end

        it "dismisses new topics, unread posts and untrack" do
          put "/topics/reset-new.json",
              params: {
                dismiss_topics: true,
                dismiss_posts: true,
                untrack: true,
              }
          expect(response.status).to eq(200)
          expect(response.parsed_body["topic_ids"]).to eq([new_topic.id, unread_topic.id])

          topics = TopicQuery.new(user).new_and_unread_results(limit: false)
          expect(topics).to be_empty
          expect(DismissedTopicUser.where(user: user).count).to eq(1)
          expect(DismissedTopicUser.where(user: user).first.topic_id).to eq(new_topic.id)

          expect(user.topic_users.map(&:notification_level).uniq).to eq(
            [NotificationLevels.topic_levels[:regular]],
          )
        end

        context "when category" do
          fab!(:new_topic_2) { Fabricate(:topic, category: category) }
          fab!(:unread_topic_2) { Fabricate(:topic, category: category, highest_post_number: 3) }
          fab!(:topic_user) do
            Fabricate(
              :topic_user,
              topic: unread_topic_2,
              user: user,
              notification_level: NotificationLevels.topic_levels[:tracking],
              last_read_post_number: 1,
            )
          end

          it "dismisses new topics, unread posts and untrack for specific category" do
            topics = TopicQuery.new(user).new_and_unread_results(limit: false)
            expect(topics).to match_array([new_topic, new_topic_2, unread_topic, unread_topic_2])

            put "/topics/reset-new.json",
                params: {
                  dismiss_topics: true,
                  dismiss_posts: true,
                  untrack: true,
                  category_id: category.id,
                }
            expect(response.status).to eq(200)
            expect(response.parsed_body["topic_ids"]).to eq([new_topic_2.id, unread_topic_2.id])

            topics = TopicQuery.new(user).new_and_unread_results(limit: false)
            expect(topics).to match_array([new_topic, unread_topic])
          end
        end

        context "when tag" do
          fab!(:new_topic_2, :topic)
          fab!(:unread_topic_2) { Fabricate(:topic, highest_post_number: 3) }
          fab!(:topic_user) do
            Fabricate(
              :topic_user,
              topic: unread_topic_2,
              user: user,
              notification_level: NotificationLevels.topic_levels[:tracking],
              last_read_post_number: 1,
            )
          end
          fab!(:topic_tag) { Fabricate(:topic_tag, topic: new_topic_2, tag: tag) }
          fab!(:topic_tag_2) { Fabricate(:topic_tag, topic: unread_topic_2, tag: tag) }

          it "dismisses new topics, unread posts and untrack for specific tag" do
            topics = TopicQuery.new(user).new_and_unread_results(limit: false)
            expect(topics).to match_array([new_topic, new_topic_2, unread_topic, unread_topic_2])

            put "/topics/reset-new.json",
                params: {
                  dismiss_topics: true,
                  dismiss_posts: true,
                  untrack: true,
                  tag_name: tag.name,
                }

            expect(response.status).to eq(200)
            expect(response.parsed_body["topic_ids"]).to eq([new_topic_2.id, unread_topic_2.id])

            topics = TopicQuery.new(user).new_and_unread_results(limit: false)
            expect(topics).to match_array([new_topic, unread_topic])
          end
        end
      end
    end
  end

  describe "#feature_stats" do
    fab!(:category_for_stats, :category)
    fab!(:pinned_in_category_topic) do
      Fabricate(:topic, category: category_for_stats, pinned_at: 1.hour.ago, pinned_globally: false)
    end
    fab!(:globally_pinned_topic) { Fabricate(:topic, pinned_at: 1.hour.ago, pinned_globally: true) }
    fab!(:banner_topic) { Fabricate(:topic, archetype: Archetype.banner) }

    it "returns visible pin and banner counts with and without a category" do
      get "/topics/feature_stats.json", params: { category_id: category_for_stats.id }

      expect(response.status).to eq(200)
      json = response.parsed_body
      expect(json["pinned_in_category_count"]).to eq(1)
      expect(json["pinned_globally_count"]).to eq(1)
      expect(json["banner_count"]).to eq(1)

      get "/topics/feature_stats.json"

      expect(response.status).to eq(200)
      json = response.parsed_body
      expect(json).not_to have_key("pinned_in_category_count")
      expect(json["pinned_globally_count"]).to eq(1)
      expect(json["banner_count"]).to eq(1)

      banner_topic.update!(visible: false)
      get "/topics/feature_stats.json", params: { category_id: category_for_stats.id }
      expect(response.parsed_body["banner_count"]).to eq(1)

      restricted_category = Fabricate(:category, read_restricted: true)
      Fabricate(
        :topic,
        category: restricted_category,
        pinned_at: 1.hour.ago,
        pinned_globally: false,
      )
      Fabricate(:topic, category: restricted_category, pinned_at: 1.hour.ago, pinned_globally: true)
      Fabricate(:topic, category: restricted_category, archetype: Archetype.banner)

      get "/topics/feature_stats.json", params: { category_id: restricted_category.id }
      expect(response.status).to eq(200)
      json = response.parsed_body
      expect(json["pinned_in_category_count"]).to eq(0)
      expect(json["pinned_globally_count"]).to eq(1)
      expect(json["banner_count"]).to eq(1)
    end
  end

  describe "#lookup" do
    fab!(:muted_category, :category)
    fab!(:muted_tag, :tag)
    fab!(:public_topic) { Fabricate(:topic, category:, title: "A public topic to look up") }
    fab!(:topic_in_muted_category) { Fabricate(:topic, category: muted_category) }
    fab!(:topic_with_muted_tag) { Fabricate(:topic, tags: [muted_tag]) }
    fab!(:muted_topic, :topic)
    fab!(:staff_topic) { Fabricate(:topic, category: staff_category) }
    fab!(:message_with_user) { Fabricate(:private_message_topic, recipient: user) }
    fab!(:deleted_topic) { Fabricate(:topic, deleted_at: 1.day.ago) }

    let(:topic_ids) { [public_topic.id] }
    let(:looked_up_ids) { response.parsed_body["topics"].map { it["id"] } }

    def lookup
      get "/topics/lookup.json", params: { topic_ids: }
    end

    context "when signed in" do
      before do
        sign_in(user)
        CategoryUser.set_notification_level_for_category(
          user,
          CategoryUser.notification_levels[:muted],
          muted_category.id,
        )
        TagUser.change(user.id, muted_tag.id, TagUser.notification_levels[:muted])
        TopicUser.change(
          user.id,
          muted_topic.id,
          notification_level: TopicUser.notification_levels[:muted],
        )
      end

      it "answers each topic in the shape of a search result" do
        lookup

        expect(response.status).to eq(200)
        expect(response.parsed_body["topics"]).to contain_exactly(
          include(
            "id" => public_topic.id,
            "title" => "A public topic to look up",
            "category_id" => category.id,
          ),
        )
      end

      context "with topics the user muted" do
        let(:topic_ids) { [topic_in_muted_category.id, topic_with_muted_tag.id, muted_topic.id] }

        it "still answers them" do
          lookup

          expect(looked_up_ids).to contain_exactly(*topic_ids)
        end
      end

      context "with topics the user cannot see" do
        let(:topic_ids) do
          [public_topic.id, staff_topic.id, pm.id, deleted_topic.id, Topic.maximum(:id) + 1]
        end

        it "leaves them out" do
          lookup

          expect(response.status).to eq(200)
          expect(looked_up_ids).to contain_exactly(public_topic.id)
        end
      end

      context "with an unlisted topic" do
        let(:topic_ids) { [invisible_topic.id] }

        it "answers it, as a link to it would open it" do
          lookup

          expect(looked_up_ids).to contain_exactly(invisible_topic.id)
        end
      end

      context "with ids given as a comma-separated string" do
        let(:topic_ids) { "#{public_topic.id},#{muted_topic.id}" }

        it "answers each of them" do
          lookup

          expect(looked_up_ids).to contain_exactly(public_topic.id, muted_topic.id)
        end
      end

      context "without ids" do
        let(:topic_ids) { [] }

        it "is a bad request" do
          lookup

          expect(response.status).to eq(400)
        end
      end

      context "with an id that is not a number" do
        let(:topic_ids) { [public_topic.id, "latest"] }

        it "is a bad request" do
          lookup

          expect(response.status).to eq(400)
        end
      end

      context "with more ids than one lookup allows" do
        let(:topic_ids) { (1..(Topic::LookupByIds::MAX_TOPIC_IDS + 1)).to_a }

        it "is a bad request" do
          lookup

          expect(response.status).to eq(400)
        end
      end
    end

    context "when signed out" do
      let(:topic_ids) { [public_topic.id, staff_topic.id, message_with_user.id] }

      it "answers only public topics" do
        lookup

        expect(response.status).to eq(200)
        expect(looked_up_ids).to contain_exactly(public_topic.id)
      end
    end
  end

  describe "#excerpts" do
    it "returns excerpts for visible posts only" do
      first_post =
        create_post(raw: "This is the first post :)", title: "This is a test title I am making yay")
      second_post = create_post(raw: "This is second post", topic: first_post.topic)
      third_post = first_post.topic.add_small_action(first_post.user, "autobumped")
      random_post = Fabricate(:post, user: post_author1)

      get "/t/#{first_post.topic_id}/excerpts.json",
          params: {
            post_ids: [first_post.id, second_post.id, third_post.id, random_post.id],
          }

      expect(response.status).to eq(200)
      json = response.parsed_body
      json.sort! { |a, b| a["post_id"] <=> b["post_id"] }

      # no random post
      expect(json.map { |post| post["post_id"] }).to contain_exactly(
        first_post.id,
        second_post.id,
        third_post.id,
      )
      # keep emoji images
      expect(json[0]["excerpt"]).to match(/emoji/)
      expect(json[0]["excerpt"]).to match(/first post/)
      expect(json[0]["username"]).to eq(first_post.user.username)
      expect(json[0]["created_at"].present?).to eq(false)
      expect(json[1]["excerpt"]).to match(/second post/)
      expect(json[2]["action_code"]).to eq("autobumped")
      expect(json[2]["created_at"].present?).to eq(true)

      SiteSetting.whispers_allowed_groups = "#{Group::AUTO_GROUPS[:staff]}"
      first_post = create_post(raw: "This is the first post")
      whisper_post =
        create_post(
          raw: "This is a secret whisper",
          topic: first_post.topic,
          post_type: Post.types[:whisper],
        )

      sign_in(user)

      get "/t/#{first_post.topic_id}/excerpts.json",
          params: {
            post_ids: [first_post.id, whisper_post.id],
          }

      expect(response.status).to eq(200)
      expect(response.parsed_body.map { |post| post["post_id"] }).to contain_exactly(first_post.id)
    end
  end

  describe "#convert_topic" do
    it "needs you to be logged in" do
      put "/t/111/convert-topic/private.json"
      expect(response.status).to eq(403)
    end

    describe "converting public topic to private message" do
      fab!(:topic) { Fabricate(:topic, user: user) }
      fab!(:post) { Fabricate(:post, user: user, topic: topic) }

      it "enforces permission and the PM recipient cap" do
        sign_in(user)
        put "/t/#{topic.id}/convert-topic/private.json"
        expect(response).to be_forbidden

        SiteSetting.max_allowed_message_recipients = 2
        Fabricate(:post, topic: topic, user: post_author1, post_number: 2)
        Fabricate(:post, topic: topic, user: post_author2, post_number: 3)

        sign_in(admin)
        put "/t/#{topic.id}/convert-topic/private.json"

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to contain_exactly(
          I18n.t(
            "topic_converter.too_many_recipients",
            max: SiteSetting.max_allowed_message_recipients,
          ),
        )
        expect(topic.reload.archetype).to eq(Archetype.default)
      end

      it "revokes a public published page when converting the topic" do
        SiteSetting.enable_page_publishing = true
        published_page = Fabricate(:published_page, topic: topic, public: true)

        get published_page.path
        expect(response.status).to eq(200)
        expect(response.body).to include(post.raw)

        sign_in(admin)
        put "/t/#{topic.id}/convert-topic/private.json"

        topic.reload
        expect(topic.archetype).to eq(Archetype.private_message)
        expect(response.status).to eq(200)

        result = response.parsed_body
        expect(result["success"]).to eq(true)
        expect(result["url"]).to be_present

        sign_out
        get published_page.path
        expect(response.status).to eq(404)
        expect(response.body).not_to include(post.raw)
        expect(PublishedPage.exists?(topic: topic)).to eq(false)
      end
    end

    describe "converting private message to public topic" do
      fab!(:topic) { Fabricate(:private_message_topic, user: user, recipient: post_author1) }
      fab!(:post) { Fabricate(:post, user: post_author1, topic: topic) }

      it "requires permission and a visible destination category" do
        sign_in(user)
        put "/t/#{topic.id}/convert-topic/public.json"
        expect(response).to be_forbidden

        sign_in(moderator)
        put "/t/#{topic.id}/convert-topic/public.json"
        expect(response).to be_forbidden

        own_message = Fabricate(:private_message_topic, user: moderator, recipient: post_author1)
        Fabricate(:post, user: moderator, topic: own_message)
        private_category = Fabricate(:private_category, group: Fabricate(:group))

        put "/t/#{own_message.id}/convert-topic/public.json?category_id=#{private_category.id}"

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"].first).to eq(
          I18n.t("category.errors.move_topic_to_category_disallowed"),
        )
        own_message.reload
        expect(own_message.archetype).to eq(Archetype.private_message)
        expect(own_message.category_id).to be_nil
      end

      it "publishes to a category and reports title conflicts" do
        sign_in(admin)

        put "/t/#{topic.id}/convert-topic/public.json?category_id=#{category.id}"

        topic.reload
        expect(topic.archetype).to eq(Archetype.default)
        expect(topic.category_id).to eq(category.id)
        expect(response.status).to eq(200)
        result = response.parsed_body
        expect(result["success"]).to eq(true)
        expect(result["url"]).to be_present

        existing_topic = Fabricate(:topic, title: "A conflicting title", category: category)
        conflicting_pm =
          Fabricate(
            :private_message_topic,
            user: user,
            recipient: post_author1,
            title: existing_topic.title,
          )
        Fabricate(:post, user: user, topic: conflicting_pm)

        put "/t/#{conflicting_pm.id}/convert-topic/public.json?category_id=#{category.id}"

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"][0]).to end_with(
          I18n.t("errors.messages.topic_title_already_used", url: existing_topic.url),
        )
      end
    end

    describe "converting a system message PM" do
      fab!(:victim, :user)
      fab!(:system_pm) { Fabricate(:system_message_topic, user: victim, recipient: post_author1) }
      fab!(:secret_post) do
        Fabricate(
          :post,
          topic: system_pm,
          user: Discourse.system_user,
          raw: "Your data export is ready: upload://topsecretexport.zip",
        )
      end

      it "allows a participant moderator to convert it to a public topic" do
        system_pm.topic_allowed_users.create!(user: moderator)
        sign_in(moderator)

        put "/t/#{system_pm.id}/convert-topic/public.json", params: { category_id: category.id }

        expect(response.status).to eq(200)
        expect(system_pm.reload.archetype).to eq(Archetype.default)
        expect(system_pm.category_id).to eq(category.id)
      end

      it "does not let a non-participant moderator publish and leak it" do
        sign_in(moderator)

        get "/t/#{system_pm.id}.json"
        expect(response.status).to eq(404)

        put "/t/#{system_pm.id}/convert-topic/public.json?category_id=#{category.id}"
        expect(response).to be_forbidden
        expect(system_pm.reload.archetype).to eq(Archetype.private_message)

        sign_out
        get "/t/#{system_pm.id}.json"
        expect(response.status).to eq(404)
        expect(response.body).not_to include("topsecretexport.zip")
      end
    end
  end

  describe "#timings" do
    fab!(:post_1) { Fabricate(:post, user: post_author1, topic: topic) }

    before do
      # admins
      SiteSetting.whispers_allowed_groups = "1"
    end

    let(:whisper) do
      Fabricate(:post, user: post_author1, topic: topic, post_type: Post.types[:whisper])
    end

    it "ignores invalid timing values for users and staff" do
      sign_in(user)
      params = {
        topic_id: topic.id,
        topic_time: 5,
        timings: {
          post_1.post_number => 2,
          whisper.post_number => 2,
          1000 => 100,
        },
      }

      post "/topics/timings.json", params: params
      expect(response.status).to eq(200)

      topic_user = TopicUser.find_by(user: user, topic: topic)
      expect(topic_user.last_read_post_number).to eq(post_1.post_number)

      # lets also test timing recovery here
      topic_user.update!(last_read_post_number: 999)

      post "/topics/timings.json", params: params

      topic_user = TopicUser.find_by(user: user, topic: topic)
      expect(topic_user.last_read_post_number).to eq(post_1.post_number)

      sign_in(admin)
      post "/topics/timings.json", params: params

      expect(response.status).to eq(200)
      expect(TopicUser.find_by(user: admin, topic: topic).last_read_post_number).to eq(
        whisper.post_number,
      )
    end

    it "does not record timings for a topic the user cannot see" do
      private_category = Fabricate(:private_category, group: Fabricate(:group))
      private_topic = Fabricate(:topic, category: private_category, user: post_author1)
      private_post = Fabricate(:post, topic: private_topic, user: post_author1)

      sign_in(user)
      post "/t/#{private_post.topic_id}/timings.json",
           params: {
             topic_time: 5,
             timings: {
               private_post.post_number => 2,
             },
           }

      aggregate_failures do
        expect(response.status).to eq(404)
        expect(response.parsed_body["error_type"]).to eq("not_found")
        expect(PostTiming.where(topic: private_post.topic, user: user)).to be_empty
        expect(user.user_stat.reload.posts_read_count).to eq(0)
      end
    end

    it "records topic timings and caps read time at the max integer value" do
      sign_in(user)

      post "/topics/timings.json",
           params: {
             topic_id: topic.id,
             topic_time: 5,
             timings: {
               post_1.post_number => 2,
             },
           }

      expect(response.status).to eq(200)

      post_timing = PostTiming.take
      expect(post_timing.topic).to eq(topic)
      expect(post_timing.user).to eq(user)
      expect(post_timing.msecs).to eq(2)

      PostTiming.where(topic: topic, user: user, post_number: post_1.post_number).update_all(
        msecs: 2**31 - 10,
      )

      post "/topics/timings.json",
           params: {
             topic_id: topic.id,
             topic_time: 5,
             timings: {
               post_1.post_number => 100,
             },
           }

      expect(response.status).to eq(200)
      post_timing = PostTiming.take
      expect(post_timing.topic).to eq(topic)
      expect(post_timing.user).to eq(user)
      expect(post_timing.msecs).to eq(2**31 - 1)
    end
  end

  describe "#timer" do
    context "when a user is not logged in" do
      it "requires authentication" do
        post "/t/#{topic.id}/timer.json", params: { time: "24", status_type: TopicTimer.types[1] }
        expect(response.status).to eq(403)
      end
    end

    context "when does not have permission" do
      it "forbids a user without permission" do
        sign_in(user)

        post "/t/#{topic.id}/timer.json", params: { time: "24", status_type: TopicTimer.types[1] }

        expect(response.status).to eq(403)
        expect(response.parsed_body["error_type"]).to eq("invalid_access")
      end
    end

    context "when logged in as a user in the topic timers allowed groups" do
      fab!(:topic_timer_group, :group)
      fab!(:topic_timer_membership) { Fabricate(:group_user, group: topic_timer_group, user: user) }

      before do
        SiteSetting.topic_timers_allowed_groups = topic_timer_group.id.to_s
        sign_in(user)
      end

      it "guards destructive timers but allows ordinary timers for the configured group" do
        topic.update!(slow_mode_seconds: 3600)

        post "/t/#{topic.id}/timer.json", params: { time: "1", status_type: "clear_slow_mode" }

        expect(response.status).to eq(400)
        expect(response.body).to include("status_type")
        expect(topic.reload.slow_mode_seconds).to eq(3600)
        expect(
          TopicTimer.find_by(topic: topic, status_type: TopicTimer.types[:clear_slow_mode]),
        ).to be_nil

        post "/t/#{topic.id}/timer.json", params: { time: "24", status_type: "delete" }

        expect(response.status).to eq(403)
        expect(response.parsed_body["error_type"]).to eq("invalid_access")
        expect(topic.reload.public_topic_timer).to eq(nil)

        topic.update!(slow_mode_seconds: 0)
        post "/t/#{topic.id}/timer.json", params: { time: "24", status_type: TopicTimer.types[1] }

        expect(response.status).to eq(200)
        expect(topic.reload.public_topic_timer.user).to eq(user)
      end
    end

    context "when logged in as an admin" do
      before do
        freeze_time
        sign_in(admin)
      end

      it "validates, creates and deletes time-based topic status updates" do
        post "/t/#{topic.id}/timer.json",
             params: {
               time: 1.day.ago,
               status_type: TopicTimer.types[1],
             }
        expect(response.status).to eq(400)

        post "/t/#{topic.id}/timer.json", params: { time: 10, status_type: "something" }
        expect(response.status).to eq(400)
        expect(response.body).to include("status_type")

        post "/t/#{topic.id}/timer.json", params: { time: 24, status_type: TopicTimer.types[1] }

        expect(response.status).to eq(200)
        topic_status_update = TopicTimer.last
        expect(topic_status_update.topic).to eq(topic)
        expect(topic_status_update.execute_at).to eq_time(24.hours.from_now)

        json = response.parsed_body
        expect(DateTime.parse(json["execute_at"])).to eq_time(
          DateTime.parse(topic_status_update.execute_at.to_s),
        )
        expect(json["duration_minutes"]).to eq(topic_status_update.duration_minutes)
        expect(json["closed"]).to eq(topic.reload.closed)

        post "/t/#{topic.id}/timer.json", params: { time: nil, status_type: TopicTimer.types[1] }

        expect(response.status).to eq(200)
        expect(topic.reload.public_topic_timer).to eq(nil)
        json = response.parsed_body
        expect(json["execute_at"]).to eq(nil)
        expect(json["duration_minutes"]).to eq(nil)
        expect(json["closed"]).to eq(topic.closed)
      end

      it "creates and clears duration-based and category-publishing timers" do
        post "/t/#{topic.id}/timer.json",
             params: {
               duration_minutes: 7200,
               status_type: TopicTimer.types[7],
             }

        expect(response.status).to eq(200)
        topic_status_update = TopicTimer.last
        expect(topic_status_update.topic).to eq(topic)
        expect(topic_status_update.execute_at).to eq_time(5.days.from_now)
        expect(topic_status_update.duration_minutes).to eq(7200)

        json = response.parsed_body
        expect(DateTime.parse(json["execute_at"])).to eq_time(
          DateTime.parse(topic_status_update.execute_at.to_s),
        )
        expect(json["duration_minutes"]).to eq(topic_status_update.duration_minutes)

        post "/t/#{topic.id}/timer.json", params: { time: nil, status_type: TopicTimer.types[7] }

        expect(response.status).to eq(200)
        expect(topic.reload.public_topic_timer).to eq(nil)
        json = response.parsed_body
        expect(json["execute_at"]).to eq(nil)
        expect(json["duration"]).to eq(nil)
        expect(json["closed"]).to eq(topic.closed)

        post "/t/#{topic.id}/timer.json", params: { time: 24, status_type: "publish_to_category" }
        expect(response.status).to eq(404)

        post "/t/#{topic.id}/timer.json",
             params: {
               time: 24,
               status_type: TopicTimer.types[3],
               category_id: topic.category_id,
             }

        expect(response.status).to eq(200)
        topic_status_update = TopicTimer.last
        expect(topic_status_update.topic).to eq(topic)
        expect(topic_status_update.execute_at).to eq_time(24.hours.from_now)
        expect(topic_status_update.status_type).to eq(TopicTimer.types[:publish_to_category])
        expect(response.parsed_body["category_id"]).to eq(topic.category_id)

        post "/t/#{topic.id}/timer.json", params: { time: nil, status_type: "publish_to_category" }

        expect(response.status).to eq(200)
        expect(topic.reload.public_topic_timer).to eq(nil)
      end
    end

    context "when logged in as a TL4 user" do
      before { SiteSetting.enable_category_group_moderation = true }

      it "forbids timers on inaccessible and private message topics" do
        user.update!(trust_level: TrustLevel[4])
        sign_in(user)
        pm_topic = Fabricate(:private_message_topic)

        post "/t/#{pm_topic.id}/timer.json",
             params: {
               time: "24",
               status_type: TopicTimer.types[1],
             }
        expect(response.status).to eq(403)
        expect(response.parsed_body["error_type"]).to eq("invalid_access")

        sign_in(trust_level_4)
        pm_topic = Fabricate(:private_message_topic, user: trust_level_4)

        post "/t/#{pm_topic.id}/timer.json",
             params: {
               time: 24,
               status_type: "publish_to_category",
               category_id: category.id,
             }
        expect(response.status).to eq(403)
        expect(response.parsed_body["error_type"]).to eq("invalid_access")
        expect(pm_topic.reload.public_topic_timer).to eq(nil)
      end

      it "forbids publishing to categories the user cannot write to" do
        readers = Fabricate(:group)
        readers.add(trust_level_4)
        read_only_category =
          Fabricate(
            :private_category,
            group: readers,
            permission_type: CategoryGroup.permission_types[:readonly],
          )
        read_only_topic = Fabricate(:topic, category: read_only_category)
        sign_in(trust_level_4)

        post "/t/#{read_only_topic.id}/timer.json",
             params: {
               time: 24,
               status_type: "publish_to_category",
               category_id: category.id,
             }
        expect(response.status).to eq(403)
        expect(response.parsed_body["error_type"]).to eq("invalid_access")
        expect(read_only_topic.reload.public_topic_timer).to eq(nil)

        staff_only_category = Fabricate(:category)
        staff_only_category.set_permissions(staff: :full)
        staff_only_category.save!

        post "/t/#{topic.id}/timer.json",
             params: {
               time: 24,
               status_type: "publish_to_category",
               category_id: staff_only_category.id,
             }
        expect(response.status).to eq(403)
        expect(response.parsed_body["error_type"]).to eq("invalid_access")
      end

      it "allows category moderators to manage destructive timers" do
        sign_in(trust_level_4)

        post "/t/#{topic.id}/timer.json", params: { time: 10, status_type: "delete" }
        expect(response.status).to eq(403)
        expect(response.parsed_body["error_type"]).to eq("invalid_access")

        post "/t/#{topic.id}/timer.json", params: { time: 10, status_type: "delete_replies" }
        expect(response.status).to eq(403)
        expect(response.parsed_body["error_type"]).to eq("invalid_access")

        user.update!(trust_level: TrustLevel[4])
        Group.user_trust_level_change!(user.id, user.trust_level)
        Fabricate(:category_moderation_group, category: topic.category, group: user.groups.first)
        moderated_topic = Fabricate(:topic, category: topic.category, user: user)
        sign_in(user)

        post "/t/#{topic.id}/timer.json", params: { time: 10, status_type: "delete" }
        expect(response.status).to eq(200)

        post "/t/#{moderated_topic.id}/timer.json",
             params: {
               duration_minutes: 1440,
               status_type: "delete_replies",
             }
        expect(response.status).to eq(200)
        expect(TopicTimer.last.status_type).to eq(TopicTimer.types[:delete_replies])
      end
    end

    context "when logged in as a moderator" do
      it "blocks duration-based publishing to a category the moderator cannot create topics in" do
        sign_in(moderator)

        admin_only_category = Fabricate(:category)
        admin_only_category.set_permissions(admins: :full)
        admin_only_category.save!

        moderator_guardian = Guardian.new(moderator)
        expect(moderator_guardian.can_moderate?(topic)).to eq(true)
        expect(moderator_guardian.can_create_topic_on_category?(admin_only_category)).to eq(false)

        post "/t/#{topic.id}/timer.json",
             params: {
               duration_minutes: 60,
               based_on_last_post: true,
               status_type: "publish_to_category",
               category_id: admin_only_category.id,
             }

        expect(response.status).to eq(403)
        expect(response.parsed_body["error_type"]).to eq("invalid_access")
        expect(topic.reload.public_topic_timer).to eq(nil)
      end
    end
  end

  describe "#set_slow_mode" do
    context "when not logged in" do
      it "forbids anonymous users and allows admins" do
        put "/t/#{topic.id}/slow_mode.json", params: { seconds: "3600" }
        expect(response.status).to eq(403)

        sign_in(admin)
        put "/t/#{topic.id}/slow_mode.json", params: { seconds: "3600" }

        expect(response.status).to eq(200)
        expect(topic.reload.slow_mode_seconds).to eq(3600)
      end
    end

    context "when logged in as a regular user" do
      it "only allows TL4 users to set the slow mode interval" do
        user.update!(trust_level: TrustLevel[3])
        sign_in(user)

        put "/t/#{topic.id}/slow_mode.json", params: { seconds: "3600" }
        expect(response.status).to eq(403)

        user.update!(trust_level: TrustLevel[4])

        put "/t/#{topic.id}/slow_mode.json", params: { seconds: "3600" }

        expect(response.status).to eq(200)
        expect(topic.reload.slow_mode_seconds).to eq(3600)
      end
    end

    context "with auto-disable slow mode" do
      before { sign_in(admin) }

      let!(:timestamp) { 1.week.from_now.to_formatted_s(:iso8601) }

      it "sets, updates and deletes the slow mode timer" do
        put "/t/#{topic.id}/slow_mode.json", params: { seconds: "3600", enabled_until: timestamp }

        created_timer = TopicTimer.find_by(topic: topic)
        expect(created_timer.execute_at.to_formatted_s(:iso8601)).to eq(timestamp)

        updated_timestamp = 1.hour.from_now.to_formatted_s(:iso8601)
        put "/t/#{topic.id}/slow_mode.json",
            params: {
              seconds: "3600",
              enabled_until: updated_timestamp,
            }

        created_timer = TopicTimer.find_by(topic: topic)
        expect(created_timer.execute_at.to_formatted_s(:iso8601)).to eq(updated_timestamp)

        put "/t/#{topic.id}/slow_mode.json", params: { seconds: "0", enabled_until: timestamp }

        expect(TopicTimer.find_by(topic: topic)).to be_nil
      end
    end

    describe "changes slow mode" do
      before { sign_in(admin) }

      it "creates a staff log entry" do
        put "/t/#{topic.id}/slow_mode.json", params: { seconds: "3600" }

        log = UserHistory.last
        expect(log.acting_user_id).to eq(admin.id)
        expect(log.topic_id).to eq(topic.id)
        expect(log.action).to eq(UserHistory.actions[:topic_slow_mode_set])

        put "/t/#{topic.id}/slow_mode.json", params: { seconds: "0" }

        log = UserHistory.last
        expect(log.acting_user_id).to eq(admin.id)
        expect(log.topic_id).to eq(topic.id)
        expect(log.action).to eq(UserHistory.actions[:topic_slow_mode_removed])
      end

      it "sets allowed groups and cooked notice, returns them in JSON, and rejects invalid groups" do
        group = Fabricate(:group)

        put "/t/#{topic.id}/slow_mode.json",
            params: {
              seconds: "3600",
              allowed_group_ids: [group.id],
              notice: "Keep it **civil**.",
            }

        expect(response.status).to eq(200)
        expect(response.parsed_body["slow_mode_allowed_groups"]).to eq(
          [{ "id" => group.id, "name" => group.name }],
        )
        expect(response.parsed_body["slow_mode_notice"]).to include("<strong>civil</strong>")
        expect(response.parsed_body["slow_mode_notice_raw"]).to eq("Keep it **civil**.")

        put "/t/#{topic.id}/slow_mode.json",
            params: {
              seconds: "3600",
              allowed_group_ids: [999_999],
            }

        expect(response.status).to eq(422)
      end
    end
  end

  describe "#invite" do
    context "when not logged in" do
      it "requires authentication" do
        post "/t/#{topic.id}/invite.json", params: { email: "jake@adventuretime.ooo" }

        expect(response.status).to eq(403)
      end
    end

    context "when logged in" do
      before { sign_in(user) }

      it "rejects unauthorized, non-private-message, invalid and email-less invites" do
        post "/t/#{pm.id}/invite.json", params: { user: user.username }
        expect(response.status).to eq(403)

        user.update!(trust_level: TrustLevel[2])
        user_topic = Fabricate(:topic, user: user)

        post "/t/#{user_topic.id}/invite.json", params: { email: "someguy@email.com" }
        expect(response.status).to eq(422)

        post "/t/#{user_topic.id}/invite.json"
        expect(response.status).to eq(422)

        topic_id = topic.id
        topic.destroy!
        post "/t/#{topic_id}/invite.json", params: { email: user.email }
        expect(response.status).to eq(404)
      end

      it "enforces the PM recipient cap for users but lets staff bypass it" do
        pm = Fabricate(:private_message_topic, user: user, recipient: post_author1)
        moderator_pm = Fabricate(:private_message_topic, user: moderator, recipient: post_author1)
        SiteSetting.max_allowed_message_recipients = 2

        post "/t/#{pm.id}/invite.json", params: { user: user_2.username }
        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to contain_exactly(
          I18n.t(
            "pm_reached_recipients_limit",
            recipients_limit: SiteSetting.max_allowed_message_recipients,
          ),
        )

        sign_in(moderator)
        post "/t/#{moderator_pm.id}/invite.json", params: { user: user_2.username }
        expect(response.status).to eq(200)
        expect(moderator_pm.reload.topic_allowed_users.count).to eq(3)
      end

      it "does not disclose an existing user from email invites" do
        pm = Fabricate(:private_message_topic, user: user, recipient: post_author1)

        post "/t/#{pm.id}/invite.json", params: { email: user_2.email }

        expect(response.status).to eq(422)
        expect(response.parsed_body["failed"]).to eq("FAILED")
        expect(pm.reload.topic_allowed_users.pluck(:user_id)).not_to include(user_2.id)

        post "/t/#{pm.id}/invite.json", params: { email: [user_2.email, "@"] }

        expect(response.status).to eq(422)
        expect(response.parsed_body["failed"]).to eq("FAILED")
        expect(response.body).not_to include(user_2.username)
        expect(pm.reload.topic_allowed_users.pluck(:user_id)).not_to include(user_2.id)
      end

      it "returns generic success without side effects when an authorized email invite matches an existing user" do
        sign_in(admin)
        pm = Fabricate(:private_message_topic, user: admin, recipient: post_author1)
        small_actions =
          pm.posts.where(post_type: Post.types[:small_action], action_code: "invited_user")

        expect do
          post "/t/#{pm.id}/invite.json", params: { email: user_2.email }
        end.to not_change { pm.reload.topic_allowed_users.count }.and not_change {
                small_actions.reload.count
              }.and not_change { Invite.count }.and not_change { EmailLog.count }

        expect(response.status).to eq(200)
        expect(response.parsed_body["success"]).to eq("OK")
        expect(pm.topic_allowed_users.pluck(:user_id)).not_to include(user_2.id)
      end
    end
  end

  describe "#invite_group" do
    let!(:admins) { Group[:admins] }

    def invite_group(topic, expected_status)
      post "/t/#{topic.id}/invite-group.json", params: { group: admins.name }
      expect(response.status).to eq(expected_status)
    end

    before { admins.update!(messageable_level: Group::ALIAS_LEVELS[:everyone]) }

    it "forbids anonymous and non-participants but allows participants" do
      invite_group(pm, 403)

      sign_in(user)
      invite_group(pm, 403)

      pm.allowed_users << user
      invite_group(pm, 200)
      expect(pm.allowed_groups.first.id).to eq(admins.id)
    end

    context "as an admin user" do
      before { sign_in(admin) }

      it "requires a PM and respects notification preferences" do
        invite_group(topic, 422)

        watcher = Fabricate(:user)
        admins.add(watcher)
        admins
          .group_users
          .find_by(user_id: watcher.id)
          .update!(notification_level: NotificationLevels.all[:watching])

        notification_pm = Fabricate(:private_message_topic, user: admin, recipient: post_author1)
        Fabricate(:post, topic: notification_pm, user: admin)
        Notification.delete_all
        Jobs.run_immediately!
        post "/t/#{notification_pm.id}/invite-group.json", params: { group: "admins" }

        expect(response.status).to eq(200)
        expect(notification_pm.allowed_groups.first.id).to eq(admins.id)
        expect(Notification.count).to be > 0

        quiet_pm = Fabricate(:private_message_topic, user: admin, recipient: post_author1)
        Fabricate(:post, topic: quiet_pm, user: admin)
        Notification.delete_all
        post "/t/#{quiet_pm.id}/invite-group.json",
             params: {
               group: "admins",
               should_notify: false,
             }

        expect(response.status).to eq(200)
        expect(Notification.count).to eq(0)
      end
    end

    context "when a watching group member is ignoring the inviter" do
      fab!(:inviter) { Fabricate(:user, refresh_auto_groups: true) }
      fab!(:group) { Fabricate(:group, messageable_level: Group::ALIAS_LEVELS[:everyone]) }
      fab!(:victim, :user)

      before do
        pm.allowed_users << inviter
        Fabricate(:post, topic: pm, user: post_author2)
        group.add(victim)
        group
          .group_users
          .find_by(user_id: victim.id)
          .update!(notification_level: NotificationLevels.all[:watching])
        Fabricate(:ignored_user, user: victim, ignored_user: inviter)
      end

      it "only notifies the ignoring member when the inviter is staff" do
        sign_in(inviter)
        Notification.delete_all
        Jobs.run_immediately!
        post "/t/#{pm.id}/invite-group.json", params: { group: group.name }

        expect(response.status).to eq(200)
        expect(
          Notification.where(
            user_id: victim.id,
            notification_type: Notification.types[:invited_to_private_message],
          ).count,
        ).to eq(0)

        staff_pm = Fabricate(:private_message_topic, user: admin, recipient: post_author1)
        Fabricate(:post, topic: staff_pm, user: post_author2)
        sign_in(admin)
        Notification.delete_all
        post "/t/#{staff_pm.id}/invite-group.json", params: { group: group.name }

        expect(response.status).to eq(200)
        expect(
          Notification.where(
            user_id: victim.id,
            notification_type: Notification.types[:invited_to_private_message],
          ).count,
        ).to eq(1)
      end
    end

    context "when PM has reached maximum allowed numbers of recipients" do
      fab!(:group) { Fabricate(:group, messageable_level: 99) }
      fab!(:pm) { Fabricate(:private_message_topic, user: user, recipient: post_author1) }
      fab!(:moderator_pm) do
        Fabricate(:private_message_topic, user: moderator, recipient: post_author1)
      end

      before { SiteSetting.max_allowed_message_recipients = 2 }

      it "enforces limits for users but lets staff bypass them" do
        post "/t/#{pm.id}/invite-group.json", params: { group: group.name }
        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to contain_exactly(
          I18n.t(
            "pm_reached_recipients_limit",
            recipients_limit: SiteSetting.max_allowed_message_recipients,
          ),
        )

        sign_in(moderator)
        post "/t/#{moderator_pm.id}/invite-group.json", params: { group: group.name }
        expect(response.status).to eq(200)
        expect(
          moderator_pm.reload.topic_allowed_users.count + moderator_pm.topic_allowed_groups.count,
        ).to eq(3)
      end
    end
  end

  describe "shared drafts" do
    fab!(:shared_drafts_group, :group)
    fab!(:shared_drafts_member) { Fabricate(:user, refresh_auto_groups: true) }
    fab!(:shared_drafts_membership) do
      Fabricate(:group_user, group: shared_drafts_group, user: shared_drafts_member)
    end

    before { SiteSetting.shared_drafts_category = shared_drafts_category.id }

    describe "#update_shared_draft" do
      fab!(:other_cat, :category)
      fab!(:topic) do
        Fabricate(:topic, user: post_author1, category: shared_drafts_category, visible: false)
      end
      fab!(:draft_topic) do
        Fabricate(:topic, user: post_author1, category: shared_drafts_category, visible: false)
      end
      fab!(:shared_draft) { Fabricate(:shared_draft, topic: draft_topic, category: category) }

      it "forbids anonymous users" do
        put "/t/#{topic.id}/shared-draft.json", params: { category_id: other_cat.id }
        expect(response.code.to_i).to eq(403)
      end

      it "lets moderators update drafts only inside the shared drafts category" do
        sign_in(moderator)
        put "/t/#{draft_topic.id}/shared-draft.json", params: { category_id: other_cat.id }
        expect(response.status).to eq(200)
        expect(draft_topic.reload.shared_draft.category_id).to eq(other_cat.id)

        put "/t/#{topic.id}/shared-draft.json", params: { category_id: other_cat.id }
        expect(response.status).to eq(200)
        expect(topic.reload.shared_draft.category_id).to eq(other_cat.id)

        ordinary_topic = Fabricate(:topic, user: post_author1, category: category)

        put "/t/#{ordinary_topic.id}/shared-draft.json", params: { category_id: other_cat.id }

        expect(response.status).to eq(403)
        expect(ordinary_topic.reload.shared_draft).to be_nil
      end

      context "as a non-staff shared-draft group member" do
        before do
          SiteSetting.shared_drafts_allowed_groups = shared_drafts_group.id.to_s
          sign_in(shared_drafts_member)
        end

        it "updates existing drafts but not editable or moved-in topics" do
          put "/t/#{draft_topic.id}/shared-draft.json", params: { category_id: other_cat.id }

          expect(response.status).to eq(200)
          expect(draft_topic.reload.shared_draft.category_id).to eq(other_cat.id)

          own_topic = Fabricate(:topic, category: category, user: shared_drafts_member)
          Fabricate(:post, topic: own_topic, user: shared_drafts_member)

          put "/t/#{own_topic.id}/shared-draft.json", params: { category_id: category.id }

          expect(response.status).to eq(403)
          expect(own_topic.reload.shared_draft).to be_nil

          put "/t/#{topic.id}/shared-draft.json", params: { category_id: other_cat.id }

          expect(response.status).to eq(403)
          expect(topic.reload.shared_draft).to be_nil
        end
      end
    end

    describe "#publish" do
      fab!(:topic) do
        Fabricate(:topic, user: post_author1, category: shared_drafts_category, visible: false)
      end
      fab!(:post) { Fabricate(:post, user: post_author1, topic: topic) }

      it "forbids anonymous and regular users" do
        put "/t/#{topic.id}/publish.json", params: { destination_category_id: category.id }
        expect(response.status).to eq(403)

        sign_in(user)
        put "/t/#{topic.id}/publish.json", params: { destination_category_id: category.id }
        expect(response.status).to eq(403)
      end

      context "as staff" do
        before { sign_in(moderator) }

        it "publishes and restricts reloads while rejecting the shared drafts destination" do
          Fabricate(:shared_draft, topic: topic, category: category)

          put "/t/#{topic.id}/publish.json", params: { destination_category_id: category.id }
          expect(response.status).to eq(200)
          json = response.parsed_body["basic_topic"]
          result = Topic.find(json["id"])
          expect(result.category_id).to eq(category.id)
          expect(result.visible).to eq(true)

          restricted_group = Fabricate(:group)
          restricted_category = Fabricate(:private_category, group: restricted_group)
          excluded_user = Fabricate(:user)
          restricted_group.add(moderator)
          restricted_topic =
            Fabricate(:topic, user: post_author1, category: shared_drafts_category, visible: false)
          Fabricate(:post, user: post_author1, topic: restricted_topic)
          Fabricate(:shared_draft, topic: restricted_topic, category: category)

          messages =
            MessageBus.track_publish("/topic/#{restricted_topic.id}") do
              put "/t/#{restricted_topic.id}/publish.json",
                  params: {
                    destination_category_id: restricted_category.id,
                  }
            end

          expect(response.status).to eq(200)
          expect(response.parsed_body["basic_topic"]["id"]).to eq(restricted_topic.id)
          expect(excluded_user.guardian.can_see?(restricted_topic.reload)).to eq(false)
          reload_message =
            messages.find { |message| message.data == { reload_topic: true, refresh_stream: true } }
          expect(reload_message).to be_present
          expect(reload_message.group_ids).to contain_exactly(restricted_group.id)

          shared_draft_topic =
            Fabricate(:topic, user: post_author1, category: shared_drafts_category, visible: false)
          Fabricate(:post, user: post_author1, topic: shared_draft_topic)
          Fabricate(:shared_draft, topic: shared_draft_topic, category: category)

          put "/t/#{shared_draft_topic.id}/publish.json",
              params: {
                destination_category_id: shared_drafts_category.id,
              }
          expect(response.status).to eq(400)
        end
      end

      context "as a non-staff shared-draft group member" do
        before do
          SiteSetting.shared_drafts_allowed_groups = shared_drafts_group.id.to_s
          sign_in(shared_drafts_member)
        end

        it "publishes editable drafts and denies drafts the member cannot edit" do
          Fabricate(:shared_draft, topic: topic, category: category)

          put "/t/#{topic.id}/publish.json", params: { destination_category_id: category.id }

          expect(response.status).to eq(200)
          expect(topic.reload.category_id).to eq(category.id)
          expect(topic.visible).to eq(true)

          denied_topic =
            Fabricate(:topic, user: post_author1, category: shared_drafts_category, visible: false)
          denied_post = Fabricate(:post, user: post_author1, topic: denied_topic)
          Fabricate(:shared_draft, topic: denied_topic, category: category)
          topic_timer =
            Fabricate(
              :topic_timer,
              topic: denied_topic,
              status_type: TopicTimer.types[:publish_to_category],
              category_id: category.id,
            )

          SiteSetting.editing_grace_period = 0
          PostRevisor.new(denied_post).revise!(post_author1, raw: "an important revision")
          shared_drafts_category.set_permissions(shared_drafts_group => :readonly)
          shared_drafts_category.save!

          put "/t/#{denied_topic.id}/publish.json", params: { destination_category_id: category.id }

          expect(response.status).to eq(403)
          expect(denied_topic.reload.category_id).to eq(shared_drafts_category.id)
          expect(denied_topic.visible).to eq(false)
          expect(denied_post.reload.revisions.count).to eq(1)
          expect(topic_timer.reload.deleted_at).to be_nil
        end
      end

      context "when the topic is not a shared draft" do
        fab!(:destination_cat, :category)
        fab!(:own_topic) { Fabricate(:topic, category: category, user: shared_drafts_member) }
        fab!(:own_post) { Fabricate(:post, topic: own_topic, user: shared_drafts_member) }

        before do
          SiteSetting.editing_grace_period = 0
          SiteSetting.shared_drafts_allowed_groups = shared_drafts_group.id.to_s
          PostRevisor.new(own_post).revise!(moderator, raw: "an important revision")
          own_topic.update_status("visible", false, moderator)
          sign_in(shared_drafts_member)
        end

        it "does not publish a topic that is not a shared draft" do
          put "/t/#{own_topic.id}/publish.json",
              params: {
                destination_category_id: destination_cat.id,
              }

          expect(response.status).to eq(403)
          expect(own_topic.reload.category_id).to eq(category.id)
          expect(own_topic.visible).to eq(false)
          expect(own_post.reload.revisions.count).to eq(1)

          put "/t/#{own_topic.id}/shared-draft.json", params: { category_id: category.id }
          put "/t/#{own_topic.id}/publish.json", params: { destination_category_id: category.id }

          expect(response.status).to eq(403)
          expect(own_topic.reload.visible).to eq(false)
          expect(own_post.reload.revisions.count).to eq(1)
        end
      end
    end
  end

  describe "crawler" do
    it "preloads the topic when a crawler requests the desktop layout" do
      get topic.relative_url,
          headers: {
            "User-Agent" => "Googlebot",
            "Discourse-Render" => "desktop",
          }

      expect(response.status).to eq(200)
      expect(response.body).to have_tag("script#data-preloaded") do |element|
        preloaded = JSON.parse(element.current_scope.text)
        expect(JSON.parse(preloaded["topic_#{topic.id}"])["id"]).to eq(topic.id)
      end
    end

    it "renders posts without preloaded data when a browser requests the crawler layout" do
      post = Fabricate(:post, topic: topic, user: post_author1)

      get topic.relative_url,
          headers: {
            "User-Agent" => "Mozilla/5.0 Chrome/130.0.0.0 Safari/537.36",
            "Discourse-Render" => "crawler",
          }

      expect(response.status).to eq(200)
      expect(response.body).to have_tag(:body, with: { class: "crawler" })
      expect(response.body).to include(post.cooked)
      expect(response.body).not_to have_tag("script#data-preloaded")
    end

    context "when not a crawler" do
      it "renders with the application layout" do
        get topic.relative_url

        body = response.body

        expect(body).to have_tag(:script, with: { "data-discourse-entrypoint" => "discourse" })
        expect(body).to have_tag(:meta, with: { name: "fragment" })
        expect(body).to have_tag("script#data-preloaded") do |element|
          preloaded = JSON.parse(element.current_scope.text)
          expect(JSON.parse(preloaded["topic_#{topic.id}"])["id"]).to eq(topic.id)
        end
      end

      it "renders the excerpt in the meta description decoded exactly once and tag-free" do
        topic.update!(
          excerpt:
            %(Tom &amp; Jerry&#39;s <span class="hashtag-icon-placeholder"></span>tale&hellip; "><script>alert(1)</script>),
        )

        get topic.relative_url

        expect(response.body).not_to include("<script>alert(1)</script>")
        meta = Nokogiri::HTML5.parse(response.body).at("meta[name='description']")
        expect(meta["content"]).to eq(%(Tom & Jerry's tale… ">alert(1)))
      end
    end

    context "with a tagged personal message rendered in the crawler layout" do
      fab!(:participant) { Fabricate(:user, refresh_auto_groups: true) }
      fab!(:pm_tag, :tag)
      fab!(:pm) { Fabricate(:private_message_topic, user: user, recipient: participant) }
      fab!(:pm_post) { Fabricate(:post, topic: pm, user: user) }

      before do
        SiteSetting.tagging_enabled = true
        pm.tags << pm_tag
      end

      it "includes PM tags in the print view only when the participant can tag PMs" do
        sign_in(participant)

        get "#{pm.relative_url}/print"

        expect(response.status).to eq(200)
        expect(response.body).not_to include(pm_tag.name)

        SiteSetting.pm_tags_allowed_for_groups = Group::AUTO_GROUPS[:trust_level_0]

        get "#{pm.relative_url}/print"

        expect(response.status).to eq(200)
        expect(response.body).to include(pm_tag.name)
      end
    end

    context "when a crawler" do
      fab!(:page1_time) { 3.months.ago }
      fab!(:page2_time) { 2.months.ago }
      fab!(:page3_time) { 1.month.ago }

      fab!(:page_1_posts) do
        Fabricate.times(
          4,
          :post,
          user: post_author2,
          topic: topic,
          created_at: page1_time,
          updated_at: page1_time,
        )
      end

      fab!(:page_2_posts) do
        Fabricate.times(
          4,
          :post,
          user: post_author3,
          topic: topic,
          created_at: page2_time,
          updated_at: page2_time,
        )
      end

      fab!(:page_3_posts) do
        Fabricate.times(
          2,
          :post,
          user: post_author3,
          topic: topic,
          created_at: page3_time,
          updated_at: page3_time,
        )
      end

      before { TopicView.stubs(:chunk_size).returns(4) }

      let(:bot_user_agent) do
        "Mozilla/5.0 (compatible; Googlebot/2.1; +http://www.google.com/bot.html)"
      end

      it "renders with the crawler layout, and handles proper pagination" do
        get topic.relative_url, env: { "HTTP_USER_AGENT" => bot_user_agent }

        body = response.body

        expect(body).to have_tag(:body, with: { class: "crawler" })
        expect(body).to_not have_tag(:meta, with: { name: "fragment" })
        expect(body).to include('<link rel="next" href="' + topic.relative_url + "?page=2")

        expect(body).to include("id='post_1'")
        expect(body).to include("id='post_2'")

        expect(response.headers["Last-Modified"]).to eq(page1_time.httpdate)

        get topic.relative_url + "?page=2", env: { "HTTP_USER_AGENT" => bot_user_agent }
        body = response.body

        expect(response.headers["Last-Modified"]).to eq(page2_time.httpdate)

        expect(body).to include("id='post_5'")
        expect(body).to include("id='post_6'")

        expect(body).to include('<link rel="prev" href="' + topic.relative_url)
        expect(body).to include('<link rel="next" href="' + topic.relative_url + "?page=3")

        get topic.relative_url + "?page=3", env: { "HTTP_USER_AGENT" => bot_user_agent }
        body = response.body

        page_3_posts.each { |post| expect(body).to include(post.cooked) }

        expect(response.headers["Last-Modified"]).to eq(page3_time.httpdate)
        expect(body).to include('<link rel="prev" href="' + topic.relative_url + "?page=2")
      end

      it "escapes the excerpt exactly once in the schema.org text meta" do
        topic.update!(excerpt: %(Tom &amp; Jerry&hellip; "><script>alert(1)</script>))

        get topic.relative_url + "?page=2", env: { "HTTP_USER_AGENT" => bot_user_agent }

        expect(response.body).not_to include("<script>alert(1)</script>")
        meta = Nokogiri::HTML5.parse(response.body).at("meta[itemprop='text']")
        expect(meta["content"]).to eq(%(Tom & Jerry… ">alert(1)))
      end

      it "only renders one post for non-canonical post-specific URLs" do
        get "#{topic.relative_url}/6"
        expect(response.body).to have_tag("#post_6")
        expect(response.body).not_to have_tag("#post_5")
        expect(response.body).not_to have_tag("#post_7")
        expect(response.body).not_to have_tag("a", with: { rel: "next" })
        expect(response.body).not_to have_tag("a", with: { rel: "prev" })
        expect(response.body).to have_tag(
          "a",
          text: I18n.t("show_post_in_topic"),
          with: {
            href: "#{topic.relative_url}?page=2#post_6",
          },
        )
      end

      it "includes top-level author metadata when the view does not include the OP naturally" do
        get "#{topic.relative_url}/2"
        expect(body).to have_tag(
          "[itemtype='http://schema.org/DiscussionForumPosting'] > [itemprop='author']",
        )

        get "#{topic.relative_url}/7"
        expect(body).to have_tag(
          "[itemtype='http://schema.org/DiscussionForumPosting'] > [itemprop='author']",
        )

        get "#{topic.relative_url}?page=2"
        expect(body).to have_tag(
          "[itemtype='http://schema.org/DiscussionForumPosting'] > [itemprop='author']",
        )
      end

      it "works even when the author has been deleted" do
        topic.update!(user_id: nil)

        get "#{topic.relative_url}/2"
      end

      it "adds breadcrumbs to the correct subcategory and category url in subfolder" do
        set_subfolder "/subpath"

        subcategory = Fabricate(:category, parent_category_id: category.id)
        topic.update!(category: subcategory)

        get "/t/#{topic.slug}/#{topic.id}",
            env: {
              "HTTP_USER_AGENT" => "Mozilla/5.0 ...",
              "HTTP_VIA" => "HTTP/1.0 web.archive.org",
            }
        expect(response.body).to have_tag(
          "a",
          with: {
            href: subcategory.url,
          },
          text: subcategory.name,
        )
        expect(response.body).to have_tag("a", with: { href: category.url }, text: category.name)
      end

      describe "BreadcrumbList structured data" do
        def breadcrumb_list_items
          Nokogiri
            .HTML5(response.body)
            .css(
              "[itemtype='http://schema.org/BreadcrumbList'] > [itemtype='http://schema.org/ListItem']",
            )
            .map do |item|
              name = item.at_css("[itemprop='name']")
              {
                position: item.at_css("[itemprop='position']")["content"],
                name: name["content"] || name.text.strip,
                item: item.at_css("[itemprop='item']")["href"],
              }
            end
        end

        it "includes the topic in top-level breadcrumbs but not category metadata" do
          topic.update!(category: category)

          get topic.relative_url, env: { "HTTP_USER_AGENT" => bot_user_agent }

          expect(breadcrumb_list_items).to eq(
            [
              { position: "1", name: category.name, item: category.url },
              { position: "2", name: topic.title, item: topic.url },
            ],
          )
          expect(response.body).to have_tag(
            "meta[property='og:article:section']",
            count: 1,
            with: {
              content: category.name,
            },
          )
        end

        it "renders the full category chain and emoji titles, omitting uncategorized breadcrumbs" do
          subcategory = Fabricate(:category, parent_category: category)
          topic.update!(category: subcategory)

          get topic.relative_url, env: { "HTTP_USER_AGENT" => bot_user_agent }

          expect(breadcrumb_list_items).to eq(
            [
              { position: "1", name: category.name, item: category.url },
              { position: "2", name: subcategory.name, item: subcategory.url },
              { position: "3", name: topic.title, item: topic.url },
            ],
          )

          topic.update!(category: category, title: "Breadcrumbs are great :tada:")

          get topic.relative_url, env: { "HTTP_USER_AGENT" => bot_user_agent }

          expect(breadcrumb_list_items.last[:name]).to eq("Breadcrumbs are great 🎉")

          topic.update!(category_id: SiteSetting.uncategorized_category_id)

          get topic.relative_url, env: { "HTTP_USER_AGENT" => bot_user_agent }

          expect(response.body).not_to have_tag("[itemtype='http://schema.org/BreadcrumbList']")
        end
      end

      context "with canonical_url" do
        fab!(:topic_embed) { Fabricate(:topic_embed, embed_url: "https://markvanlan.com") }

        it "uses the embedded URL as canonical only when configured" do
          get topic_embed.topic.url, env: { "HTTP_USER_AGENT" => bot_user_agent }
          expect(response.body).to include('<link rel="canonical" href="' + topic_embed.topic.url)

          SiteSetting.embed_set_canonical_url = true
          get topic_embed.topic.url, env: { "HTTP_USER_AGENT" => bot_user_agent }
          expect(response.body).to include('<link rel="canonical" href="' + topic_embed.embed_url)
        end
      end

      context "with wayback machine" do
        it "renders crawler layout" do
          get topic.relative_url,
              env: {
                "HTTP_USER_AGENT" =>
                  "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_14_4) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/74.0.3729.169 Safari/537.36",
                "HTTP_VIA" => "HTTP/1.0 web.archive.org (Wayback Save Page)",
              }
          body = response.body

          expect(body).to have_tag(:body, with: { class: "crawler" })
          expect(body).to_not have_tag(:meta, with: { name: "fragment" })
        end
      end

      context "when content localization is enabled" do
        fab!(:category) { Fabricate(:category, locale: "en") }
        fab!(:subcategory) { Fabricate(:category, parent_category: category, locale: "en") }
        fab!(:tag)

        fab!(:source_post_localizations) do
          topic.update!(category: subcategory, tags: [tag], locale: "en")
          topic
            .posts
            .order(:post_number)
            .limit(3)
            .map do |post|
              post.update!(locale: "en")
              Fabricate(:post_localization, post:, locale: "de")
            end
        end
        fab!(:ja_topic) { Fabricate(:topic_localization, topic:, locale: "ja") }
        fab!(:ja_category) { Fabricate(:category_localization, category:, locale: "ja") }
        fab!(:ja_subcategory) do
          Fabricate(:category_localization, category: subcategory, locale: "ja")
        end
        fab!(:ja_posts) do
          topic
            .posts
            .where("post_number < 4")
            .map { |post| Fabricate(:post_localization, post:, locale: "ja") }
        end

        before do
          SiteSetting.content_localization_enabled = true
          SiteSetting.allowed_user_locales = "all"
          SiteSetting.set_locale_from_param = true
        end

        describe "when tl param is absent" do
          fab!(:pt_topic) { Fabricate(:topic_localization, topic:, locale: "pt") }
          fab!(:pt_category) { Fabricate(:category_localization, category:, locale: "pt") }
          fab!(:pt_subcategory) do
            Fabricate(:category_localization, category: subcategory, locale: "pt")
          end
          fab!(:pt_first_post) do
            Fabricate(:post_localization, post: topic.first_post, locale: "pt_BR")
          end

          it "localizes to the default locale when available and falls back to the source otherwise" do
            SiteSetting.default_locale = "pt"

            get topic.relative_url, env: { "HTTP_USER_AGENT" => bot_user_agent }

            expect(response.body).to include(pt_topic.title)
            expect(response.body).to include(pt_category.name)
            expect(response.body).to include(pt_subcategory.name)
            expect(response.body).to include(pt_first_post.cooked)

            SiteSetting.default_locale = "es"

            get topic.relative_url, env: { "HTTP_USER_AGENT" => bot_user_agent }

            expect(response.body).to include(topic.title)
            expect(response.body).to include(category.name)
            expect(response.body).to include(subcategory.name)
            expect(response.body).to include(topic.first_post.cooked)
          end

          it "localizes forced crawler HTML while respecting translation opt-out" do
            SiteSetting.default_locale = "pt"
            headers = {
              "User-Agent" => "Mozilla/5.0 Chrome/130.0.0.0 Safari/537.36",
              "Discourse-Render" => "crawler",
            }

            get topic.relative_url, headers: headers

            document = Nokogiri.HTML5(response.body)
            expect(document.at_css("#post_1 .post").text).to include(
              Nokogiri::HTML5.fragment(pt_first_post.cooked).text,
            )

            cookies[ContentLocalization::AUTOMATICALLY_TRANSLATE_COOKIE] = "false"
            get topic.relative_url, headers: headers

            document = Nokogiri.HTML5(response.body)
            expect(document.at_css("#post_1 .post").text).to include(
              Nokogiri::HTML5.fragment(topic.first_post.cooked).text,
            )
          end
        end

        describe "when tl param is present ?tl=ja" do
          it "localizes crawler titles and breadcrumbs with a cached fancy title" do
            topic.update_column(:fancy_title, Topic.fancy_title(topic.title))

            get topic.relative_url,
                env: {
                  "HTTP_USER_AGENT" => bot_user_agent,
                },
                params: {
                  tl: "ja",
                }

            expect(response.status).to eq(200)
            expect(Nokogiri.HTML5(response.body).at_css("title").text).to start_with(ja_topic.title)
            expect(response.body).to include(ja_category.name)
            expect(response.body).to include(ja_subcategory.name)
          end

          it "does not persist a localized fancy title when the source cache is missing" do
            topic.update_column(:fancy_title, nil)

            get topic.relative_url,
                env: {
                  "HTTP_USER_AGENT" => bot_user_agent,
                },
                params: {
                  tl: "ja",
                }

            expect(response.status).to eq(200)
            expect(Nokogiri.HTML5(response.body).at_css("title").text).to start_with(ja_topic.title)
            expect(Topic.where(id: topic.id).pick(:fancy_title)).not_to eq(
              Topic.fancy_title(ja_topic.title),
            )
          end
        end

        it "does not have N+1s when loading localizations" do
          initial_sql_queries =
            track_sql_queries do
              get topic.relative_url,
                  env: {
                    "HTTP_USER_AGENT" => bot_user_agent,
                  },
                  params: {
                    tl: "ja",
                  }
              expect(response.status).to eq(200)
            end.select { |q| q.include?("_localizations") }.count

          fourth_post = topic.posts.find_by!(post_number: 4)
          fourth_post.update!(locale: "en")
          fourth_post_localization = Fabricate(:post_localization, post: fourth_post, locale: "ja")

          new_sql_queries =
            track_sql_queries do
              get topic.relative_url,
                  env: {
                    "HTTP_USER_AGENT" => bot_user_agent,
                  },
                  params: {
                    tl: "ja",
                  }
              expect(response.status).to eq(200)
            end.select { |q| q.include?("_localizations") }.count

          expect(response.body).to have_tag("#post_4")
          expect(response.body).to include(fourth_post_localization.cooked)
          expect(new_sql_queries).to eq(initial_sql_queries)
        end
      end
    end
  end

  describe "#reset_bump_date" do
    context "with errors" do
      it "requires an authorized user" do
        put "/t/#{topic.id}/reset-bump-date.json"
        expect(response.status).to eq(403)

        sign_in(user)
        put "/t/#{topic.id}/reset-bump-date.json"
        expect(response.status).to eq(403)
      end

      it "denies access for TL4 user on a topic in a restricted category" do
        restricted_topic = Fabricate(:topic, category: staff_category, user: post_author1)
        sign_in(trust_level_4)
        put "/t/#{restricted_topic.id}/reset-bump-date.json"
        expect(response.status).to eq(403)
      end
    end

    it "lets administrators, moderators and TL4 users reset to the last post timestamp" do
      timestamp = 1.day.ago
      Fabricate(:post, user: post_author1, topic: topic, created_at: timestamp)

      [admin, moderator, trust_level_4].each do |acting_user|
        sign_in(acting_user)
        topic.update!(bumped_at: 1.hour.ago)

        put "/t/#{topic.id}/reset-bump-date.json"
        expect(response.status).to eq(200), acting_user.username
        expect(topic.reload.bumped_at).to eq_time(timestamp), acting_user.username
      end
    end

    context "when an admin selects a post" do
      before { sign_in(admin) }

      it "handles missing topics and posts and resets to the selected post timestamp" do
        max_id = Topic.maximum(:id)
        put "/t/#{max_id + 1}/reset-bump-date.json"
        expect(response.status).to eq(404)

        id = (SecureRandom.random_number * 100_000_000).to_i
        original_bumped_at = topic.bumped_at

        put "/t/#{topic.id}/reset-bump-date/#{id}.json"
        expect(response.status).to eq(200)
        expect(topic.reload.bumped_at).to eq_time(original_bumped_at)

        post1 = Fabricate(:post, user: post_author1, topic: topic, created_at: 2.days.ago)
        _post2 = Fabricate(:post, user: post_author1, topic: topic, created_at: 1.day.ago)

        put "/t/#{topic.id}/reset-bump-date/#{post1.id}.json"
        expect(response.status).to eq(200)
        expect(topic.reload.bumped_at).to eq_time(post1.created_at)
      end
    end
  end

  describe "#private_message_reset_new" do
    fab!(:group) do
      Fabricate(:group, messageable_level: Group::ALIAS_LEVELS[:everyone]).tap { |g| g.add(user_2) }
    end

    fab!(:group_message) do
      create_post(
        user: user,
        target_group_names: [group.name],
        archetype: Archetype.private_message,
      ).topic
    end

    fab!(:private_message) do
      create_post(
        user: user,
        target_usernames: [user_2.username],
        archetype: Archetype.private_message,
      ).topic
    end

    fab!(:private_message_2) do
      create_post(
        user: user,
        target_usernames: [user_2.username],
        archetype: Archetype.private_message,
      ).topic
    end

    before { sign_in(user_2) }

    it "rejects missing inboxes, unknown groups and invalid topic_ids" do
      put "/topics/pm-reset-new.json"
      expect(response.status).to eq(400)

      put "/topics/pm-reset-new.json", params: { inbox: "group", group_name: "randomgroup" }
      expect(response.status).to eq(404)

      put "/topics/pm-reset-new.json", params: { topic_ids: "1" }
      expect(response.status).to eq(400)
      expect(DismissedTopicUser.count).to eq(0)
    end

    it "returns the right response when trying to reset new private messages of a restricted group" do
      sign_in(user)

      put "/topics/pm-reset-new.json", params: { inbox: "group", group_name: group.name }

      expect(response.status).to eq(404)
    end

    it "can reset all new group private messages" do
      put "/topics/pm-reset-new.json", params: { inbox: "group", group_name: group.name }

      expect(response.status).to eq(200)
      expect(response.parsed_body["topic_ids"]).to contain_exactly(group_message.id)

      expect(DismissedTopicUser.count).to eq(1)

      expect(DismissedTopicUser.exists?(topic: group_message, user: user_2)).to eq(true)
    end

    it "can reset new personal private messages" do
      put "/topics/pm-reset-new.json", params: { inbox: "user" }

      expect(response.status).to eq(200)
      expect(response.parsed_body["topic_ids"]).to contain_exactly(
        private_message.id,
        private_message_2.id,
      )

      expect(DismissedTopicUser.count).to eq(2)

      expect(
        DismissedTopicUser.exists?(user: user_2, topic: [private_message, private_message_2]),
      ).to eq(true)
    end

    it "can reset new personal and group private messages" do
      stub_const(TopicQuery, "DEFAULT_PER_PAGE_COUNT", 1) do
        put "/topics/pm-reset-new.json", params: { inbox: "all" }

        expect(response.status).to eq(200)

        expect(DismissedTopicUser.count).to eq(3)

        expect(
          DismissedTopicUser.exists?(
            user: user_2,
            topic: [private_message, private_message_2, group_message],
          ),
        ).to eq(true)
      end
    end

    it "can reset new private messages from given topic ids" do
      put "/topics/pm-reset-new.json", params: { topic_ids: [group_message.id, "12345"] }

      expect(response.status).to eq(200)

      expect(DismissedTopicUser.count).to eq(1)

      expect(DismissedTopicUser.exists?(topic: group_message, user: user_2)).to eq(true)

      put "/topics/pm-reset-new.json", params: { topic_ids: [private_message.id, "12345"] }

      expect(response.status).to eq(200)

      expect(DismissedTopicUser.exists?(topic: private_message, user: user_2)).to eq(true)
    end
  end

  describe "#archive_message and #move_to_inbox" do
    fab!(:group) do
      Fabricate(:group, messageable_level: Group::ALIAS_LEVELS[:everyone]).tap { |g| g.add(user) }
    end

    fab!(:group_message) do
      create_post(
        user: user,
        target_group_names: [group.name],
        archetype: Archetype.private_message,
      ).topic
    end

    it "archives a private message" do
      sign_in(user)

      message =
        MessageBus
          .track_publish(PrivateMessageTopicTrackingState.group_channel(group.id)) do
            put "/t/#{group_message.id}/archive-message.json"

            expect(response.status).to eq(200)
          end
          .first

      expect(message.data["message_type"]).to eq(
        PrivateMessageTopicTrackingState::GROUP_ARCHIVE_MESSAGE_TYPE,
      )

      expect(message.data["payload"]["acting_user_id"]).to eq(user.id)

      body = response.parsed_body

      expect(body["group_name"]).to eq(group.name)
    end

    it "hides the message from non-participants for both inbox operations" do
      sign_in(user_2)

      put "/t/#{group_message.id}/archive-message.json"
      expect(response.status).to eq(404)
      expect(response.parsed_body["error_type"]).to eq("not_found")
      expect(GroupArchivedMessage.exists?(group: group, topic: group_message)).to eq(false)

      put "/t/#{group_message.id}/move-to-inbox.json"
      expect(response.status).to eq(404)
      expect(response.parsed_body["error_type"]).to eq("not_found")
    end
  end

  describe "#set_notifications" do
    let(:watching) { NotificationLevels.topic_levels[:watching] }

    it "rejects session impersonation and hides inaccessible topics without changing notifications" do
      restricted_topic = Fabricate(:topic, category: staff_category, user: post_author1)
      sign_in(user)
      post "/t/#{topic.id}/notifications.json",
           params: {
             username: user_2.username,
             notification_level: watching,
           }

      expect(response.status).to eq(403)
      expect(TopicUser.find_by(user: user, topic: topic)).to be_blank
      expect(TopicUser.find_by(user: user_2, topic: topic)).to be_blank

      post "/t/#{pm.id}/notifications.json", params: { notification_level: watching }

      expect(response.status).to eq(404)
      expect(response.parsed_body["error_type"]).to eq("not_found")
      expect(TopicUser.find_by(user: user, topic: pm)).to be_blank

      post "/t/#{restricted_topic.id}/notifications.json", params: { notification_level: watching }

      expect(response.status).to eq(404)
      expect(response.parsed_body["error_type"]).to eq("not_found")
      expect(TopicUser.find_by(user: user, topic: restricted_topic)).to be_blank
    end

    describe "via API" do
      it "lets an admin target another user or default to self" do
        api_key = Fabricate(:api_key, user: admin).key
        headers = { HTTP_API_KEY: api_key, HTTP_API_USERNAME: admin.username }
        post "/t/#{topic.id}/notifications",
             params: {
               username: user.username,
               notification_level: watching,
             },
             headers: headers

        expect(TopicUser.find_by(user: user, topic: topic).notification_level).to eq(watching)
        expect(TopicUser.find_by(user: admin, topic: topic)).to be_blank

        post "/t/#{topic.id}/notifications",
             params: {
               notification_level: watching,
             },
             headers: headers

        expect(TopicUser.find_by(user: admin, topic: topic).notification_level).to eq(watching)
      end

      it "rejects non-admin impersonation but defaults to self" do
        api_key = Fabricate(:api_key, user: user).key
        headers = { HTTP_API_KEY: api_key, HTTP_API_USERNAME: user.username }
        post "/t/#{topic.id}/notifications",
             params: {
               username: user_2.username,
               notification_level: watching,
             },
             headers: headers

        expect(response.status).to eq(403)
        expect(TopicUser.find_by(user: user, topic: topic)).to be_blank
        expect(TopicUser.find_by(user: user_2, topic: topic)).to be_blank

        post "/t/#{topic.id}/notifications",
             params: {
               notification_level: watching,
             },
             headers: headers

        expect(TopicUser.find_by(user: user, topic: topic).notification_level).to eq(watching)
      end
    end
  end

  describe ".defer_topic_view" do
    before { Jobs.run_immediately! }

    it "does nothing if topic does not exist" do
      topic.destroy!
      expect {
        Scheduler::Defer.capture_later do
          TopicsController.defer_topic_view(topic.id, "1.2.3.4", user.id)
        end
      }.not_to change { TopicViewItem.count }
    end

    it "does nothing if user from ID does not exist" do
      user.destroy!
      expect {
        Scheduler::Defer.capture_later do
          TopicsController.defer_topic_view(topic.id, "1.2.3.4", user.id)
        end
      }.not_to change { TopicViewItem.count }
    end

    it "does nothing if the topic is a shared draft" do
      topic.shared_draft = Fabricate(:shared_draft)

      expect {
        Scheduler::Defer.capture_later do
          TopicsController.defer_topic_view(topic.id, "1.2.3.4", user.id)
        end
      }.not_to change { TopicViewItem.count }
    end

    it "does nothing if user cannot see topic" do
      topic.update!(category: Fabricate(:private_category, group: Fabricate(:group)))

      expect {
        Scheduler::Defer.capture_later do
          TopicsController.defer_topic_view(topic.id, "1.2.3.4", user.id)
        end
      }.not_to change { TopicViewItem.count }
    end

    it "creates a topic view" do
      expect {
        Scheduler::Defer.capture_later do
          TopicsController.defer_topic_view(topic.id, "1.2.3.4", user.id)
        end
      }.to change { TopicViewItem.count }
    end
  end

  describe "allow_embed_mode" do
    before { SiteSetting.embed_full_app = true }

    it "keeps framing protection and ignores classes unless embedding is allowed" do
      get("/t/#{topic.slug}/#{topic.id}", params: { class_name: "lee-af" })
      expect(response.headers["X-Frame-Options"]).to eq("SAMEORIGIN")
      expect(response.body).not_to match(/<html[^>]*\blee-af\b/)

      get("/t/#{topic.slug}/#{topic.id}", params: { embed_mode: "true" })
      expect(response.headers["X-Frame-Options"]).to eq("SAMEORIGIN")
    end

    it "allows an embeddable host only while full-app embedding is enabled" do
      Fabricate(:embeddable_host, host: "example.com")
      get(
        "/t/#{topic.slug}/#{topic.id}",
        params: {
          embed_mode: "true",
        },
        headers: {
          "HTTP_REFERER" => "https://example.com/page",
        },
      )
      expect(response.headers).not_to include("X-Frame-Options")

      SiteSetting.embed_full_app = false
      get(
        "/t/#{topic.slug}/#{topic.id}",
        params: {
          embed_mode: "true",
        },
        headers: {
          "HTTP_REFERER" => "https://example.com/page",
        },
      )
      expect(response.headers["X-Frame-Options"]).to eq("SAMEORIGIN")
    end

    it "allows any-origin embedding while accepting only safe HTML classes" do
      SiteSetting.embed_any_origin = true
      get("/t/#{topic.slug}/#{topic.id}", params: { embed_mode: "true", class_name: "lee-af" })
      expect(response.headers).not_to include("X-Frame-Options")
      expect(response.body).to match(/<html[^>]*\bclass="[^"]*\blee-af\b/)

      get(
        "/t/#{topic.slug}/#{topic.id}",
        params: {
          embed_mode: "true",
          class_name: "lee\" onload=alert(1)",
        },
      )
      expect(response.body).not_to include("onload=alert(1)")
    end
  end

  describe "third-party analytics in embed mode" do
    before do
      SiteSetting.embed_full_app = true
      SiteSetting.gtm_container_id = "GTM-ABCDEF"
      SiteSetting.adobe_analytics_tags_url = "https://assets.adobedtm.com/launch-EN.min.js"
    end

    def parsed_body
      Nokogiri::HTML5.fragment(response.body)
    end

    it "suppresses analytics only when embedding with suppression enabled" do
      get "/t/#{topic.slug}/#{topic.id}"
      expect(parsed_body.css("#data-google-tag-manager")).to be_present
      expect(
        parsed_body.css("script[src='https://assets.adobedtm.com/launch-EN.min.js']"),
      ).to be_present

      get "/t/#{topic.slug}/#{topic.id}", params: { embed_mode: "true" }
      expect(parsed_body.css("#data-google-tag-manager")).to be_empty
      expect(
        parsed_body.css("script[src='https://assets.adobedtm.com/launch-EN.min.js']"),
      ).to be_empty

      SiteSetting.suppress_third_party_analytics_in_embed = false
      get "/t/#{topic.slug}/#{topic.id}", params: { embed_mode: "true" }
      expect(parsed_body.css("#data-google-tag-manager")).to be_present
      expect(
        parsed_body.css("script[src='https://assets.adobedtm.com/launch-EN.min.js']"),
      ).to be_present
    end
  end
end
