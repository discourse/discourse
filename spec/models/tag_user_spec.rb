# encoding: utf-8
# frozen_string_literal: true

RSpec.describe TagUser do
  before do
    SiteSetting.tagging_enabled = true
    SiteSetting.create_tag_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
    SiteSetting.tag_topic_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
  end

  def regular
    TagUser.notification_levels[:regular]
  end

  def tracking
    TagUser.notification_levels[:tracking]
  end

  def watching
    TagUser.notification_levels[:watching]
  end

  describe "notification_level_visible" do
    let!(:tag1) { Fabricate(:tag) }
    let!(:tag2) { Fabricate(:tag) }
    let!(:tag3) { Fabricate(:tag) }
    let!(:tag4) { Fabricate(:tag) }
    fab!(:user1, :user)
    fab!(:user2, :user)
    let!(:tag_user1) do
      TagUser.create(
        user: user1,
        tag: tag1,
        notification_level: TagUser.notification_levels[:watching],
      )
    end
    let!(:tag_user2) do
      TagUser.create(
        user: user1,
        tag: tag2,
        notification_level: TagUser.notification_levels[:tracking],
      )
    end
    let!(:tag_user3) do
      TagUser.create(
        user: user2,
        tag: tag3,
        notification_level: TagUser.notification_levels[:watching_first_post],
      )
    end
    let!(:tag_user4) do
      TagUser.create(
        user: user2,
        tag: tag4,
        notification_level: TagUser.notification_levels[:muted],
      )
    end

    it "scopes to notification levels visible due to absence of tag group" do
      expect(TagUser.notification_level_visible.length).to be(4)
    end

    it "scopes to notification levels visible by tag group permission" do
      group1 = Fabricate(:group)
      tag_group1 = Fabricate(:tag_group, tags: [tag1], permissions: { group1.name => 1 })

      group2 = Fabricate(:group)
      tag_group2 = Fabricate(:tag_group, tags: [tag2], permissions: { group2.name => 1 })

      Fabricate(:group_user, group: group1, user: user1)

      expect(TagUser.notification_level_visible.pluck(:id)).to match_array(
        [tag_user1.id, tag_user3.id, tag_user4.id],
      )
    end

    it "scopes to notification levels visible because user is staff" do
      group2 = Fabricate(:group)
      tag_group2 = Fabricate(:tag_group, tags: [tag2], permissions: { group2.name => 1 })

      staff_group = Group.find(Group::AUTO_GROUPS[:staff])
      Fabricate(:group_user, group: staff_group, user: user1)

      expect(TagUser.notification_level_visible.length).to be(4)
    end

    it "scopes to notification levels visible by specified notification level" do
      expect(
        TagUser.notification_level_visible([TagUser.notification_levels[:watching]]).length,
      ).to be(1)
      expect(
        TagUser.notification_level_visible(
          [TagUser.notification_levels[:watching], TagUser.notification_levels[:tracking]],
        ).length,
      ).to be(2)
    end
  end

  describe "change" do
    it "includes historical unread topics when watching a tag" do
      user = Fabricate(:user)
      tag = Fabricate(:tag)
      topic = Fabricate(:topic, tags: [tag], highest_post_number: 2, updated_at: 2.years.ago)
      Fabricate(:topic_user_regular, user:, topic:, last_read_post_number: 1)
      UserStat.refresh_unread_checkpoint(user.id)

      TagUser.change(user.id, tag.id, watching)

      expect(user.user_stat.reload.unread_checkpoint_at).to be_nil
      expect(TopicQuery.new(user).list_unread.topics).to eq([topic])

      UserStat.refresh_unread_checkpoint(user.id)
      expect { TagUser.auto_watch(user_id: user.id) }.not_to change {
        user.user_stat.reload.unread_checkpoint_at
      }
    end

    it "advances topic.updated_at on retag without invalidating readers' unread checkpoints" do
      reader = Fabricate(:user)
      editor = Fabricate(:admin)
      tag = Fabricate(:tag)
      TagUser.create!(user: reader, tag:, notification_level: watching)
      post = Fabricate(:post)
      topic = post.topic
      Fabricate(:post, topic:)
      topic.update_columns(updated_at: 2.years.ago)
      Fabricate(:topic_user_regular, user: reader, topic:, last_read_post_number: 1)
      UserStat.refresh_unread_checkpoint(reader.id)
      checkpoint_at = reader.user_stat.reload.unread_checkpoint_at

      expect(PostRevisor.new(post, topic).revise!(editor, tags: [tag.name])).to eq(true)

      expect(topic.reload.updated_at).to be >= checkpoint_at
      expect(reader.user_stat.reload.unread_checkpoint_at).to eq_time(checkpoint_at)
      expect(TopicQuery.new(reader).list_unread.topics).to eq([topic])
    end

    it "watches or tracks on change" do
      user = Fabricate(:user)
      tag = Fabricate(:tag)
      post = create_post(tags: [tag.name])
      topic = post.topic

      TopicUser.change(user.id, topic.id, total_msecs_viewed: 1)

      TagUser.change(user.id, tag.id, tracking)
      expect(TopicUser.get(topic, user).notification_level).to eq tracking

      TagUser.change(user.id, tag.id, watching)
      expect(TopicUser.get(topic, user).notification_level).to eq watching

      TagUser.change(user.id, tag.id, regular)
      expect(TopicUser.get(topic, user).notification_level).to eq tracking
    end

    it "watches or tracks on change using a synonym" do
      user = Fabricate(:user)
      tag = Fabricate(:tag)
      synonym = Fabricate(:tag, target_tag: tag)
      post = create_post(tags: [tag.name])
      topic = post.topic

      TopicUser.change(user.id, topic.id, total_msecs_viewed: 1)

      TagUser.change(user.id, synonym.id, tracking)
      expect(TopicUser.get(topic, user).notification_level).to eq tracking

      TagUser.change(user.id, synonym.id, watching)
      expect(TopicUser.get(topic, user).notification_level).to eq watching

      TagUser.change(user.id, synonym.id, regular)
      expect(TopicUser.get(topic, user).notification_level).to eq tracking

      expect(TagUser.where(user_id: user.id, tag_id: synonym.id).first).to be_nil
      expect(TagUser.where(user_id: user.id, tag_id: tag.id).first).to be_present
    end
  end

  describe "batch_set" do
    it "watches and unwatches tags correctly" do
      user = Fabricate(:user)
      tag = Fabricate(:tag)
      post = create_post(tags: [tag.name])
      topic = post.topic

      # we need topic user record to ensure watch picks up other wise it is implicit
      TopicUser.change(user.id, topic.id, total_msecs_viewed: 1)

      TagUser.batch_set(user, :tracking, [tag.name])

      expect(TopicUser.get(topic, user).notification_level).to eq tracking

      TagUser.batch_set(user, :watching, [tag.name])

      expect(TopicUser.get(topic, user).notification_level).to eq watching

      TagUser.batch_set(user, :watching, [])

      expect(TopicUser.get(topic, user).notification_level).to eq tracking
    end

    it "watches and unwatches tags correctly using tag synonym" do
      user = Fabricate(:user)
      tag = Fabricate(:tag)
      synonym = Fabricate(:tag, target_tag: tag)
      post = create_post(tags: [tag.name])
      topic = post.topic

      # we need topic user record to ensure watch picks up other wise it is implicit
      TopicUser.change(user.id, topic.id, total_msecs_viewed: 1)

      TagUser.batch_set(user, :tracking, [synonym.name])

      expect(TopicUser.get(topic, user).notification_level).to eq tracking

      TagUser.batch_set(user, :watching, [synonym.name])

      expect(TopicUser.get(topic, user).notification_level).to eq watching

      TagUser.batch_set(user, :watching, [])

      expect(TopicUser.get(topic, user).notification_level).to eq tracking
    end
  end

  describe "integration" do
    fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
    fab!(:watched_tag, :tag)
    let(:muted_tag) { Fabricate(:tag) }

    fab!(:tracked_tag, :tag)

    context "with some tag notification settings" do
      before { Jobs.run_immediately! }

      let :watched_post do
        TagUser.create!(
          user: user,
          tag: watched_tag,
          notification_level: TagUser.notification_levels[:watching],
        )
        create_post(tags: [watched_tag.name])
      end

      let :tracked_post do
        TagUser.create!(
          user: user,
          tag: tracked_tag,
          notification_level: TagUser.notification_levels[:tracking],
        )
        create_post(tags: [tracked_tag.name])
      end

      it "sets notification levels correctly" do
        # define a wide open tag group to ensure it also works
        group = TagGroup.new(name: "Visible & usable by everyone", tag_names: [watched_tag.name])
        group.permissions = [
          [Group::AUTO_GROUPS[:everyone], TagGroupPermission.permission_types[:full]],
        ]
        group.save!

        expect(Notification.where(user_id: user.id, topic_id: watched_post.topic_id).count).to eq 1
        expect(Notification.where(user_id: user.id, topic_id: tracked_post.topic_id).count).to eq 0

        TopicUser.change(user.id, tracked_post.topic.id, total_msecs_viewed: 1)
        tu = TopicUser.get(tracked_post.topic, user)
        expect(tu.notification_level).to eq TopicUser.notification_levels[:tracking]
        expect(tu.notifications_reason_id).to eq TopicUser.notification_reasons[:auto_track_tag]
      end

      it "sets notification level to the highest one if there are multiple tags" do
        user.user_option.update!(watched_precedence_over_muted: true)

        TagUser.create!(
          user: user,
          tag: tracked_tag,
          notification_level: TagUser.notification_levels[:tracking],
        )
        TagUser.create!(
          user: user,
          tag: muted_tag,
          notification_level: TagUser.notification_levels[:muted],
        )
        TagUser.create!(
          user: user,
          tag: watched_tag,
          notification_level: TagUser.notification_levels[:watching],
        )

        post = create_post(tags: [muted_tag.name, tracked_tag.name, watched_tag.name])

        expect(Notification.where(user_id: user.id, topic_id: post.topic_id).count).to eq 1

        TopicUser.change(user.id, post.topic.id, total_msecs_viewed: 1)
        tu = TopicUser.get(post.topic, user)
        expect(tu.notification_level).to eq TopicUser.notification_levels[:watching]
        expect(tu.notifications_reason_id).to eq TopicUser.notification_reasons[:auto_watch_tag]
      end

      it "can start watching after tag has been added" do
        post = create_post

        # this is assuming post was already visited in the past, but now cause tag
        # was added we should start watching it
        TopicUser.change(user.id, post.topic.id, total_msecs_viewed: 1)
        TagUser.create!(
          user: user,
          tag: watched_tag,
          notification_level: TagUser.notification_levels[:watching],
        )

        DiscourseTagging.tag_topic_by_names(post.topic, Guardian.new(user), [watched_tag.name])
        post.topic.save!

        tu = TopicUser.get(post.topic, user)
        expect(tu.notification_level).to eq(TopicUser.notification_levels[:watching])
      end

      it "can stop watching after tag has changed" do
        watched_tag2 = Fabricate(:tag)
        TagUser.create!(
          user: user,
          tag: watched_tag,
          notification_level: TagUser.notification_levels[:watching],
        )
        TagUser.create!(
          user: user,
          tag: watched_tag2,
          notification_level: TagUser.notification_levels[:watching],
        )

        post = create_post(tags: [watched_tag.name, watched_tag2.name])

        TopicUser.change(user.id, post.topic_id, total_msecs_viewed: 1)
        expect(
          TopicUser.get(post.topic, user).notification_level,
        ).to eq TopicUser.notification_levels[:watching]

        DiscourseTagging.tag_topic_by_names(post.topic, Guardian.new(user), [watched_tag.name])
        post.topic.save!
        expect(
          TopicUser.get(post.topic, user).notification_level,
        ).to eq TopicUser.notification_levels[:watching]

        DiscourseTagging.tag_topic_by_names(post.topic, Guardian.new(user), [])
        post.topic.save!
        expect(
          TopicUser.get(post.topic, user).notification_level,
        ).to eq TopicUser.notification_levels[:tracking]
      end

      it "correctly handles staff tags" do
        staff = Fabricate(:admin, refresh_auto_groups: true)
        topic = create_post.topic

        create_staff_only_tags(["foo"])

        result = DiscourseTagging.tag_topic_by_names(topic, Guardian.new(user), ["foo"])
        expect(result).to eq(false)
        expect(topic.errors[:base].length).to eq(1)

        result = DiscourseTagging.tag_topic_by_names(topic, Guardian.new(staff), ["foo"])
        expect(result).to eq(true)

        topic.errors.clear

        result = DiscourseTagging.tag_topic_by_names(topic, Guardian.new(user), [])
        expect(result).to eq(false)
        expect(topic.errors[:base].length).to eq(1)

        topic.reload

        result = DiscourseTagging.tag_topic_by_names(topic, Guardian.new(user), %w[foo bar])
        expect(result).to eq(true)

        topic.reload
        expect(topic.tags.length).to eq(2)
      end

      it "does not override user's manual topic notification level changes when auto_track runs" do
        tracked_tag = Fabricate(:tag)
        other_tag = Fabricate(:tag)
        post = create_post(tags: [tracked_tag.name])

        TopicUser.change(user.id, post.topic_id, total_msecs_viewed: 1)
        TagUser.change(user.id, tracked_tag.id, tracking)

        tu = TopicUser.get(post.topic, user)
        expect(tu.notification_level).to eq tracking

        # user manually sets topic to regular
        TopicUser.change(
          user.id,
          post.topic_id,
          notification_level: TopicUser.notification_levels[:regular],
        )
        tu = TopicUser.get(post.topic, user)
        expect(tu.notification_level).to eq regular
        expect(tu.notifications_reason_id).to eq TopicUser.notification_reasons[:user_changed]

        # changing another tag triggers auto_track/auto_watch for the user
        TagUser.change(user.id, other_tag.id, watching)

        tu = TopicUser.get(post.topic, user)
        expect(tu.notification_level).to eq regular
      end

      it "does not override user's manual topic notification level changes when auto_watch runs" do
        post = create_post(tags: [watched_tag.name])
        other_tag = Fabricate(:tag)

        TopicUser.change(user.id, post.topic_id, total_msecs_viewed: 1)
        TagUser.create!(
          user: user,
          tag: watched_tag,
          notification_level: TagUser.notification_levels[:watching],
        )
        TagUser.auto_watch(user_id: user.id)

        tu = TopicUser.get(post.topic, user)
        expect(tu.notification_level).to eq watching

        # user manually sets topic to tracking
        TopicUser.change(
          user.id,
          post.topic_id,
          notification_level: TopicUser.notification_levels[:tracking],
        )
        tu = TopicUser.get(post.topic, user)
        expect(tu.notification_level).to eq tracking
        expect(tu.notifications_reason_id).to eq TopicUser.notification_reasons[:user_changed]

        # changing another tag triggers auto_track/auto_watch for the user
        TagUser.change(user.id, other_tag.id, watching)

        tu = TopicUser.get(post.topic, user)
        expect(tu.notification_level).to eq tracking
      end

      it "is destroyed when a user is deleted" do
        TagUser.create!(
          user: user,
          tag: tracked_tag,
          notification_level: TagUser.notification_levels[:tracking],
        )
        user.destroy!
        expect(TagUser.where(user_id: user.id).count).to eq(0)
      end
    end
  end

  describe "#notification_levels_for" do
    let!(:tag1) { Fabricate(:tag) }
    let!(:tag2) { Fabricate(:tag) }
    let!(:tag3) { Fabricate(:tag) }
    let!(:tag4) { Fabricate(:tag) }

    context "for anon" do
      let(:user) { nil }

      before do
        SiteSetting.default_tags_watching = tag1.name
        SiteSetting.default_tags_tracking = tag2.name
        SiteSetting.default_tags_watching_first_post = tag3.name
        SiteSetting.default_tags_muted = tag4.name
      end

      it "every tag from the default_tags_* site settings get overridden to watching_first_post, except for muted" do
        levels = TagUser.notification_levels_for(user)
        expect(levels[tag1.id][:level]).to eq(TagUser.notification_levels[:regular])
        expect(levels[tag2.id][:level]).to eq(TagUser.notification_levels[:regular])
        expect(levels[tag3.id][:level]).to eq(TagUser.notification_levels[:regular])
        expect(levels[tag4.id][:level]).to eq(TagUser.notification_levels[:muted])
      end
    end

    context "for a user" do
      let(:user) { Fabricate(:user) }

      before do
        TagUser.create(
          user: user,
          tag: tag1,
          notification_level: TagUser.notification_levels[:watching],
        )
        TagUser.create(
          user: user,
          tag: tag2,
          notification_level: TagUser.notification_levels[:tracking],
        )
        TagUser.create(
          user: user,
          tag: tag3,
          notification_level: TagUser.notification_levels[:watching_first_post],
        )
        TagUser.create(
          user: user,
          tag: tag4,
          notification_level: TagUser.notification_levels[:muted],
        )
      end

      it "gets the tag_user notification levels for all tags the user is tracking and does not
      include tags the user is not tracking at all" do
        tag5 = Fabricate(:tag)
        levels = TagUser.notification_levels_for(user)
        expect(levels[tag1.id][:level]).to eq(TagUser.notification_levels[:watching])
        expect(levels[tag2.id][:level]).to eq(TagUser.notification_levels[:tracking])
        expect(levels[tag3.id][:level]).to eq(TagUser.notification_levels[:watching_first_post])
        expect(levels[tag4.id][:level]).to eq(TagUser.notification_levels[:muted])
        expect(levels.key?(tag5.id)).to eq(false)
      end

      it "does not show a tag is tracked if the user does not belong to the tag group with permissions" do
        group = Fabricate(:group)
        tag_group = Fabricate(:tag_group, tags: [tag2], permissions: { group.name => 1 })

        expect(TagUser.notification_levels_for(user).keys).to match_array(
          [tag1.id, tag3.id, tag4.id],
        )
      end

      it "reuses the user's guardian when passed" do
        guardian = user.guardian
        guardian.allowed_category_ids

        queries =
          track_sql_queries do
            expect(TagUser.notification_levels_for(user, guardian:).keys).to contain_exactly(
              tag1.id,
              tag2.id,
              tag3.id,
              tag4.id,
            )
          end

        expect(queries.none? { |sql| sql.include?('FROM "categories"') }).to eq(true)
      end

      it "does not reuse a guardian built from a different user instance with stale permissions" do
        group = Fabricate(:group)
        Fabricate(:tag_group, tags: [tag2], permissions: { group.name => 1 })

        stale_guardian = User.find(user.id).guardian
        user.update!(admin: true)

        expect(TagUser.notification_levels_for(user, guardian: stale_guardian).keys).to(
          contain_exactly(tag1.id, tag2.id, tag3.id, tag4.id),
        )
      end
    end
  end
end
