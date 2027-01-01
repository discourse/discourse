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

  def grant(target, permission, cascade: false, to: user)
    AccessControlList::Apply.call(
      guardian: admin.guardian,
      params: {
        acl_target_type: "Category",
        acl_target_id: target.id,
        acl_entries: [{ type: :user, id: to.id, permission:, apply_to_children: cascade }],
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

    it "includes admins through the mandatory grant and excludes lesser grants" do
      grant(category, moderate)

      expect(capability(admin)).to eq(true)
      expect(capability(Fabricate(:moderator))).to eq(false)
      expect(capability(user.reload)).to eq(false)
    end
  end

  describe "category create capability" do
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

    it "does not need a separate posting permission" do
      category.set_permissions(everyone: :readonly)
      category.save!
      grant(category, manage)

      expect(capability(user.reload)).to eq(true)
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

  describe "current user managed categories" do
    def managed_ids(actor)
      CurrentUserSerializer.new(actor, scope: actor.guardian, root: nil).as_json[
        :managed_chat_category_ids
      ]
    end

    it "lists only the categories a non-staff user manages, including inherited ones" do
      child = Fabricate(:category, parent_category: category)
      grant(category, manage, cascade: true)
      grant(other_category, moderate)

      expect(managed_ids(user.reload)).to contain_exactly(category.id, child.id)
      expect(managed_ids(Fabricate(:user))).to be_nil
      expect(managed_ids(admin)).to be_nil
    end

    it "is absent when channels can't be created" do
      grant(category, manage)
      SiteSetting.enable_public_channels = false

      expect(managed_ids(user.reload)).to be_nil
    end
  end

  describe "restricted child creation response", type: :request do
    it "offers channel creation to the creator on the new category immediately" do
      grant(category, manage, cascade: true)
      sign_in(user)

      post "/categories/#{category.id}/create_restricted_child.json",
           params: {
             name: "Delegated space",
           }

      expect(response.status).to eq(201)
      expect(response.parsed_body.dig("category", "can_create_chat_channel")).to eq(true)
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

  describe "channel participation without a category group" do
    fab!(:private_group, :group)

    before do
      category.set_permissions(private_group => :full)
      category.save!
    end

    it "checks typing presence and its live audience against the channel and thread" do
      grant(category, manage)
      channel.update!(threading_enabled: true)
      thread = Fabricate(:chat_thread, channel:)
      name = "/chat-reply/#{channel.id}/thread/#{thread.id}"
      presence = PresenceChannel.new(name)
      client = MessageBus.client_for(user)

      expect(presence.can_view?(user_id: user.id)).to eq(true)
      event =
        MessageBus
          .track_publish("/presence#{name}") do
            presence.present(user_id: user.id, client_id: SecureRandom.hex)
          end
          .sole
      expect(client.allowed?(event)).to eq(true)

      private_group.add(user)
      AccessControlList.where(target: category, permission: manage).delete_all
      thread.original_message.trash!
      expect(user.guardian.can_join_chat_channel?(channel)).to eq(true)
      expect(PresenceChannel.new(name).can_enter?(user_id: user.id)).to eq(false)
      expect(client.allowed?(event)).to eq(false)
    end

    it "delivers restricted messages to a local manager and stops an open poll after revocation" do
      grant(category, manage, cascade: false)
      client = MessageBus.client_for(user)
      stream = Chat::Publisher.root_message_bus_channel(channel.id)
      client.subscribe(stream, MessageBus.last_id(stream))
      message = Fabricate(:chat_message, chat_channel: channel)
      published =
        MessageBus
          .track_publish(stream) { Chat::Publisher.publish_new!(channel, message, nil) }
          .first

      expect(Chat::ChannelFetcher.allowed_channels(user.guardian)).to include(channel)
      expect(client.allowed?(published)).to eq(true)
      expect(client.backlog.map(&:channel)).to include(stream)
      expect(MessageBus.client_for(Fabricate(:user)).allowed?(published)).to eq(false)

      grant(category, moderate)
      expect(user.guardian.can_join_chat_channel?(channel)).to eq(false)
      expect(client.allowed?(published)).to eq(false)
      expect(client.backlog.map(&:channel)).not_to include(stream)
    end

    it "rechecks inherited reach and chat eligibility on an existing subscription" do
      child = Fabricate(:private_category, group: private_group, parent_category: category)
      child_channel = Fabricate(:category_channel, chatable: child)
      grant(category, manage, cascade: true)
      client = MessageBus.client_for(user)
      stream = Chat::Publisher.root_message_bus_channel(child_channel.id)
      message = Fabricate(:chat_message, chat_channel: child_channel)
      published =
        MessageBus
          .track_publish(stream) { Chat::Publisher.publish_edit!(child_channel, message) }
          .first

      expect(client.allowed?(published)).to eq(true)
      SiteSetting.chat_allowed_groups = private_group.id
      expect(client.allowed?(published)).to eq(false)
      SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
      grant(child, moderate)
      expect(client.allowed?(published)).to eq(false)
    end

    it "rechecks moderation separately for a hidden thread after a manager becomes an ordinary participant" do
      grant(category, manage)
      channel.update!(threading_enabled: true)
      thread = Fabricate(:chat_thread, channel:)
      reply = Fabricate(:chat_message, chat_channel: channel, thread:)
      thread.original_message.trash!
      stream = Chat::Publisher.thread_message_bus_channel(channel.id, thread.id)
      client = MessageBus.client_for(user)
      event =
        MessageBus.track_publish(stream) { Chat::Publisher.publish_edit!(channel, reply) }.sole

      expect(client.allowed?(event)).to eq(true)
      private_group.add(user)
      AccessControlList.where(target: category, permission: manage).delete_all
      expect(user.guardian.can_join_chat_channel?(channel)).to eq(true)
      expect(client.allowed?(event)).to eq(false)
    end

    def send_message(actor, target = channel)
      if !target.membership_for(actor)
        Fabricate(:user_chat_channel_membership, chat_channel: target, user: actor)
      end
      Chat::CreateMessage.call(
        params: {
          chat_channel_id: target.id,
          message: "hello there",
        },
        guardian: actor.guardian,
      )
    end

    it "opens, lists and follows the channel of the managed category only" do
      other_category.set_permissions(private_group => :full)
      other_category.save!
      grant(category, manage)

      expect(Chat::ChannelFetcher.find_with_access_check(channel.id, guardian)).to eq(channel)
      expect {
        Chat::ChannelFetcher.find_with_access_check(other_channel.id, guardian)
      }.to raise_error(Discourse::InvalidAccess)
      expect(
        Chat::ChannelFetcher.secured_public_channels(guardian, following: false).map(&:id),
      ).to eq([channel.id])
    end

    it "lets a manager with no category group post, react and use threads and drafts" do
      grant(category, manage)

      expect(guardian.can_join_chat_channel?(channel)).to eq(true)
      expect(guardian.can_flag_in_chat_channel?(channel)).to eq(true)
      expect(send_message(user.reload).success?).to eq(true)

      message = Fabricate(:chat_message, chat_channel: channel)
      expect {
        Chat::MessageReactor.new(user, channel).react!(
          message_id: message.id,
          react_action: :add,
          emoji: "+1",
        )
      }.not_to raise_error
      expect(
        Chat::UpsertDraft.call(
          guardian:,
          params: {
            channel_id: channel.id,
            data: { message: "draft" }.to_json,
          },
        ),
      ).to be_a_success
    end

    it "applies to an inheriting child category" do
      child = Fabricate(:private_category, group: private_group, parent_category: category)
      child_channel = Fabricate(:category_channel, chatable: child)
      grant(category, manage, cascade: true)

      expect(send_message(user.reload, child_channel).success?).to eq(true)
    end

    it "gives other categories, the lower tier and revoked grants no right to speak" do
      other_category.set_permissions(private_group => :full)
      other_category.save!
      grant(category, manage)
      expect(send_message(user.reload, other_channel)).to fail_a_policy(:can_post_in_channel)

      grant(category, moderate)
      expect(send_message(user.reload)).to fail_a_policy(:can_post_in_channel)
      expect(Guardian.new(user).can_join_chat_channel?(channel)).to eq(false)
    end

    it "grants nothing when the feature is disabled" do
      grant(category, manage)
      SiteSetting.enable_category_moderation_acl = false

      expect(send_message(user.reload)).to fail_a_policy(:can_post_in_channel)
    end

    it "still requires global chat access" do
      grant(category, manage)
      SiteSetting.chat_allowed_groups = Fabricate(:group).id

      expect(guardian.can_join_chat_channel?(channel)).to eq(false)
    end

    it "keeps direct message isolation" do
      grant(category, manage, cascade: true)

      expect(guardian.can_join_chat_channel?(dm_channel)).to eq(false)
      expect(send_message(user.reload, dm_channel)).to be_a_failure
    end

    describe "closed and read-only channels" do
      before { grant(category, manage) }

      it "lets a manager use a closed channel like staff, but not a read-only one" do
        channel.update!(status: :closed)
        expect(send_message(user.reload).success?).to eq(true)
        expect(Guardian.new(Fabricate(:user)).can_create_channel_message?(channel)).to eq(false)

        channel.update!(status: :read_only)
        expect(guardian.can_create_channel_message?(channel)).to eq(false)
        expect(admin.guardian.can_create_channel_message?(channel)).to eq(false)
      end

      it "does not let a manager change channel status" do
        expect(guardian.can_change_channel_status?(channel, :closed)).to eq(false)
      end
    end

    describe "boundary-crossing actions" do
      before { grant(category, manage) }

      it "does not let a manager without a native right invite people" do
        expect(
          Chat::InviteUsersToChannel.call(
            guardian:,
            params: {
              channel_id: channel.id,
              user_ids: [Fabricate(:user).id],
            },
          ),
        ).to fail_a_policy(:can_join_channel)
        expect(guardian.can_natively_join_chat_channel?(channel)).to eq(false)
      end

      it "still lets a natively permitted member invite people" do
        private_group.add(user)

        expect(guardian.can_natively_join_chat_channel?(channel)).to eq(true)
      end

      it "keeps member removal and pins to their own rules" do
        expect(guardian.can_remove_members?(channel)).to eq(false)
        expect(guardian.can_manage_chat_channel_pins?(channel)).to eq(false)
      end
    end
  end

  describe "moderation sources on a private category", type: :request do
    fab!(:members, :group)
    fab!(:legacy_moderator, :user)
    fab!(:acl_moderator, :user)
    fab!(:moderator_group, :group)

    before do
      SiteSetting.enable_category_group_moderation = true
      members.add(legacy_moderator)
      members.add(acl_moderator)
      moderator_group.add(legacy_moderator)
      Fabricate(:category_moderation_group, category:, group: moderator_group)
      category.set_permissions(members => :readonly)
      category.save!
      grant(category, moderate, to: acl_moderator)
    end

    def channel_status(actor)
      sign_in(actor)
      get "/chat/api/channels/#{channel.id}.json"
      response.status
    end

    it "lets legacy and ACL moderators moderate but only join once the category allows replies" do
      actors = [legacy_moderator, acl_moderator]

      actors.each do |actor|
        expect(actor.reload.guardian.can_moderate_chat?(category)).to eq(true)
        expect(actor.guardian.can_preview_chat_channel?(channel)).to eq(true)
        expect(actor.guardian.can_join_chat_channel?(channel)).to eq(false)
        expect(channel_status(actor)).to eq(403)
      end

      category.set_permissions(members => :create_post)
      category.save!

      actors.each do |actor|
        expect(actor.reload.guardian.can_moderate_chat?(category)).to eq(true)
        expect(actor.guardian.can_join_chat_channel?(channel)).to eq(true)
        expect(channel_status(actor)).to eq(200)
      end
    end
  end

  describe "Site payload" do
    def site_category_flag(actor, target = category)
      Site
        .new(actor.guardian)
        .categories
        .find { |c| c[:id] == target.id }
        &.dig(:can_create_chat_channel)
    end

    it "is per viewer and never leaks through the shared cache" do
      grant(category, manage)

      expect(site_category_flag(user.reload)).to eq(true)
      expect(site_category_flag(Fabricate(:user))).to be_nil
      expect(site_category_flag(user, other_category)).to be_nil
      expect(site_category_flag(user)).to eq(true)
    end

    it "is absent for the lower tier and staff" do
      grant(category, moderate)

      expect(site_category_flag(user.reload)).to be_nil
      expect(site_category_flag(admin)).to be_nil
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

    it "lets a manager without any access group create in a restricted category" do
      category.set_permissions(Fabricate(:group) => :full)
      category.save!
      grant(category, manage)

      expect(result).to run_successfully
      expect(result.channel.chatable).to eq(category)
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
