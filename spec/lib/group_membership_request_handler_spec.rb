# frozen_string_literal: true

describe GroupMembershipRequestHandler do
  fab!(:user)
  fab!(:owner, :user)
  fab!(:group)

  before do
    group.add_owner(owner)
    group.update!(allow_membership_requests: true)
    GroupMembershipRequester.request(user.guardian, group, "I write the docs")
  end

  describe ".handle" do
    it "adds the requester, clears the request, and replies in the request message" do
      expect { described_class.handle(owner.guardian, group, user, accept: true) }.to change {
        GroupRequest.count
      }.by(-1)

      expect(group.reload.users).to include(user)
      expect(
        GroupHistory.exists?(
          group:,
          action: GroupHistory.actions[:add_user_to_group],
          target_user: user,
        ),
      ).to eq(true)
      request_topic = Topic.private_messages.last
      expect(request_topic.posts.last.raw).to eq(
        I18n.t("groups.request_accepted_pm.body", group_name: group.name).strip,
      )
    end

    it "replies to a legacy request from an owner who was not invited to the message" do
      request_topic = Topic.private_messages.last
      request_topic.custom_fields.delete("requested_group_id")
      request_topic.save_custom_fields
      other_owner = Fabricate(:user)
      group.add_owner(other_owner)

      result =
        described_class.handle(
          other_owner.guardian,
          group,
          user,
          accept: true,
          require_request: true,
        )

      expect(result).to include(accepted: true, notified: true)
      expect(request_topic.posts.last.raw).to eq(
        I18n.t("groups.request_accepted_pm.body", group_name: group.name).strip,
      )
      expect(request_topic.allowed_users).not_to include(other_owner, Discourse.system_user)
    end

    it "acknowledges an approval without adding a staff reviewer to the request message" do
      request_topic = Topic.private_messages.last
      admin = Fabricate(:admin)

      expect(
        described_class.handle(admin.guardian, group, user, accept: true, require_request: true),
      ).to include(accepted: true, notified: true)
      expect(request_topic.allowed_users.reload).not_to include(admin)
    end

    it "approves a marked request without notifying a message with an expanded audience" do
      request_topic = Topic.private_messages.last
      request_topic.allowed_users << Fabricate(:user)
      other_owner = Fabricate(:user)
      group.add_owner(other_owner)

      expect do
        expect(
          described_class.handle(
            other_owner.guardian,
            group,
            user,
            accept: true,
            require_request: true,
          ),
        ).to include(accepted: true, notified: false)
      end.not_to change { request_topic.posts.count }
      expect(group.users).to include(user)
    end

    it "clears a pending request once the user is already a member" do
      request_topic = Topic.private_messages.last
      group.add(user)
      result = nil

      expect do
        result =
          described_class.handle(owner.guardian, group, user, accept: true, require_request: true)
      end.to not_change { request_topic.posts.count }.and not_change { GroupHistory.count }

      expect(result).to include(accepted: true, notified: false)
      expect(GroupRequest).not_to exist(group:, user:)
    end

    it "clears the request without adding the user when denied" do
      expect { described_class.handle(owner.guardian, group, user, accept: false) }.to change {
        GroupRequest.count
      }.by(-1)

      expect(group.reload.users).not_to include(user)
    end

    it "refuses a user who cannot edit the group" do
      expect {
        described_class.handle(Fabricate(:user).guardian, group, user, accept: true)
      }.to raise_error(Discourse::InvalidAccess)
    end

    it "still accepts the request when the original message is gone" do
      Topic.private_messages.last.destroy!

      expect { described_class.handle(owner.guardian, group, user, accept: true) }.to change {
        GroupRequest.count
      }.by(-1)
      expect(group.reload.users).to include(user)
    end
  end
end
