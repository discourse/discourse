# frozen_string_literal: true

RSpec.describe Jobs::NotifyReviewable do
  describe "#execute" do
    fab!(:admin) { Fabricate(:admin, moderator: true) }
    fab!(:moderator)
    fab!(:group_user)
    fab!(:group) { group_user.group }
    fab!(:user) { group_user.user }

    it "publishes status updates for handled reviewables as integers" do
      reviewable = Fabricate(:reviewable, reviewable_by_moderator: false)
      reviewable.update!(status: Reviewable.statuses[:approved])

      messages =
        MessageBus.track_publish("/reviewable_counts/#{admin.id}") do
          described_class.new.execute(
            reviewable_id: reviewable.id,
            performing_username: admin.username,
            updated_reviewable_ids: [reviewable.id],
          )
        end

      expect(messages.first.data[:updates]).to eq(
        reviewable.id => {
          last_performing_username: admin.username,
          status: Reviewable.statuses[:approved],
        },
      )
    end

    it "notifies users of new reviewable content for the user menu" do
      SiteSetting.navigation_menu = "sidebar"
      SiteSetting.enable_category_group_moderation = true

      GroupUser.create!(group_id: group.id, user_id: moderator.id)

      # Content for admins only
      admin_reviewable = Fabricate(:reviewable, reviewable_by_moderator: false)
      admin.update!(last_seen_reviewable_id: admin_reviewable.id)

      messages =
        MessageBus.track_publish { described_class.new.execute(reviewable_id: admin_reviewable.id) }

      expect(messages.size).to eq(1)

      admin_message = messages.first

      expect(admin_message.channel).to eq("/reviewable_counts/#{admin.id}")
      expect(admin_message.user_ids).to eq([admin.id])
      expect(admin_message.data[:reviewable_count]).to eq(1)
      expect(admin_message.data[:unseen_reviewable_count]).to eq(0)

      # Content for moderators
      moderator_reviewable = Fabricate(:reviewable, reviewable_by_moderator: true)

      messages =
        MessageBus.track_publish do
          described_class.new.execute(reviewable_id: moderator_reviewable.id)
        end
      expect(messages.size).to eq(2)

      admin_message = messages.find { |m| m.user_ids == [admin.id] }

      expect(admin_message.channel).to eq("/reviewable_counts/#{admin.id}")
      expect(admin_message.data[:reviewable_count]).to eq(2)
      expect(admin_message.data[:unseen_reviewable_count]).to eq(1)

      moderator_message = messages.find { |m| m.user_ids == [moderator.id] }

      expect(moderator_message.channel).to eq("/reviewable_counts/#{moderator.id}")
      expect(moderator_message.data[:reviewable_count]).to eq(1)
      expect(moderator_message.data[:unseen_reviewable_count]).to eq(1)

      moderator.update!(last_seen_reviewable_id: moderator_reviewable.id)

      # Content for a group
      category = Fabricate(:category)
      Fabricate(:category_moderation_group, category:, group:)
      group_reviewable = Fabricate(:reviewable, reviewable_by_moderator: true, category:)

      messages =
        MessageBus.track_publish { described_class.new.execute(reviewable_id: group_reviewable.id) }

      expect(messages.size).to eq(3)

      admin_message = messages.find { |m| m.user_ids == [admin.id] }

      expect(admin_message.channel).to eq("/reviewable_counts/#{admin.id}")
      expect(admin_message.data[:reviewable_count]).to eq(3)
      expect(admin_message.data[:unseen_reviewable_count]).to eq(2)

      moderator_message = messages.find { |m| m.user_ids == [moderator.id] }

      expect(moderator_message.channel).to eq("/reviewable_counts/#{moderator.id}")
      expect(moderator_message.data[:reviewable_count]).to eq(2)
      expect(moderator_message.data[:unseen_reviewable_count]).to eq(1)

      group_user_message = messages.find { |m| m.user_ids == [user.id] }

      expect(group_user_message.channel).to eq("/reviewable_counts/#{user.id}")
      expect(group_user_message.data[:reviewable_count]).to eq(1)
      expect(group_user_message.data[:unseen_reviewable_count]).to eq(1)
    end

    it "does not notify a group when disabled" do
      SiteSetting.enable_category_group_moderation = false

      GroupUser.create!(group_id: group.id, user_id: moderator.id)
      category = Fabricate(:category)
      Fabricate(:category_moderation_group, category:, group:)
      reviewable = Fabricate(:reviewable, reviewable_by_moderator: true, category:)

      messages =
        MessageBus.track_publish("/reviewable_counts") do
          described_class.new.execute(reviewable_id: reviewable.id)
        end

      group_user_message = messages.find { |m| m.user_ids.include?(user.id) }

      expect(group_user_message).to be_blank
    end

    describe "category ACL moderators" do
      fab!(:parent_category, :category)
      fab!(:child_category) { Fabricate(:category, parent_category:) }
      fab!(:acl_user, :user)
      fab!(:acl_group_user, :user)
      fab!(:acl_group) { Fabricate(:group).tap { |g| g.add(acl_group_user) } }
      fab!(:unrelated_user, :user)

      before { SiteSetting.enable_category_moderation_acl = true }

      def grant(category, subject, permission: "moderate", apply_to_children: nil)
        AccessControlList.bulk_insert_flattened_acl!(
          [AccessControlList.flat_acl_for(subject, permission, apply_to_children:)],
          category,
          "core",
        )
      end

      def recipients(reviewable)
        messages =
          MessageBus.track_publish { described_class.new.execute(reviewable_id: reviewable.id) }
        messages.flat_map(&:user_ids)
      end

      fab!(:reviewable) do
        Fabricate(:reviewable, reviewable_by_moderator: true, category: child_category)
      end

      it "notifies a directly granted user with counts only" do
        grant(child_category, acl_user)

        messages =
          MessageBus.track_publish("/reviewable_counts/#{acl_user.id}") do
            described_class.new.execute(reviewable_id: reviewable.id)
          end

        expect(messages.size).to eq(1)
        expect(messages.first.data).to include(:reviewable_count, :unseen_reviewable_count)
        expect(messages.first.data).not_to have_key(:updates)
      end

      it "notifies members of a group granted on an ancestor that applies to children" do
        grant(parent_category, acl_group, apply_to_children: true)

        expect(recipients(reviewable)).to include(acl_group_user.id)
      end

      it "does not notify for an ancestor grant that does not cascade" do
        grant(parent_category, acl_group, apply_to_children: false)

        expect(recipients(reviewable)).not_to include(acl_group_user.id)
      end

      it "does not notify when the item is not visible to the user" do
        reviewable.update!(reviewable_by_moderator: false, category: Fabricate(:category))
        grant(child_category, acl_user)

        expect(recipients(reviewable)).not_to include(acl_user.id)
      end

      it "does not notify unrelated users" do
        grant(child_category, acl_user)

        expect(recipients(reviewable)).not_to include(unrelated_user.id)
      end

      it "does not notify when the ACL setting is disabled" do
        grant(child_category, acl_user)
        SiteSetting.enable_category_moderation_acl = false

        expect(recipients(reviewable)).not_to include(acl_user.id)
      end

      it "does not notify for a grant on a child when the item is in the parent" do
        grant(child_category, acl_user)
        parent_reviewable =
          Fabricate(:reviewable, reviewable_by_moderator: true, category: parent_category)

        expect(recipients(parent_reviewable)).not_to include(acl_user.id)
      end

      it "does not notify a user whose grant cannot reach the category" do
        parent_group = Fabricate(:group)
        restricted_parent = Fabricate(:private_category, group: parent_group)
        restricted_child =
          Fabricate(:private_category, group: parent_group, parent_category: restricted_parent)
        item = Fabricate(:reviewable, reviewable_by_moderator: true, category: restricted_child)
        grant(restricted_child, acl_user)

        expect(recipients(item)).not_to include(acl_user.id)
      end

      it "reads the grants once and each candidate's ACL reach once" do
        grant(child_category, acl_user)
        grant(parent_category, acl_group, apply_to_children: true)
        job = described_class.new
        allow(job).to receive(:notify_user)

        queries = track_sql_queries { job.execute(reviewable_id: reviewable.id) }

        expect(queries.grep(/"access_control_lists"."allowed_user_ids"/).size).to eq(1)
        expect(queries.grep(/"checked_target_id"/).size).to eq(2)
        expect(job).to have_received(:notify_user).with(acl_user, nil)
        expect(job).to have_received(:notify_user).with(acl_group_user, nil)
      end

      it "does not notify twice a user who is already contacted" do
        moderator = Fabricate(:moderator)
        grant(child_category, moderator)

        expect(recipients(reviewable).count(moderator.id)).to eq(1)
      end
    end
  end
end
