# frozen_string_literal: true

RSpec.describe Reviewable, type: :model do
  describe "Validations" do
    it { is_expected.to validate_length_of(:reject_reason).is_at_most(2000) }
  end

  describe ".create" do
    fab!(:admin)
    fab!(:user)

    let(:reviewable) { Fabricate.build(:reviewable, created_by: admin) }

    it { is_expected.to have_many(:reviewable_scores).dependent(:destroy) }
    it { is_expected.to have_many(:reviewable_histories).dependent(:destroy) }
    it { is_expected.to have_many(:reviewable_notes).dependent(:destroy) }

    it "can create a reviewable object" do
      expect(reviewable).to be_present
      expect(reviewable.pending?).to eq(true)
      expect(reviewable.created_by).to eq(admin)

      expect(reviewable.editable_for(Guardian.new(admin))).to be_blank

      expect(reviewable.payload).to be_present
      expect(reviewable.version).to eq(0)
      expect(reviewable.payload["name"]).to eq("bandersnatch")
      expect(reviewable.payload["list"]).to eq([1, 2, 3])
    end

    it "can add a target" do
      reviewable.target = user
      reviewable.save!

      expect(reviewable.target_type).to eq("User")
      expect(reviewable.target_id).to eq(user.id)
      expect(reviewable.target).to eq(user)
    end
  end

  describe ".needs_review!" do
    fab!(:admin)
    fab!(:user)

    it "creates a reviewable on the first call and reuses it on the second" do
      r0 = ReviewableUser.needs_review!(target: user, created_by: admin)
      expect(r0).to be_present

      r0.update_column(:status, Reviewable.statuses[:approved])

      r1 = ReviewableUser.needs_review!(target: user, created_by: admin)
      expect(r1.id).to eq(r0.id)
      expect(r1.pending?).to eq(true)
    end

    it "adds the topic and category from the post" do
      post = Fabricate(:post)
      reviewable = ReviewableFlaggedPost.needs_review!(target: post, created_by: Fabricate(:user))
      expect(reviewable.topic).to eq(post.topic)
      expect(reviewable.category).to eq(post.topic.category)
    end

    it "updates the category when the topic's category changes" do
      post = Fabricate(:post)
      moderator = Fabricate(:moderator, refresh_auto_groups: true)
      reviewable = PostActionCreator.spam(moderator, post).reviewable
      expect(reviewable.category).to eq(post.topic.category)
      new_cat = Fabricate(:category)
      PostRevisor.new(post).revise!(moderator, category_id: new_cat.id)
      expect(post.topic.reload.category).to eq(new_cat)
      expect(reviewable.reload.category).to eq(new_cat)
    end

    it "can create multiple objects with a NULL target" do
      r0 =
        ReviewableQueuedPost.needs_review!(
          created_by: admin,
          payload: {
            raw: "hello world I am a post",
          },
        )
      expect(r0).to be_present
      r0.update_column(:status, Reviewable.statuses[:approved])

      r1 =
        ReviewableQueuedPost.needs_review!(
          created_by: admin,
          payload: {
            raw: "another post's contents",
          },
        )

      expect(ReviewableQueuedPost.count).to eq(2)
      expect(r1.id).not_to eq(r0.id)
      expect(r1.pending?).to eq(true)
      expect(r0.pending?).to eq(false)
    end

    it "creates a new reviewable when the target has a reviewable of another type" do
      r0 = Fabricate(:reviewable_queued_post)
      r0.perform(admin, :approve_post)

      r1 = ReviewableFlaggedPost.needs_review!(created_by: admin, target: r0.target)
      expect(r1.pending?).to eq(true)
    end

    it "triggers one transition to pending once the re-opening score is added" do
      ReviewableUser.needs_review!(target: user, created_by: admin).transition_to(:approved, admin)

      events =
        DiscourseEvent.track_events do
          2.times do
            ReviewableUser.needs_review!(target: user, created_by: admin).add_score(
              admin,
              ReviewableScore.types[:needs_approval],
            )
          end
        end

      expect(events.map { |event| event[:event_name] }).to eq(
        %i[reviewable_transitioned_to reviewable_score_updated],
      )
      expect(events.first[:params]).to eq([:pending, Reviewable.find_by(target: user)])
    end

    it "does not trigger a transition to pending when the re-opening score takes action" do
      ReviewableUser.needs_review!(target: user, created_by: admin).transition_to(:approved, admin)

      events =
        DiscourseEvent.track_events(:reviewable_transitioned_to) do
          ReviewableUser.needs_review!(target: user, created_by: admin).add_score(
            admin,
            ReviewableScore.types[:needs_approval],
            take_action: true,
          )
        end

      expect(events).to be_empty
    end

    it "saves the score added after re-opening an ignored reviewable" do
      post = Fabricate(:post)
      reviewable = ReviewableFlaggedPost.needs_review!(target: post, created_by: admin)
      reviewable.add_score(user, PostActionType.types[:off_topic])
      reviewable.transition_to(:ignored, admin)

      reopened = ReviewableFlaggedPost.needs_review!(target: post, created_by: admin)
      reviewable_score = reopened.add_score(user, PostActionType.types[:off_topic])

      expect(reopened.reload.score).to eq(reviewable_score.score)
    end

    it "preserves an approved queued reviewable when reusing the target's flagged reviewable" do
      r0 = Fabricate(:reviewable_queued_post)
      r0.perform(admin, :approve_post)
      expect(r0.reload.status).to eq("approved")

      r1 = ReviewableFlaggedPost.needs_review!(created_by: admin, target: r0.target)
      expect(r1.pending?).to eq(true)

      ReviewableFlaggedPost.needs_review!(created_by: admin, target: r0.target)

      expect(r1.reload.pending?).to eq(true)
      expect(r0.reload.status).to eq("approved")
    end
  end

  describe ".viewable_by" do
    fab!(:admin)
    fab!(:pm_author, :user)
    fab!(:pm_recipient, :user)
    fab!(:outsider_moderator, :moderator)
    fab!(:pm_topic) { Fabricate(:private_message_topic, user: pm_author, recipient: pm_recipient) }
    fab!(:pm_post) { Fabricate(:post, topic: pm_topic, user: pm_author) }
    fab!(:reviewable) do
      ReviewablePost.needs_review!(
        target: pm_post,
        created_by: Discourse.system_user,
        reviewable_by_moderator: true,
      )
    end

    it "excludes private-message reviewables from moderators outside the conversation" do
      expect(described_class.viewable_by(outsider_moderator)).not_to exist(id: reviewable.id)
    end

    it "includes private-message reviewables for admins" do
      expect(described_class.viewable_by(admin)).to exist(id: reviewable.id)
    end

    it "includes every reviewable on a flagged private message for moderators outside the conversation" do
      flagged_reviewable =
        Fabricate(:reviewable_flagged_post, target: pm_post, topic: pm_topic, category: nil)

      expect(described_class.viewable_by(outsider_moderator)).to exist(id: flagged_reviewable.id)
      expect(described_class.viewable_by(outsider_moderator)).to exist(id: reviewable.id)
    end

    it "includes private-message reviewables for moderators allowed in the conversation" do
      pm_topic.topic_allowed_users.create!(user: outsider_moderator)

      expect(described_class.viewable_by(outsider_moderator)).to exist(id: reviewable.id)
    end

    it "excludes queued replies to private messages from moderators outside the conversation" do
      queued_reply = Fabricate(:reviewable_queued_post, topic: pm_topic, category: nil)

      expect(described_class.viewable_by(outsider_moderator)).not_to exist(id: queued_reply.id)
    end

    it "excludes hidden private-message targets when the reviewable has no topic" do
      reviewable.update_columns(topic_id: nil)

      expect(described_class.viewable_by(outsider_moderator)).not_to exist(id: reviewable.id)
    end
  end

  describe ".viewable_by with post targets" do
    fab!(:group)
    fab!(:reviewer) { Fabricate(:user, groups: [group]) }
    fab!(:category)
    fab!(:moderation_group) { Fabricate(:category_moderation_group, category:, group:) }
    fab!(:topic) { Fabricate(:topic, category:) }
    fab!(:post) { Fabricate(:post, topic:) }
    fab!(:reviewable) { Fabricate(:reviewable_flagged_post, target: post, topic:, category:) }

    before { SiteSetting.enable_category_group_moderation = true }

    it "checks whisper group membership" do
      post.update_column(:post_type, Post.types[:whisper])
      expect(described_class.viewable_by(reviewer)).not_to exist(id: reviewable.id)

      SiteSetting.whispers_allowed_groups = group.id.to_s
      expect(described_class.viewable_by(reviewer)).to exist(id: reviewable.id)
    end

    it "excludes shared drafts the reviewer cannot see" do
      Fabricate(:shared_draft, topic:)

      expect(described_class.viewable_by(reviewer)).not_to exist(id: reviewable.id)
    end

    it "excludes targets moved to categories the reviewer does not moderate" do
      [
        Fabricate(:category),
        Fabricate(:private_category, group: Fabricate(:group)),
      ].each do |other_category|
        topic.update_columns(category_id: other_category.id)

        expect(described_class.viewable_by(reviewer)).not_to exist(id: reviewable.id)
      end
    end

    it "checks the target's current private-message topic when reviewable metadata is stale" do
      post.update_columns(topic_id: Fabricate(:private_message_topic).id)

      expect(described_class.viewable_by(reviewer)).not_to exist(id: reviewable.id)
    end

    it "loads hidden and deleted targets only within an explicit deleted-content scope" do
      post.update!(hidden: true)
      post.trash!
      topic.trash!

      loaded =
        described_class.with_deleted_content do
          described_class.viewable_by(reviewer).find(reviewable.id)
        end

      expect(loaded.target).to eq(post)
      expect(loaded.topic).to eq(topic)
      expect(described_class.find(reviewable.id).target).to be_nil
      expect(described_class.find(reviewable.id).topic).to be_nil
    end
  end

  describe ".list_for" do
    fab!(:user)

    it "returns an empty list for nil user" do
      expect(Reviewable.list_for(nil)).to eq([])
    end

    context "with a pending item" do
      fab!(:post)
      let(:reviewable) { Fabricate(:reviewable, target: post) }

      it "works with the reviewable by moderator flag" do
        reviewable.reviewable_by_moderator = true
        reviewable.save!

        expect(Reviewable.list_for(user, status: :pending)).to be_empty
        user.update_column(:moderator, true)
        expect(Reviewable.list_for(user, status: :pending)).to eq([reviewable])

        # Admins can review everything
        user.update_columns(moderator: false, admin: true)
        expect(Reviewable.list_for(user, status: :pending)).to eq([reviewable])
      end

      it "lists a reviewable once for a member of multiple category moderation groups" do
        SiteSetting.enable_category_group_moderation = true
        groups = Fabricate.times(2, :group)
        category = Fabricate(:category, moderating_groups: groups)
        reviewable.update!(category:)

        expect(Reviewable.list_for(user, status: :pending)).to be_empty
        groups.each { |group| group.add(user) }
        expect(Reviewable.list_for(user, status: :pending)).to eq([reviewable])

        # Admins can review everything
        groups.each { |group| group.remove(user) }
        user.update_columns(moderator: false, admin: true)
        expect(Reviewable.list_for(user, status: :pending)).to eq([reviewable])
      end

      it "doesn't allow review by group when disabled" do
        SiteSetting.enable_category_group_moderation = false
        group = Fabricate(:group)
        category = Fabricate(:category)
        Fabricate(:category_moderation_group, category:, group:)
        reviewable.category_id = category.id
        reviewable.save!

        GroupUser.create!(group_id: group.id, user_id: user.id)
        expect(Reviewable.list_for(user, status: :pending)).to be_blank
      end

      context "as an admin" do
        before { user.update_columns(moderator: false, admin: true) }

        it "can filter by the target_created_by_id attribute" do
          different_reviewable = Fabricate(:reviewable)
          reviewables =
            Reviewable.list_for(user, username: different_reviewable.target_created_by.username)
          expect(reviewables).to include(different_reviewable)
          reviewables = Reviewable.list_for(user, username: user.username)
          expect(reviewables).not_to include(different_reviewable)
        end

        it "can filter by the created_by_id attribute if there is no target" do
          qp = Fabricate(:reviewable_queued_post)
          reviewables = Reviewable.list_for(user, username: qp.created_by.username)
          expect(reviewables).to include(qp)
          reviewables = Reviewable.list_for(user, username: user.username)
          expect(reviewables).not_to include(qp)
        end

        it "can filter by who reviewed the flag" do
          reviewable = Fabricate(:reviewable_flagged_post)
          admin = Fabricate(:admin)
          reviewable.perform(admin, :ignore_and_do_nothing)

          reviewables = Reviewable.list_for(user, status: :all, reviewed_by: admin.username)

          expect(reviewables).to contain_exactly(reviewable)
        end

        it "does not filter by status when status parameter is set to all" do
          rejected_reviewable =
            Fabricate(:reviewable, target: post, status: Reviewable.statuses[:rejected])
          reviewables = Reviewable.list_for(user, status: :all)
          expect(reviewables).to match_array [reviewable, rejected_reviewable]
        end

        it "does not include reviewables of unknown type" do
          unknown_reviewable = Fabricate(:reviewable, target: post)
          unknown_reviewable.update_column(:type, "UnknownPlugin")
          reviewables = Reviewable.list_for(user, status: :all)
          expect(reviewables).to match_array [reviewable]
        end

        it "supports sorting" do
          r0 = Fabricate(:reviewable, score: 100, created_at: 3.months.ago)
          r1 = Fabricate(:reviewable, score: 999, created_at: 1.month.ago)

          list = Reviewable.list_for(user, sort_order: "score")
          expect(list[0].id).to eq(r1.id)
          expect(list[1].id).to eq(r0.id)

          list = Reviewable.list_for(user, sort_order: "score_asc")
          expect(list[0].id).to eq(r0.id)
          expect(list[1].id).to eq(r1.id)

          list = Reviewable.list_for(user, sort_order: "created_at")
          expect(list[0].id).to eq(r1.id)
          expect(list[1].id).to eq(r0.id)

          list = Reviewable.list_for(user, sort_order: "created_at_asc")
          expect(list[0].id).to eq(r0.id)
          expect(list[1].id).to eq(r1.id)
        end

        describe "Including pending queued posts even if they don't pass the minimum priority threshold" do
          let(:queued_post) do
            Fabricate(:reviewable_queued_post, score: 0, target: post, force_review: true)
          end
          let(:queued_user) { Fabricate(:reviewable_user, score: 0, force_review: true) }

          before do
            SiteSetting.reviewable_default_visibility = :high
            Reviewable.set_priorities(high: 10)
          end

          it "includes queued posts when searching for pending reviewables" do
            expect(Reviewable.list_for(user)).to contain_exactly(queued_post, queued_user)
          end

          it "includes resolved queued posts and users when filtering by their status" do
            queued_post.update!(status: :approved)
            queued_user.update!(status: :rejected)

            expect(Reviewable.list_for(user, status: :approved)).to contain_exactly(queued_post)
            expect(Reviewable.list_for(user, status: :rejected)).to contain_exactly(queued_user)
          end

          it "excludes pending queued posts when applying a different status filter" do
            expect(Reviewable.list_for(user, status: :deleted)).to be_empty
          end

          it "excludes pending queued posts when applying a different type filter" do
            expect(Reviewable.list_for(user, type: ReviewableFlaggedPost.name)).to be_empty
          end
        end
      end
    end

    context "with a category restriction" do
      fab!(:category) { Fabricate(:category, read_restricted: true) }
      let(:topic) { Fabricate(:topic, category: category) }
      let(:post) { Fabricate(:post, topic: topic) }

      fab!(:moderator)
      fab!(:admin)

      it "respects category id on the reviewable" do
        reviewable =
          ReviewableFlaggedPost.needs_review!(
            target: post,
            created_by: Fabricate(:user),
            reviewable_by_moderator: true,
          )
        expect(reviewable.category).to eq(category)
        expect(Reviewable.list_for(moderator)).not_to include(reviewable)
        expect(Reviewable.list_for(admin)).to include(reviewable)

        category.set_permissions(staff: :full)
        category.save

        expect(Reviewable.list_for(moderator)).to include(reviewable)
      end
    end
  end

  describe ".unseen_list_for" do
    fab!(:admin)
    fab!(:moderator)
    fab!(:group)
    fab!(:category)
    fab!(:user) { Fabricate(:user, groups: [group]) }
    fab!(:admin_reviewable) { Fabricate(:reviewable, reviewable_by_moderator: false) }
    fab!(:mod_reviewable) { Fabricate(:reviewable, reviewable_by_moderator: true) }
    fab!(:category_moderation_group) { Fabricate(:category_moderation_group, category:, group:) }
    fab!(:group_reviewable) { Fabricate(:reviewable, reviewable_by_moderator: false, category:) }

    context "for admins" do
      it "returns a list of pending reviewables that haven't been seen by the user" do
        list = Reviewable.unseen_list_for(admin, preload: false)
        expect(list).to contain_exactly(admin_reviewable, mod_reviewable, group_reviewable)
        admin_reviewable.update!(status: Reviewable.statuses[:approved])
        list = Reviewable.unseen_list_for(admin, preload: false)
        expect(list).to contain_exactly(mod_reviewable, group_reviewable)
        admin.update!(last_seen_reviewable_id: group_reviewable.id)
        expect(Reviewable.unseen_list_for(admin, preload: false).empty?).to eq(true)
      end
    end

    context "for moderators" do
      it "returns a list of pending reviewables that haven't been seen by the user" do
        list = Reviewable.unseen_list_for(moderator, preload: false)
        expect(list).to contain_exactly(mod_reviewable)

        group_reviewable.update!(reviewable_by_moderator: true)

        list = Reviewable.unseen_list_for(moderator, preload: false)
        expect(list).to contain_exactly(mod_reviewable, group_reviewable)

        moderator.update!(last_seen_reviewable_id: mod_reviewable.id)

        list = Reviewable.unseen_list_for(moderator, preload: false)
        expect(list).to contain_exactly(group_reviewable)
      end
    end

    context "for group moderators" do
      before { SiteSetting.enable_category_group_moderation = true }

      it "returns a list of pending reviewables that haven't been seen by the user" do
        list = Reviewable.unseen_list_for(user, preload: false)
        expect(list).to contain_exactly(group_reviewable)

        user.update!(last_seen_reviewable_id: group_reviewable.id)

        list = Reviewable.unseen_list_for(user, preload: false)
        expect(list).to be_empty
      end
    end
  end

  describe ".viewable_by with category moderation ACL grants" do
    fab!(:acl_user, :user)
    fab!(:category)
    fab!(:other_category, :category)
    fab!(:private_category) { Fabricate(:private_category, group: Fabricate(:group)) }
    fab!(:in_category) { Fabricate(:reviewable, reviewable_by_moderator: false, category:) }
    fab!(:in_other) do
      Fabricate(:reviewable, reviewable_by_moderator: false, category: other_category)
    end
    fab!(:in_private) do
      Fabricate(:reviewable, reviewable_by_moderator: false, category: private_category)
    end
    fab!(:uncategorized) { Fabricate(:reviewable, reviewable_by_moderator: false) }

    before { SiteSetting.enable_category_moderation_acl = true }

    def grant(target, permission)
      AccessControlList.create!(
        target:,
        permission:,
        source: "core",
        allowed_user_ids: [acl_user.id],
      )
    end

    it "shows nothing without a grant" do
      expect(Reviewable.viewable_by(acl_user, preload: false)).to be_empty
    end

    it "lists only the granted category for moderate" do
      grant(category, "moderate")

      expect(Reviewable.viewable_by(acl_user, preload: false)).to contain_exactly(in_category)
      expect(Reviewable.list_for(acl_user)).to contain_exactly(in_category)
    end

    it "lists only the granted category for manage_private_spaces" do
      grant(category, "manage_private_spaces")

      expect(Reviewable.viewable_by(acl_user, preload: false)).to contain_exactly(in_category)
      expect(Reviewable.list_for(acl_user)).to contain_exactly(in_category)
    end

    it "still hides reviewables in other categories the user cannot see" do
      grant(category, "moderate")

      expect(Reviewable.viewable_by(acl_user, preload: false)).to contain_exactly(in_category)
    end

    it "works with legacy category group moderation off" do
      SiteSetting.enable_category_group_moderation = false
      grant(category, "moderate")

      expect(Reviewable.viewable_by(acl_user, preload: false)).to contain_exactly(in_category)
      expect(Reviewable.list_for(acl_user)).to contain_exactly(in_category)
    end

    it "does nothing when the ACL setting is disabled, even with legacy moderation on" do
      SiteSetting.enable_category_group_moderation = true
      SiteSetting.enable_category_moderation_acl = false
      grant(category, "moderate")

      expect(Reviewable.viewable_by(acl_user, preload: false)).to be_empty
    end
  end

  it "valid_types returns the appropriate types" do
    expect(Reviewable.valid_type?("ReviewableUser")).to eq(true)
    expect(Reviewable.valid_type?("ReviewableQueuedPost")).to eq(true)
    expect(Reviewable.valid_type?("ReviewableFlaggedPost")).to eq(true)
    expect(Reviewable.valid_type?(nil)).to eq(false)
    expect(Reviewable.valid_type?("")).to eq(false)
    expect(Reviewable.valid_type?("Reviewable")).to eq(false)
    expect(Reviewable.valid_type?("ReviewableDoesntExist")).to eq(false)
    expect(Reviewable.valid_type?("User")).to eq(false)
  end

  describe ".source_for" do
    it "returns the correct source" do
      expect(Reviewable.source_for(ReviewablePost)).to eq("core")
      expect(Reviewable.source_for(ReviewableFlaggedPost)).to eq("core")
      expect(Reviewable.source_for(ReviewableQueuedPost)).to eq("core")
      expect(Reviewable.source_for(ReviewableUser)).to eq("core")
      expect(Reviewable.source_for("NonExistentType")).to eq("unknown")
    end
  end

  describe "loading a reviewable whose type is no longer defined" do
    fab!(:admin)
    fab!(:reviewable, :reviewable_flagged_post)

    before { reviewable.update_columns(type: "ReviewableDoesntExist", type_source: "some-plugin") }

    it "loads it as an unknown type instead of raising" do
      unknown = Reviewable.find(reviewable.id)

      expect(unknown).to be_a(Reviewable::UnknownType)
      expect(unknown.type).to eq("ReviewableDoesntExist")
      expect(unknown.actions_for(admin.guardian).to_a).to be_empty
    end

    it "keeps the type and source when transitioned" do
      unknown = Reviewable.find(reviewable.id)

      expect(unknown.transition_to(:ignored, admin)).to eq(true)

      expect(Reviewable.where(id: reviewable.id).pick(:type, :type_source)).to eq(
        %w[ReviewableDoesntExist some-plugin],
      )
    end

    it "is excluded from the review queue" do
      expect(Reviewable.list_for(admin)).to be_empty
    end
  end

  describe ".unknown_types_and_sources" do
    it "returns an empty array when no unknown types are present" do
      expect(Reviewable.unknown_types_and_sources).to eq([])
    end

    context "with reviewables of unknown type or sources" do
      fab!(:core_type) do
        type = Fabricate(:reviewable)
        type.update_columns(type: "ReviewableDoesntExist", type_source: "core")
        type
      end

      fab!(:known_core_type) do
        type = Fabricate(:reviewable)
        type.update_columns(type: "ReviewableFlaggedPost", type_source: "core")
        type
      end

      fab!(:unknown_type) do
        type = Fabricate(:reviewable)
        type.update_columns(type: "UnknownType", type_source: "unknown")
        type
      end

      fab!(:plugin_type) do
        type = Fabricate(:reviewable)
        type.update_columns(type: "PluginReviewableDoesntExist", type_source: "my-plugin")
        type
      end

      fab!(:plugin_type2) do
        type = Fabricate(:reviewable)
        type.update_columns(type: "PluginReviewableStillDoesntExist", type_source: "my-plugin")
        type
      end

      fab!(:plugin_type3) do
        type = Fabricate(:reviewable)
        type.update_columns(
          type: "AnotherPluginReviewableDoesntExist",
          type_source: "another-plugin",
        )
        type
      end

      fab!(:plugin_type4) do
        type = Fabricate(:reviewable)
        type.update_columns(type: "ThisIsGettingSilly", type_source: "zzz-last-plugin")
        type
      end

      fab!(:unknown_type2) do
        type = Fabricate(:reviewable)
        type.update_columns(type: "AnotherUnknownType", type_source: "unknown")
        type
      end

      it "returns an array of unknown types, sorted by source (with 'unknown' always last), then by type" do
        expect(Reviewable.unknown_types_and_sources).to eq(
          [
            { type: "AnotherPluginReviewableDoesntExist", source: "another-plugin" },
            { type: "ReviewableDoesntExist", source: "core" },
            { type: "PluginReviewableDoesntExist", source: "my-plugin" },
            { type: "PluginReviewableStillDoesntExist", source: "my-plugin" },
            { type: "ThisIsGettingSilly", source: "zzz-last-plugin" },
            { type: "AnotherUnknownType", source: "unknown" },
            { type: "UnknownType", source: "unknown" },
          ],
        )
      end
    end
  end

  describe "events" do
    let!(:moderator) { Fabricate(:moderator) }
    let(:reviewable) { Fabricate(:reviewable) }

    it "triggers events on create, transition_to" do
      event = DiscourseEvent.track(:reviewable_created) { reviewable.save! }
      expect(event).to be_present
      expect(event[:params].first).to eq(reviewable)

      event =
        DiscourseEvent.track(:reviewable_transitioned_to) do
          reviewable.transition_to(:approved, moderator)
        end
      expect(event).to be_present
      expect(event[:params][0]).to eq(:approved)
      expect(event[:params][1]).to eq(reviewable)
      expect(event[:params][2]).to eq(acting_user: moderator)
    end
  end

  describe "#update_fields" do
    it "rejects edits to an inaccessible target before changing its payload" do
      reviewable = Fabricate(:reviewable_flagged_post)
      private_category = Fabricate(:private_category, group: Fabricate(:group))
      reviewable.target.topic.update_columns(category_id: private_category.id)
      original_payload = reviewable.payload.deep_dup

      expect do
        reviewable.update_fields({ payload: { raw: "Updated content" } }, Fabricate(:moderator))
      end.to raise_error(Discourse::InvalidAccess)

      expect(reviewable.reload.payload).to eq(original_payload)
    end
  end

  describe "#perform" do
    fab!(:moderator) { Fabricate(:moderator, refresh_auto_groups: true) }
    let(:post) { Fabricate(:post) }

    context "with DSA classification" do
      fab!(:admin)
      fab!(:post)

      fab!(:reviewable) do
        Fabricate(:reviewable_flagged_post, target: post, target_created_by: post.user)
      end

      let(:classification) do
        {
          community_rule: {
            "ground" => "Be respectful",
            "explanation" => "Personal attacks are not allowed.",
          },
          category: "STATEMENT_CATEGORY_OTHER_VIOLATION_TC",
        }
      end

      before { enable_dsa_reporting }

      it "classifies the moderation decision and records the acting staff member in its note" do
        result = reviewable.perform(admin, :delete_and_agree, dsa_classification: classification)

        expect(result).to be_success
        expect(reviewable.reload).to be_approved
        expect(post.reload).to be_trashed
        expect(reviewable.dsa_statement_of_records.sole).to have_attributes(
          status: "ready",
          classified_by_id: admin.id,
          payload:
            include(
              "incompatible_content_ground" => classification[:community_rule]["ground"],
              "incompatible_content_explanation" => classification[:community_rule]["explanation"],
              "category" => classification[:category],
            ),
        )
        expect(reviewable.reviewable_notes.sole).to have_attributes(
          user: admin,
          content: <<~TEXT.chomp,
            Classified this moderation decision for DSA reporting.
            Community rule: Be respectful
            Category: Other violation of terms and conditions
          TEXT
        )
      end

      it "rolls back moderation and classification when the classification note cannot be saved" do
        TranslationOverride.upsert!(
          "en",
          "dsa_statements.classification_note",
          "x" * (ReviewableNote::MAX_CONTENT_LENGTH + 1),
        )

        expect {
          reviewable.perform(admin, :delete_and_agree, dsa_classification: classification)
        }.to raise_error(ActiveRecord::RecordInvalid)

        expect(reviewable.reload).to be_pending
        expect(post.reload).not_to be_trashed
        expect(reviewable.dsa_statement_of_records).to be_empty
        expect(reviewable.reviewable_notes).to be_empty
      end
    end

    it "hides actions and denies execution for an inaccessible target" do
      reviewable = Fabricate(:reviewable_flagged_post)
      private_category = Fabricate(:private_category, group: Fabricate(:group))
      reviewable.target.topic.update_columns(category_id: private_category.id)

      expect(reviewable.actions_for(moderator.guardian).bundles).to be_empty
      expect { reviewable.perform(moderator, :ignore) }.to raise_error(Reviewable::InvalidAction)
      expect(reviewable.reload).to be_pending
    end

    it "allows moderators to review flagged private messages outside their conversations" do
      topic = Fabricate(:private_message_topic)
      reviewable =
        Fabricate(:reviewable_flagged_post, target: Fabricate(:post, topic:), topic:, category: nil)

      reviewable.perform(moderator, :ignore)

      expect(reviewable.reload).to be_ignored
    end

    it "rolls back the transaction when the action fails" do
      reviewable = Fabricate(:reviewable_queued_post)

      reviewable.stubs(:perform_approve_post).returns(
        Reviewable::PerformResult.new(reviewable, :failure),
      )

      expect { reviewable.perform(moderator, :approve_post) }.not_to change {
        reviewable.reload.version
      }
    end

    it "triggers a notification on create" do
      reviewable = Fabricate(:reviewable_queued_post)
      job = Jobs::NotifyReviewable.jobs.last

      expect(job["args"].first["reviewable_id"]).to eq(reviewable.id)
    end

    it "triggers a notification on update" do
      reviewable = PostActionCreator.create(moderator, post, :inappropriate).reviewable
      reviewable.perform(moderator, :disagree)

      expect {
        PostActionCreator.spam(Fabricate(:user, refresh_auto_groups: true), post)
      }.to change { reviewable.reload.status }.from("rejected").to("pending").and change {
              Jobs::NotifyReviewable.jobs.size
            }.by(1)
    end

    it "triggers a notification on pending -> approve" do
      reviewable = Fabricate(:reviewable_queued_post)

      perform_result = nil
      messages =
        MessageBus.track_publish("/reviewable_action") do
          expect { perform_result = reviewable.perform(moderator, :approve_post) }.to change {
            Jobs::NotifyReviewable.jobs.size
          }.by(1)
        end

      job = Jobs::NotifyReviewable.jobs.last

      expect(job["args"].first["reviewable_id"]).to eq(reviewable.id)
      expect(job["args"].first["updated_reviewable_ids"]).to contain_exactly(reviewable.id)

      expect(messages.size).to eq(1)
      expect(messages.first.data).to eq(
        {
          success: true,
          created_post_id: perform_result.created_post.id,
          created_post_topic_id: perform_result.created_post_topic.id,
          remove_reviewable_ids: [reviewable.id],
          reviewable_id: reviewable.id,
          version: 1,
          reviewable_count: 0,
          unseen_reviewable_count: 0,
        },
      )
    end

    it "addresses a resolved item to its current reviewers independently of the actor's counts" do
      SiteSetting.enable_category_moderation_acl = true
      category = Fabricate(:category)
      reviewer = Fabricate(:user)
      AccessControlList.bulk_insert_flattened_acl!(
        [AccessControlList.flat_acl_for(reviewer, "moderate")],
        category,
        "core",
      )
      reviewable =
        Fabricate(:reviewable_queued_post, category:, topic: Fabricate(:topic, category:))
      client = MessageBus.client_for(reviewer)
      message =
        MessageBus
          .track_publish("/reviewable_action") { reviewable.perform(moderator, :approve_post) }
          .sole
      expect(message.data.keys).to contain_exactly(
        :reviewable_id,
        :remove_reviewable_ids,
        :reviewable_updates,
      )
      expect(client.allowed?(message)).to eq(true)
      expect(MessageBus.client_for(Fabricate(:user)).allowed?(message)).to eq(false)

      AccessControlList.where(target: category).delete_all
      expect(client.allowed?(message)).to eq(false)
    end

    it "addresses each item resolved by an action according to its own visibility" do
      SiteSetting.enable_category_moderation_acl = true
      reviewer = Fabricate(:user)
      visible = Fabricate(:reviewable)
      hidden = Fabricate(:reviewable)
      AccessControlList.bulk_insert_flattened_acl!(
        [AccessControlList.flat_acl_for(reviewer, "moderate")],
        visible.category,
        "core",
      )
      result = Reviewable::PerformResult.new(hidden, :success)
      result.affected_reviewable_ids = [visible.id]
      events =
        MessageBus.track_publish("/reviewable_action") do
          hidden.notify_users(result, moderator.guardian)
        end
      client = MessageBus.client_for(reviewer)

      delivered = events.select { |message| client.allowed?(message) }.sole
      expect(delivered.data[:reviewable_id]).to eq(visible.id)
      expect(delivered.data[:remove_reviewable_ids]).to eq([visible.id])
      expect(delivered.data[:reviewable_updates].keys).to eq([visible.id])
    end

    it "triggers a notification on pending -> reject" do
      reviewable = Fabricate(:reviewable_queued_post)

      messages =
        MessageBus.track_publish("/reviewable_action") do
          expect { reviewable.perform(moderator, :reject_post) }.to change {
            Jobs::NotifyReviewable.jobs.size
          }.by(1)
        end

      job = Jobs::NotifyReviewable.jobs.last

      expect(job["args"].first["reviewable_id"]).to eq(reviewable.id)
      expect(job["args"].first["updated_reviewable_ids"]).to contain_exactly(reviewable.id)

      expect(messages.size).to eq(1)
      expect(messages.first.data).to eq(
        {
          success: true,
          remove_reviewable_ids: [reviewable.id],
          reviewable_id: reviewable.id,
          version: 1,
          reviewable_count: 0,
          unseen_reviewable_count: 0,
        },
      )
    end

    it "keeps the reviewable in the queue when the action leaves it pending" do
      reviewable =
        PostActionCreator.spam(Fabricate(:user, refresh_auto_groups: true), post).reviewable
      UserSilencer.silence(post.user, moderator, post_id: post.id)

      perform_result = nil
      expect { perform_result = reviewable.perform(moderator, :unsilence_user) }.not_to change {
        Jobs::NotifyReviewable.jobs.size
      }

      expect(reviewable.reload).to be_pending
      expect(perform_result.remove_reviewable_ids).to be_empty
    end

    it "triggers a notification on approve -> reject to update status" do
      reviewable = Fabricate(:reviewable_queued_post, status: Reviewable.statuses[:approved])

      expect { reviewable.perform(moderator, :reject_post) }.to raise_error(
        Reviewable::InvalidAction,
      )
    end

    it "triggers a notification on approve -> edit to update status" do
      reviewable = Fabricate(:reviewable_queued_post, status: Reviewable.statuses[:approved])

      expect { reviewable.perform(moderator, :edit_post) }.to raise_error(Reviewable::InvalidAction)
    end

    it "triggers a notification on reject -> approve to update status" do
      reviewable = Fabricate(:reviewable_queued_post, status: Reviewable.statuses[:rejected])

      expect do reviewable.perform(moderator, :approve_post) end.to change {
        Jobs::NotifyReviewable.jobs.size
      }.by(1)

      job = Jobs::NotifyReviewable.jobs.last

      expect(job["args"].first["reviewable_id"]).to eq(reviewable.id)
      expect(job["args"].first["updated_reviewable_ids"]).to contain_exactly(reviewable.id)
    end
  end

  describe "#transition_to" do
    fab!(:moderator)
    fab!(:topic)
    let(:reviewable) { Fabricate(:reviewable_queued_post, topic:) }

    it "releases a manual claim on the topic when the reviewable is resolved" do
      SiteSetting.reviewable_claiming = "optional"
      Fabricate(:reviewable_claimed_topic, topic:, user: moderator)

      reviewable.transition_to(:approved, moderator)

      expect(ReviewableClaimedTopic.exists?(topic_id: topic.id)).to eq(false)
      expect(reviewable.history.unclaimed.size).to eq(1)
    end

    it "silently releases a manual claim when claiming is disabled so it cannot resurface when re-enabled" do
      SiteSetting.reviewable_claiming = "disabled"
      Fabricate(:reviewable_claimed_topic, topic:, user: moderator)

      reviewable.transition_to(:ignored, moderator)

      expect(ReviewableClaimedTopic.exists?(topic_id: topic.id)).to eq(false)
      expect(reviewable.history.unclaimed).to be_empty
    end

    it "leaves an automatic claim for the acting moderator to release" do
      claim = Fabricate(:reviewable_claimed_topic, topic:, user: moderator, automatic: true)

      reviewable.transition_to(:approved, moderator)

      expect(ReviewableClaimedTopic.exists?(claim.id)).to eq(true)
    end
  end

  describe "flag_stats" do
    fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
    fab!(:post)
    let(:reviewable) { PostActionCreator.spam(user, post).reviewable }

    it "increases flags_agreed when agreed" do
      expect(user.user_stat.flags_agreed).to eq(0)
      reviewable.perform(Discourse.system_user, :agree_and_keep)
      expect(user.user_stat.reload.flags_agreed).to eq(1)
    end

    it "increases flags_disagreed when disagreed" do
      expect(user.user_stat.flags_disagreed).to eq(0)
      reviewable.perform(Discourse.system_user, :disagree)
      expect(user.user_stat.reload.flags_disagreed).to eq(1)
    end

    it "increases flags_ignored when ignored" do
      expect(user.user_stat.flags_ignored).to eq(0)
      reviewable.perform(Discourse.system_user, :ignore_and_do_nothing)
      expect(user.user_stat.reload.flags_ignored).to eq(1)
    end

    it "doesn't increase stats when you flag yourself" do
      expect(user.user_stat.flags_agreed).to eq(0)
      user_post = Fabricate(:post, user: user)
      self_flag = PostActionCreator.spam(user, user_post).reviewable
      self_flag.perform(Discourse.system_user, :agree_and_keep)
      expect(user.user_stat.reload.flags_agreed).to eq(0)
    end

    it "counts a flag when the deleted post no longer identifies its author" do
      user_post = Fabricate(:post, user: user)
      flag = PostActionCreator.spam(user, user_post).reviewable
      user_post.trash!
      user_post.update_column(:user_id, nil)

      described_class.find(flag.id).perform(Discourse.system_user, :ignore_and_do_nothing)

      expect(user.user_stat.reload.flags_ignored).to eq(1)
    end
  end

  describe ".score_required_to_hide_post" do
    it "returns the default visibility when it is higher" do
      described_class.set_priorities(low: 40.0, high: 100.0)
      SiteSetting.hide_post_sensitivity = described_class.sensitivities[:high]
      expect(described_class.score_required_to_hide_post).to eq(40.0)
    end

    it "returns a default if we can't calculated any percentiles" do
      SiteSetting.hide_post_sensitivity = described_class.sensitivities[:low]
      expect(described_class.score_required_to_hide_post).to eq(12.5)
      SiteSetting.hide_post_sensitivity = described_class.sensitivities[:medium]
      expect(described_class.score_required_to_hide_post).to eq(8.33)
      SiteSetting.hide_post_sensitivity = described_class.sensitivities[:high]
      expect(described_class.score_required_to_hide_post).to eq(4.16)
    end

    it "returns a fraction of the high percentile" do
      described_class.set_priorities(high: 100.0)
      SiteSetting.hide_post_sensitivity = described_class.sensitivities[:disabled]
      expect(described_class.score_required_to_hide_post.to_f.truncate(2)).to eq(Float::MAX)
      SiteSetting.hide_post_sensitivity = described_class.sensitivities[:low]
      expect(described_class.score_required_to_hide_post.to_f.truncate(2)).to eq(100.0)
      SiteSetting.hide_post_sensitivity = described_class.sensitivities[:medium]
      expect(described_class.score_required_to_hide_post.to_f.truncate(2)).to eq(66.66)
      SiteSetting.hide_post_sensitivity = described_class.sensitivities[:high]
      expect(described_class.score_required_to_hide_post.to_f.truncate(2)).to eq(33.33)
    end
  end

  describe ".spam_score_to_silence_new_user" do
    it "returns a default value if we can't calculated any percentiles" do
      SiteSetting.silence_new_user_sensitivity = described_class.sensitivities[:low]
      expect(described_class.spam_score_to_silence_new_user).to eq(7.5)
      SiteSetting.silence_new_user_sensitivity = described_class.sensitivities[:medium]
      expect(described_class.spam_score_to_silence_new_user).to eq(4.99)
      SiteSetting.silence_new_user_sensitivity = described_class.sensitivities[:high]
      expect(described_class.spam_score_to_silence_new_user).to eq(2.49)
    end

    it "returns a fraction of the high percentile" do
      described_class.set_priorities(high: 100.0)
      SiteSetting.silence_new_user_sensitivity = described_class.sensitivities[:disabled]
      expect(described_class.spam_score_to_silence_new_user.to_f).to eq(Float::MAX)
      SiteSetting.silence_new_user_sensitivity = described_class.sensitivities[:low]
      expect(described_class.spam_score_to_silence_new_user.to_f).to eq(60.0)
      SiteSetting.silence_new_user_sensitivity = described_class.sensitivities[:medium]
      expect(described_class.spam_score_to_silence_new_user.to_f).to eq(39.99)
      SiteSetting.silence_new_user_sensitivity = described_class.sensitivities[:high]
      expect(described_class.spam_score_to_silence_new_user.to_f).to eq(19.99)
    end
  end

  describe ".score_to_auto_close_topic" do
    it "returns the default if we can't calculated any percentiles" do
      SiteSetting.auto_close_topic_sensitivity = described_class.sensitivities[:low]
      expect(described_class.score_to_auto_close_topic).to eq(31.25)
      SiteSetting.auto_close_topic_sensitivity = described_class.sensitivities[:medium]
      expect(described_class.score_to_auto_close_topic).to eq(20.83)
      SiteSetting.auto_close_topic_sensitivity = described_class.sensitivities[:high]
      expect(described_class.score_to_auto_close_topic).to eq(10.41)
    end

    it "returns a fraction of the high percentile" do
      described_class.set_priorities(high: 100.0)
      SiteSetting.auto_close_topic_sensitivity = described_class.sensitivities[:disabled]
      expect(described_class.score_to_auto_close_topic.to_f.truncate(2)).to eq(Float::MAX)
      SiteSetting.auto_close_topic_sensitivity = described_class.sensitivities[:low]
      expect(described_class.score_to_auto_close_topic.to_f.truncate(2)).to eq(250.0)
      SiteSetting.auto_close_topic_sensitivity = described_class.sensitivities[:medium]
      expect(described_class.score_to_auto_close_topic.to_f.truncate(2)).to eq(166.66)
      SiteSetting.auto_close_topic_sensitivity = described_class.sensitivities[:high]
      expect(described_class.score_to_auto_close_topic.to_f.truncate(2)).to eq(83.33)
    end
  end

  describe "#add_score" do
    fab!(:user1, :user)
    fab!(:user2, :user)
    fab!(:post)

    it "does not overwrite force_review=true when set by trusted sources" do
      reviewable =
        ReviewableFlaggedPost.needs_review!(
          target: post,
          topic: post.topic,
          created_by: Discourse.system_user,
          reviewable_by_moderator: true,
        )

      # Spam detection system flags with force_review: true
      reviewable.add_score(Discourse.system_user, PostActionType.types[:spam], force_review: true)
      expect(reviewable.reload.force_review).to eq(true)

      # Regular user adds another score without force_review
      reviewable.add_score(user1, PostActionType.types[:inappropriate])

      # force_review should remain true (set by spam detection)
      expect(reviewable.reload.force_review).to eq(true)
    end
  end

  describe "priorities" do
    it "returns 0 for unknown priorities" do
      expect(Reviewable.min_score_for_priority(:wat)).to eq(0.0)
    end

    it "returns 0 for all by default" do
      expect(Reviewable.min_score_for_priority(:low)).to eq(0.0)
      expect(Reviewable.min_score_for_priority(:medium)).to eq(0.0)
      expect(Reviewable.min_score_for_priority(:high)).to eq(0.0)
    end

    it "can be set manually with `set_priorities`" do
      Reviewable.set_priorities(medium: 12.5, high: 123.45)
      expect(Reviewable.min_score_for_priority(:low)).to eq(0.0)
      expect(Reviewable.min_score_for_priority(:medium)).to eq(12.5)
      expect(Reviewable.min_score_for_priority(:high)).to eq(123.45)
    end

    it "returns the default priority when none is supplied" do
      Reviewable.set_priorities(medium: 12.3, high: 45.6)
      expect(Reviewable.min_score_for_priority).to eq(0.0)
      SiteSetting.reviewable_default_visibility = "medium"
      expect(Reviewable.min_score_for_priority).to eq(12.3)
      SiteSetting.reviewable_default_visibility = "high"
      expect(Reviewable.min_score_for_priority).to eq(45.6)
    end
  end

  describe "custom filters" do
    around do |example|
      registered_filters = Reviewable.custom_filters.dup
      example.run
    ensure
      Reviewable.clear_custom_filters!
      Reviewable.custom_filters.concat(registered_filters)
    end

    it "correctly add a new filter" do
      custom_filter = [:assigned_to, Proc.new { |results, value| results }]
      Reviewable.add_custom_filter(custom_filter)

      expect(Reviewable.custom_filters).to include(custom_filter)
    end

    it "applies the custom filter" do
      admin = Fabricate(:admin)
      first_reviewable = Fabricate(:reviewable)
      second_reviewable = Fabricate(:reviewable)
      custom_filter = [:target_id, Proc.new { |results, value| results.where(target_id: value) }]
      Reviewable.add_custom_filter(custom_filter)

      results =
        Reviewable.list_for(admin, additional_filters: { target_id: first_reviewable.target_id })

      expect(results.size).to eq(1)
      expect(results.first).to eq first_reviewable
    end

    it "exposes a custom filter through the Type and Reason filters" do
      admin = Fabricate(:admin)
      type_reviewable = Fabricate(:reviewable)
      reason_reviewable = Fabricate(:reviewable)

      Reviewable.add_custom_filter(
        [:source, Proc.new { |results, value| results.where(id: value) }],
        type_filter: {
          id: "custom_source",
          value: type_reviewable.id,
        },
        reason_filters: -> do
          [{ id: "custom_source:reason", name: "Custom reason", value: reason_reviewable.id }]
        end,
      )

      expect(Reviewable.valid_type?("custom_source")).to eq(false)
      expect(Reviewable.valid_filter_type?("custom_source")).to eq(true)
      expect(Reviewable.custom_filter_type_options).to include(
        { id: "custom_source", value: type_reviewable.id, filter: :source },
      )
      expect(Reviewable.custom_reason_filter_options).to include(
        {
          id: "custom_source:reason",
          name: "Custom reason",
          value: reason_reviewable.id,
          filter: :source,
        },
      )
      expect(Reviewable.list_for(admin, type: "custom_source")).to contain_exactly(type_reviewable)
      expect(Reviewable.list_for(admin, score_type: "custom_source:reason")).to contain_exactly(
        reason_reviewable,
      )
    end

    it "composes multiple custom filters" do
      admin = Fabricate(:admin)
      first_reviewable = Fabricate(:reviewable)
      second_reviewable = Fabricate(:reviewable)

      Reviewable.add_custom_filter(
        [:first_id, Proc.new { |results, value| results.where(id: value) }],
      )
      Reviewable.add_custom_filter(
        [:second_id, Proc.new { |results, value| results.where(id: value) }],
      )

      results =
        Reviewable.list_for(
          admin,
          additional_filters: {
            first_id: first_reviewable.id,
            second_id: second_reviewable.id,
          },
        )

      expect(results).to be_empty
    end

    context "when listing for a moderator with a custom filter that joins tables with same named columns" do
      it "handles joins with matching column names without error" do
        first_reviewable = Fabricate(:reviewable)
        second_reviewable = Fabricate(:reviewable)
        custom_filter = [
          :troublemaker,
          Proc.new do |results, value|
            results
              .joins(<<~SQL)
          INNER JOIN posts p ON p.id = target_id
          INNER JOIN topics t ON t.id = p.topic_id
          INNER JOIN topic_custom_fields tcf ON tcf.topic_id = t.id
          INNER JOIN users u ON u.id = tcf.value::integer
                          SQL
              .where(target_type: Post.name)
              .where("tcf.name = ?", "troublemaker_user_id")
              .where("u.username = ?", value)
          end,
        ]

        Reviewable.add_custom_filter(custom_filter)
        mod = Fabricate(:moderator)
        results = Reviewable.list_for(mod, additional_filters: { troublemaker: "badguy" })
        expect { results.first }.not_to raise_error
      end
    end
  end

  describe ".by_status" do
    it "includes reviewables with deleted targets when passing the reviewed status" do
      reviewable = Fabricate(:reviewable_queued_post, status: Reviewable.statuses[:deleted])

      expect(Reviewable.by_status(Reviewable.all, :reviewed)).to contain_exactly(reviewable)
    end

    it "groups resolved reviewables by whether a problem was confirmed, whatever their type" do
      agreed_flag = Fabricate(:reviewable_flagged_post, status: Reviewable.statuses[:approved])
      disagreed_flag = Fabricate(:reviewable_flagged_post, status: Reviewable.statuses[:rejected])
      approved_post = Fabricate(:reviewable_queued_post, status: Reviewable.statuses[:approved])
      rejected_post = Fabricate(:reviewable_queued_post, status: Reviewable.statuses[:rejected])
      approved_user = Fabricate(:reviewable_user, status: Reviewable.statuses[:approved])
      rejected_user = Fabricate(:reviewable_user, status: Reviewable.statuses[:rejected])
      Fabricate(:reviewable_flagged_post, status: Reviewable.statuses[:ignored])

      expect(Reviewable.by_status(Reviewable.all, :problem_confirmed)).to contain_exactly(
        agreed_flag,
        rejected_post,
        rejected_user,
      )
      expect(Reviewable.by_status(Reviewable.all, :no_problem_found)).to contain_exactly(
        disagreed_flag,
        approved_post,
        approved_user,
      )
    end
  end

  describe "#actions_for" do
    fab!(:reviewable, :reviewable_queued_post)
    fab!(:user)

    it "gets the bundles and actions for a reviewable without consistent answers" do
      SiteSetting.review_queue_consistent_answers = false

      actions = reviewable.actions_for(user.guardian)
      expect(actions.bundles.map(&:id)).to eq(
        ["#{reviewable.id}-approve_post", "#{reviewable.id}-reject-post"],
      )
      expect(
        actions.bundles.find { |b| b.bundle_id == "approve_post" }.actions.map(&:action_name),
      ).to eq(["approve_post"])
      expect(
        actions.bundles.find { |b| b.bundle_id == "reject-post" }.actions.map(&:action_name),
      ).to eq(%w[reject_post revise_and_reject_post])
    end

    it "offers Deny post before Approve post with consistent answers" do
      SiteSetting.review_queue_consistent_answers = true

      actions = reviewable.actions_for(user.guardian)

      expect(actions.bundles.map(&:id)).to eq(
        ["#{reviewable.id}-reject-post", "#{reviewable.id}-approve_post"],
      )
      expect(actions.bundles.first.label).to eq("reviewables.actions.deny_post.title")
      expect(actions.bundles.last.actions.map(&:label)).to eq(
        ["reviewables.actions.approve_post.action_title"],
      )
    end

    describe "handling empty bundles" do
      class ReviewableTestRecord < Reviewable
        def build_actions(actions, guardian, args)
          actions.add(:approve_post) do |action|
            action.icon = "check"
            action.label = "reviewables.actions.approve_post.title"
          end
          actions.add_bundle("empty_bundle", icon: "xmark", label: "Empty Bundle")
        end
      end

      it "does not return empty bundles with no actions" do
        actions = ReviewableTestRecord.new.actions_for(user.guardian)
        expect(actions.bundles.map(&:id)).to eq(%w[approve_post])
        expect(actions.bundles.find { |b| b.id == "approve_post" }.actions.map(&:id)).to eq(
          ["approve_post"],
        )
      end
    end
  end

  describe "default actions" do
    let(:reviewable) { Reviewable.new }
    let(:actions) { Reviewable::Actions.new(reviewable, Guardian.new) }

    describe "#delete_user_actions" do
      it "adds a bundle with the delete_user action" do
        reviewable.delete_user_actions(actions)

        expect(actions.has?(:delete_user)).to be true
      end

      it "adds a bundle with the delete_user_block action" do
        reviewable.delete_user_actions(actions)

        expect(actions.has?(:delete_user_block)).to be true
      end
    end
  end

  describe ".unseen_reviewable_count" do
    fab!(:group)
    fab!(:category)
    fab!(:user)
    fab!(:admin_reviewable) { Fabricate(:reviewable, reviewable_by_moderator: false) }
    fab!(:mod_reviewable) { Fabricate(:reviewable, reviewable_by_moderator: true) }
    fab!(:category_moderation_group) { Fabricate(:category_moderation_group, category:, group:) }
    fab!(:group_reviewable) { Fabricate(:reviewable, reviewable_by_moderator: false, category:) }

    it "doesn't include reviewables that can't be seen by the user" do
      SiteSetting.enable_category_group_moderation = true
      expect(Reviewable.unseen_reviewable_count(user)).to eq(0)
      user.groups << group
      user.save!
      expect(Reviewable.unseen_reviewable_count(user)).to eq(1)
      user.update!(moderator: true)
      expect(Reviewable.unseen_reviewable_count(user)).to eq(2)
      user.update!(admin: true)
      expect(Reviewable.unseen_reviewable_count(user)).to eq(3)
    end

    it "returns count of unseen reviewables" do
      user.update!(admin: true)
      expect(Reviewable.unseen_reviewable_count(user)).to eq(3)
      user.update!(last_seen_reviewable_id: mod_reviewable.id)
      expect(Reviewable.unseen_reviewable_count(user)).to eq(1)
      user.update!(last_seen_reviewable_id: group_reviewable.id)
      expect(Reviewable.unseen_reviewable_count(user)).to eq(0)
    end

    it "doesn't include reviewables that are claimed by other users" do
      user.update!(admin: true)

      claimed_by_user = Fabricate(:reviewable, topic: Fabricate(:topic))
      Fabricate(:reviewable_claimed_topic, topic: claimed_by_user.topic, user: user)

      user2 = Fabricate(:user)
      claimed_by_user2 = Fabricate(:reviewable, topic: Fabricate(:topic))
      Fabricate(:reviewable_claimed_topic, topic: claimed_by_user2.topic, user: user2)

      unclaimed = Fabricate(:reviewable, topic: Fabricate(:topic))

      expect(Reviewable.unseen_reviewable_count(user)).to eq(5)
    end
  end
end
