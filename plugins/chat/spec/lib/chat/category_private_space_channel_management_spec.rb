# frozen_string_literal: true

RSpec.describe Chat::Channel do
  fab!(:user)
  fab!(:admin)
  fab!(:category)
  fab!(:other_category, :category)
  fab!(:channel) { Fabricate(:category_channel, chatable: category) }
  fab!(:other_channel) { Fabricate(:category_channel, chatable: other_category) }
  fab!(:dm_channel, :direct_message_channel)

  let(:manage) { Category::ACL_PERMISSIONS.manage_private_spaces }
  let(:moderate) { Category::ACL_PERMISSIONS.moderate }
  let(:guardian) { Guardian.new(user.reload) }

  before do
    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
    SiteSetting.enable_public_channels = true
    SiteSetting.enable_category_moderation_acl = true
    SiteSetting.max_category_nesting = 3
  end

  def grant(target, permission, cascade: false)
    AccessControlList::Apply.call(
      guardian: admin.guardian,
      params: {
        acl_target_type: "Category",
        acl_target_id: target.id,
        acl_entries: [{ type: :user, id: user.id, permission:, apply_to_children: cascade }],
        source: "core",
        initial_owner_user_id: Discourse::SYSTEM_USER_ID,
      },
    )
  end

  describe "serializer capability" do
    def capability(actor, target = channel)
      Chat::ChannelSerializer
        .new(target, scope: actor.guardian, root: nil)
        .as_json
        .dig(:meta, :can_manage_category_channel)
    end

    it "is true only for a scoped manager of that category" do
      grant(category, manage)

      expect(capability(user.reload)).to eq(true)
      expect(capability(user, other_channel)).to eq(false)
      expect(capability(user, dm_channel)).to eq(false)
      expect(capability(Fabricate(:user))).to eq(false)
    end

    it "is not implied by staff status or lesser grants" do
      grant(category, moderate)

      expect(capability(user.reload)).to eq(false)
      expect(capability(admin)).to eq(false)
    end
  end

  describe "category page create capability" do
    def capability(actor, target = category)
      BasicCategorySerializer
        .new(target, scope: actor.guardian, root: nil)
        .as_json
        .key?(:can_create_chat_channel)
    end

    it "is offered to a scoped manager of that category only" do
      grant(category, manage)

      expect(capability(user.reload)).to eq(true)
      expect(capability(user, other_category)).to eq(false)
      expect(capability(Fabricate(:user))).to eq(false)
    end

    it "is not offered for the lower tier or to staff" do
      grant(category, moderate)

      expect(capability(user.reload)).to eq(false)
      expect(capability(admin)).to eq(false)
    end

    it "follows the posting gate" do
      category.set_permissions(everyone: :readonly)
      category.save!
      grant(category, manage)

      expect(capability(user.reload)).to eq(false)
    end

    it "follows chat and public channel availability" do
      grant(category, manage)

      SiteSetting.enable_public_channels = false
      expect(capability(user.reload)).to eq(false)

      SiteSetting.enable_public_channels = true
      SiteSetting.chat_allowed_groups = Fabricate(:group).id
      expect(capability(user.reload)).to eq(false)

      SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
      SiteSetting.chat_enabled = false
      expect(capability(user.reload)).to eq(false)
    end
  end

  describe "guardian" do
    it "allows a scoped manager on channels of that category only" do
      grant(category, manage)

      expect(guardian.can_create_chat_channel?(category)).to eq(true)
      expect(guardian.can_edit_chat_channel?(channel)).to eq(true)
      expect(guardian.can_delete_chat_channel?(channel)).to eq(true)

      expect(guardian.can_create_chat_channel?(other_category)).to eq(false)
      expect(guardian.can_edit_chat_channel?(other_channel)).to eq(false)
      expect(guardian.can_delete_chat_channel?(other_channel)).to eq(false)
    end

    it "allows an inheriting child category" do
      child = Fabricate(:category, parent_category: category)
      child_channel = Fabricate(:category_channel, chatable: child)
      grant(category, manage, cascade: true)

      expect(guardian.can_edit_chat_channel?(child_channel)).to eq(true)
      expect(guardian.can_delete_chat_channel?(child_channel)).to eq(true)
    end

    it "does not treat the lower tier as management" do
      grant(category, moderate, cascade: true)

      expect(guardian.can_create_chat_channel?(category)).to eq(false)
      expect(guardian.can_edit_chat_channel?(channel)).to eq(false)
      expect(guardian.can_delete_chat_channel?(channel)).to eq(false)
    end

    it "grants nothing when the feature is disabled" do
      grant(category, manage)
      SiteSetting.enable_category_moderation_acl = false

      expect(guardian.can_edit_chat_channel?(channel)).to eq(false)
      expect(guardian.can_delete_chat_channel?(channel)).to eq(false)
    end

    it "never applies to direct message channels" do
      grant(category, manage, cascade: true)

      expect(guardian.can_edit_chat_channel?(dm_channel)).to eq(false)
      expect(guardian.can_delete_chat_channel?(dm_channel)).to eq(false)
    end

    it "keeps existing staff authority" do
      expect(admin.guardian.can_create_chat_channel?).to eq(true)
      expect(admin.guardian.can_create_chat_channel?(category)).to eq(true)
      expect(admin.guardian.can_edit_chat_channel?(channel)).to eq(true)
      expect(admin.guardian.can_delete_chat_channel?(channel)).to eq(true)
      expect(guardian.can_create_chat_channel?).to eq(false)
    end
  end

  describe Chat::CreateCategoryChannel do
    subject(:result) { described_class.call(params:, guardian:) }

    let(:params) { { category_id: category.id, name: "delegated" } }

    it "lets a scoped manager create a channel and join as the creator" do
      grant(category, manage)

      expect(result).to run_successfully
      expect(result.membership.user).to eq(user)
    end

    it "fails for the wrong scope the same way whether or not the category exists" do
      grant(other_category, manage)

      expect(result).to fail_a_policy(:can_create_channel)
      expect(
        described_class.call(params: { category_id: 0, name: "x" }, guardian:),
      ).to fail_a_policy(:can_create_channel)
    end

    it "fails for the lower tier" do
      grant(category, moderate)

      expect(result).to fail_a_policy(:can_create_channel)
    end

    it "keeps the posting gate and gives a read-only manager no channel or membership" do
      category.set_permissions(everyone: :readonly)
      category.save!
      grant(category, manage)

      expect { expect(result).to fail_a_policy(:can_create_channel_in_category) }.not_to change {
        [Chat::Channel.count, Chat::UserChatChannelMembership.count]
      }
    end

    it "keeps auto-join with staff" do
      grant(category, manage)
      params[:auto_join_users] = true

      expect(result).to fail_a_policy(:delegated_create_is_ordinary)
    end

    it "keeps threading with staff" do
      grant(category, manage)
      params[:threading_enabled] = true

      expect(result).to fail_a_policy(:delegated_create_is_ordinary)
    end

    it "still lets staff set auto-join" do
      expect(
        described_class.call(params: params.merge(auto_join_users: true), guardian: admin.guardian),
      ).to run_successfully
    end
  end

  describe Chat::UpdateChannel do
    subject(:result) { described_class.call(params:, guardian:) }

    let(:params) { { channel_id: channel.id, name: "renamed", description: "new description" } }

    it "lets a scoped manager edit ordinary metadata without site-wide effects" do
      grant(category, manage)
      channel.update!(auto_join_users: true)
      Chat::AutoJoinChannels.expects(:call).never
      SiteSetting.expects(:chat_threads_enabled=).never

      expect(result).to run_successfully
      expect(channel.reload).to have_attributes(name: "renamed", description: "new description")
    end

    it "preserves existing staff-managed settings on a metadata-only edit" do
      grant(category, manage)
      channel.update!(
        auto_join_users: true,
        threading_enabled: true,
        allow_channel_wide_mentions: false,
      )
      Chat::AutoJoinChannels.expects(:call).never

      expect(result).to run_successfully
      expect(channel.reload).to have_attributes(
        name: "renamed",
        auto_join_users: true,
        threading_enabled: true,
        allow_channel_wide_mentions: false,
      )
    end

    it "rejects delegated changes to bulk or site-wide settings" do
      grant(category, manage)

      %i[auto_join_users threading_enabled].each do |setting|
        expect(
          described_class.call(params: params.merge(setting => true), guardian:),
        ).to fail_a_policy(:delegated_edit_is_ordinary)
      end
      expect(
        described_class.call(params: params.merge(allow_channel_wide_mentions: false), guardian:),
      ).to fail_a_policy(:delegated_edit_is_ordinary)
    end

    it "fails for the wrong scope and the lower tier" do
      grant(other_category, manage)
      grant(category, moderate)

      expect(result).to fail_a_policy(:check_channel_permission)
    end

    it "does not let a manager edit a direct message channel" do
      grant(category, manage, cascade: true)

      expect(
        described_class.call(params: { channel_id: dm_channel.id, name: "x" }, guardian:),
      ).to fail_a_policy(:check_channel_permission)
    end

    it "keeps staff able to change settings" do
      expect(
        described_class.call(
          params: params.merge(threading_enabled: true),
          guardian: admin.guardian,
        ),
      ).to run_successfully
    end
  end

  describe Chat::TrashChannel do
    subject(:result) { described_class.call(params: { channel_id: channel.id }, guardian:) }

    it "lets a scoped manager trash a channel in scope" do
      grant(category, manage)

      expect(result).to run_successfully
      expect(channel.reload).to be_trashed
    end

    it "fails for the wrong scope or lower tier" do
      grant(other_category, manage)
      grant(category, moderate)

      expect(result).to fail_a_policy(:invalid_access)
    end

    it "requires the existing preview check" do
      grant(category, manage)
      Guardian.any_instance.stubs(:can_preview_chat_channel?).returns(false)

      expect(result).to fail_a_policy(:invalid_access)
    end

    it "keeps staff able to trash" do
      expect(
        described_class.call(params: { channel_id: channel.id }, guardian: admin.guardian),
      ).to run_successfully
    end
  end
end
