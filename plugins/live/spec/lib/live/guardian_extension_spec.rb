# frozen_string_literal: true

require "rails_helper"

RSpec.describe Live::GuardianExtension do
  fab!(:staff, :admin)
  fab!(:creator) { Fabricate(:user, trust_level: TrustLevel[2]) }
  fab!(:room_moderator) { Fabricate(:user, trust_level: TrustLevel[2]) }
  fab!(:room_speaker) { Fabricate(:user, trust_level: TrustLevel[2]) }
  fab!(:member) { Fabricate(:user, trust_level: TrustLevel[2]) }

  # In live_create_room_allowed_groups but with no tie to the private room:
  # the room-creation permission must not leak into other people's rooms.
  fab!(:outsider) { Fabricate(:user, trust_level: TrustLevel[2]) }

  fab!(:low_trust_user) { Fabricate(:user, trust_level: TrustLevel[0]) }
  fab!(:public_room) { Fabricate(:live_room, creator: staff, public: true) }
  fab!(:private_room) { Fabricate(:live_room, creator: creator, public: false) }

  fab!(:moderator_membership) do
    private_room.room_memberships.create!(
      user: room_moderator,
      role: Live::RoomMembership::ROLE_MODERATOR,
    )
  end

  fab!(:speaker_membership) do
    private_room.room_memberships.create!(
      user: room_speaker,
      role: Live::RoomMembership::ROLE_SPEAKER,
    )
  end

  fab!(:participant_membership) do
    private_room.room_memberships.create!(
      user: member,
      role: Live::RoomMembership::ROLE_PARTICIPANT,
    )
  end

  let(:anonymous_guardian) { Guardian.new(nil) }

  before do
    SiteSetting.live_enabled = true
    SiteSetting.live_allowed_groups =
      "#{Group::AUTO_GROUPS[:anonymous_users]}|#{Group::AUTO_GROUPS[:logged_in_users]}"
    SiteSetting.live_create_room_allowed_groups = "#{Group::AUTO_GROUPS[:trust_level_2]}"
  end

  describe "#live_public_access?" do
    it "is true when anonymous visitors are admitted on a public site" do
      expect(anonymous_guardian.live_public_access?).to eq(true)
    end

    it "is false on login-required sites even when anonymous visitors are admitted" do
      SiteSetting.login_required = true

      expect(anonymous_guardian.live_public_access?).to eq(false)
    end

    it "is true when access is open to the anonymous_users pseudogroup" do
      SiteSetting.live_allowed_groups = "#{Group::AUTO_GROUPS[:anonymous_users]}"

      expect(anonymous_guardian.live_public_access?).to eq(true)
    end

    it "is false when access is limited to logged-in users" do
      SiteSetting.live_allowed_groups = "#{Group::AUTO_GROUPS[:logged_in_users]}"

      expect(anonymous_guardian.live_public_access?).to eq(false)
    end
  end

  describe "#can_create_live_room?" do
    it "is true for users in the create-room groups" do
      expect(outsider.guardian.can_create_live_room?).to eq(true)
    end

    it "is false for users outside the create-room groups" do
      expect(low_trust_user.guardian.can_create_live_room?).to eq(false)
    end

    it "is false for anonymous visitors" do
      expect(anonymous_guardian.can_create_live_room?).to eq(false)
    end

    it "is false for users outside the live allowed groups" do
      SiteSetting.live_allowed_groups = "#{Group::AUTO_GROUPS[:staff]}"

      expect(outsider.guardian.can_create_live_room?).to eq(false)
    end
  end

  describe "#can_send_live_file?" do
    before { SiteSetting.live_file_transfer_allowed_groups = Group::AUTO_GROUPS[:trust_level_2] }

    it "requires sender membership, without an administrator bypass" do
      expect(member.guardian.can_send_live_file?).to eq(true)
      expect(low_trust_user.guardian.can_send_live_file?).to eq(false)
      SiteSetting.live_file_transfer_allowed_groups = Fabricate(:group).id
      expect(staff.guardian.can_send_live_file?).to eq(false)
    end

    it "requires authentication and live access" do
      expect(anonymous_guardian.can_send_live_file?).to eq(false)
      SiteSetting.live_allowed_groups = Group::AUTO_GROUPS[:staff]
      expect(member.guardian.can_send_live_file?).to eq(false)
      SiteSetting.live_allowed_groups = Group::AUTO_GROUPS[:logged_in_users]
      SiteSetting.live_enabled = false
      expect(member.guardian.can_send_live_file?).to eq(false)
    end

    it "disables sending when no groups are configured" do
      SiteSetting.live_file_transfer_allowed_groups = ""
      expect(member.guardian.can_send_live_file?).to eq(false)
      expect(staff.guardian.can_send_live_file?).to eq(false)
    end

    it "follows custom group membership" do
      group = Fabricate(:group)
      SiteSetting.live_file_transfer_allowed_groups = group.id
      group.add(member)
      expect(User.find(member.id).guardian.can_send_live_file?).to eq(true)
      group.remove(member)
      expect(User.find(member.id).guardian.can_send_live_file?).to eq(false)
    end
  end

  describe "#can_ring_live_user?" do
    it "is false for a silenced user ringing a non-staff user, but not staff" do
      member.update!(silenced_till: 1.year.from_now)

      expect(member.guardian.can_ring_live_user?(outsider)).to eq(false)
      expect(member.guardian.can_ring_live_user?(staff)).to eq(true)
    end

    it "is false when the target's preferences screen out the caller" do
      MutedUser.create!(user_id: member.id, muted_user_id: outsider.id)
      member.user_option.update!(allow_private_messages: false)

      expect(outsider.guardian.can_ring_live_user?(member)).to eq(false)
      expect(outsider.guardian.can_ring_live_user?(creator)).to eq(true)
    end
  end

  describe "#can_start_live_call?" do
    it "is true for staff by default" do
      expect(staff.guardian.can_start_live_call?).to eq(true)
    end

    it "is false for non-staff users by default" do
      expect(member.guardian.can_start_live_call?).to eq(false)
    end

    it "is false for anonymous visitors" do
      expect(anonymous_guardian.can_start_live_call?).to eq(false)
    end
  end

  describe "#can_record_live_locally?" do
    it "is true for logged-in users by default" do
      expect(low_trust_user.guardian.can_record_live_locally?).to eq(true)
      expect(member.guardian.can_record_live_locally?).to eq(true)
    end

    it "is false for anonymous visitors" do
      expect(anonymous_guardian.can_record_live_locally?).to eq(false)
    end

    it "restricts recording to configured groups" do
      SiteSetting.live_local_recording_allowed_groups = "#{Group::AUTO_GROUPS[:trust_level_2]}"

      expect(member.guardian.can_record_live_locally?).to eq(true)
      expect(low_trust_user.guardian.can_record_live_locally?).to eq(false)
    end

    it "is false when no group is allowed" do
      SiteSetting.live_local_recording_allowed_groups = ""

      expect(member.guardian.can_record_live_locally?).to eq(false)
    end
  end

  describe "#can_invite_live_agents?" do
    it "is true for admins by default" do
      expect(staff.guardian.can_invite_live_agents?).to eq(true)
    end

    it "is false for users outside the invite groups" do
      expect(outsider.guardian.can_invite_live_agents?).to eq(false)
    end

    it "is true for users in the invite groups" do
      SiteSetting.live_livekit_agent_invite_allowed_groups =
        "#{Group::AUTO_GROUPS[:admins]}|#{Group::AUTO_GROUPS[:trust_level_2]}"

      expect(outsider.guardian.can_invite_live_agents?).to eq(true)
    end

    it "is false for anonymous visitors" do
      expect(anonymous_guardian.can_invite_live_agents?).to eq(false)
    end

    it "is false for users outside the live allowed groups" do
      SiteSetting.live_livekit_agent_invite_allowed_groups =
        "#{Group::AUTO_GROUPS[:admins]}|#{Group::AUTO_GROUPS[:trust_level_2]}"
      SiteSetting.live_allowed_groups = "#{Group::AUTO_GROUPS[:staff]}"

      expect(outsider.guardian.can_invite_live_agents?).to eq(false)
    end
  end

  describe "#can_manage_live_room?" do
    it "is false for a create-room-group user with no tie to the room" do
      expect(outsider.guardian.can_manage_live_room?(private_room)).to eq(false)
    end

    it "is false for a plain participant member" do
      expect(member.guardian.can_manage_live_room?(private_room)).to eq(false)
    end

    it "is false for a speaker member" do
      expect(room_speaker.guardian.can_manage_live_room?(private_room)).to eq(false)
    end

    it "is true for the room creator" do
      expect(creator.guardian.can_manage_live_room?(private_room)).to eq(true)
    end

    it "is true for a room moderator" do
      expect(room_moderator.guardian.can_manage_live_room?(private_room)).to eq(true)
    end

    it "is true for site staff" do
      expect(staff.guardian.can_manage_live_room?(private_room)).to eq(true)
    end

    it "is false for everyone when the plugin is disabled" do
      SiteSetting.live_enabled = false

      expect(creator.guardian.can_manage_live_room?(private_room)).to eq(false)
      expect(staff.guardian.can_manage_live_room?(private_room)).to eq(false)
    end

    it "is false for a create-room-group user on public rooms they don't own" do
      expect(outsider.guardian.can_manage_live_room?(public_room)).to eq(false)
    end

    it "is false for anonymous visitors" do
      expect(anonymous_guardian.can_manage_live_room?(public_room)).to eq(false)
    end

    it "is false for a nil room" do
      expect(creator.guardian.can_manage_live_room?(nil)).to eq(false)
    end
  end

  describe "#can_delete_live_room?" do
    it "is true for the room creator" do
      expect(creator.guardian.can_delete_live_room?(private_room)).to eq(true)
    end

    it "is true for site staff" do
      expect(staff.guardian.can_delete_live_room?(private_room)).to eq(true)
    end

    it "is false for a room moderator" do
      expect(room_moderator.guardian.can_delete_live_room?(private_room)).to eq(false)
    end

    it "is false for a plain participant member" do
      expect(member.guardian.can_delete_live_room?(private_room)).to eq(false)
    end

    it "is false for ephemeral rooms" do
      private_room.update!(ephemeral: true)

      expect(creator.guardian.can_delete_live_room?(private_room)).to eq(false)
    end

    it "is false when the plugin is disabled" do
      SiteSetting.live_enabled = false

      expect(creator.guardian.can_delete_live_room?(private_room)).to eq(false)
    end

    it "is false for a nil room" do
      expect(creator.guardian.can_delete_live_room?(nil)).to eq(false)
    end
  end

  describe "#can_join_live_room?" do
    it "lets any allowed user join public rooms" do
      expect(low_trust_user.guardian.can_join_live_room?(public_room)).to eq(true)
    end

    it "prevents anonymous visitors from joining public rooms" do
      expect(anonymous_guardian.can_join_live_room?(public_room)).to eq(false)
    end

    it "prevents a create-room-group non-member from joining a private room" do
      expect(outsider.guardian.can_join_live_room?(private_room)).to eq(false)
    end

    it "lets members join a private room regardless of role" do
      expect(member.guardian.can_join_live_room?(private_room)).to eq(true)
      expect(room_speaker.guardian.can_join_live_room?(private_room)).to eq(true)
      expect(room_moderator.guardian.can_join_live_room?(private_room)).to eq(true)
    end

    it "lets the creator join their private room" do
      expect(creator.guardian.can_join_live_room?(private_room)).to eq(true)
    end

    it "lets site staff join a private room they aren't a member of" do
      expect(staff.guardian.can_join_live_room?(private_room)).to eq(true)
    end

    it "prevents users outside the live allowed groups from joining" do
      SiteSetting.live_allowed_groups = "#{Group::AUTO_GROUPS[:staff]}"

      expect(member.guardian.can_join_live_room?(private_room)).to eq(false)
    end
  end

  describe "#can_see_live_room?" do
    it "lets anonymous visitors see public rooms when anonymous visitors are admitted" do
      expect(anonymous_guardian.can_see_live_room?(public_room)).to eq(true)
    end

    it "hides public rooms from anonymous visitors on login-required sites" do
      SiteSetting.login_required = true

      expect(anonymous_guardian.can_see_live_room?(public_room)).to eq(false)
    end

    it "hides private rooms from anonymous visitors" do
      expect(anonymous_guardian.can_see_live_room?(private_room)).to eq(false)
    end

    it "hides private rooms from a create-room-group non-member" do
      expect(outsider.guardian.can_see_live_room?(private_room)).to eq(false)
    end

    it "shows private rooms to their members" do
      expect(member.guardian.can_see_live_room?(private_room)).to eq(true)
    end

    it "shows private rooms to site staff" do
      expect(staff.guardian.can_see_live_room?(private_room)).to eq(true)
    end
  end

  describe "#can_request_to_speak_in_live_room?" do
    before { private_room.update!(room_type: Live::Room::ROOM_TYPE_STAGE) }

    it "is true for a stage-room member with the participant role" do
      expect(member.guardian.can_request_to_speak_in_live_room?(private_room)).to eq(true)
    end

    it "is false for a stage speaker, who can already speak" do
      expect(room_speaker.guardian.can_request_to_speak_in_live_room?(private_room)).to eq(false)
    end

    it "is false for a room moderator, who can already speak" do
      expect(room_moderator.guardian.can_request_to_speak_in_live_room?(private_room)).to eq(false)
    end

    it "is false for site staff, who can already speak" do
      expect(staff.guardian.can_request_to_speak_in_live_room?(private_room)).to eq(false)
    end

    it "is false in an open room, where everyone can already speak" do
      expect(member.guardian.can_request_to_speak_in_live_room?(public_room)).to eq(false)
    end

    it "is false for a non-member who cannot join the private stage room" do
      expect(outsider.guardian.can_request_to_speak_in_live_room?(private_room)).to eq(false)
    end

    it "is false for anonymous visitors" do
      public_room.update!(room_type: Live::Room::ROOM_TYPE_STAGE)

      expect(anonymous_guardian.can_request_to_speak_in_live_room?(public_room)).to eq(false)
    end
  end

  describe "media publish permissions" do
    it "grants both capabilities to a member of the allowed groups" do
      expect(member.guardian.can_publish_video_in_live_room?(public_room)).to eq(true)
      expect(member.guardian.can_screen_share_in_live_room?(public_room)).to eq(true)
    end

    it "gates each capability on its own group setting" do
      SiteSetting.live_video_allowed_groups = "#{Group::AUTO_GROUPS[:trust_level_4]}"

      expect(member.guardian.can_publish_video_in_live_room?(public_room)).to eq(false)
      expect(member.guardian.can_screen_share_in_live_room?(public_room)).to eq(true)

      SiteSetting.live_screen_share_allowed_groups = ""

      expect(member.guardian.can_screen_share_in_live_room?(public_room)).to eq(false)
    end

    it "is false for both when the room has media disabled" do
      public_room.update!(video_enabled: false)

      expect(member.guardian.can_publish_video_in_live_room?(public_room)).to eq(false)
      expect(member.guardian.can_screen_share_in_live_room?(public_room)).to eq(false)
    end

    it "is false for a stage listener, who publishes nothing" do
      private_room.update!(room_type: Live::Room::ROOM_TYPE_STAGE)

      expect(member.guardian.can_publish_video_in_live_room?(private_room)).to eq(false)
      expect(member.guardian.can_screen_share_in_live_room?(private_room)).to eq(false)
      expect(room_speaker.guardian.can_publish_video_in_live_room?(private_room)).to eq(true)
      expect(room_speaker.guardian.can_screen_share_in_live_room?(private_room)).to eq(true)
    end

    # Clients apply the role themselves, so a promotion takes effect without
    # the room being re-serialized for the promoted user.
    it "keeps a stage listener eligible so a promotion needs no fresh payload" do
      private_room.update!(room_type: Live::Room::ROOM_TYPE_STAGE)

      expect(member.guardian.eligible_to_publish_video_in_live_room?(private_room)).to eq(true)
      expect(member.guardian.eligible_to_screen_share_in_live_room?(private_room)).to eq(true)
    end

    it "is not eligible when the group or access says no" do
      SiteSetting.live_video_allowed_groups = ""

      expect(member.guardian.eligible_to_publish_video_in_live_room?(private_room)).to eq(false)
      expect(outsider.guardian.eligible_to_screen_share_in_live_room?(private_room)).to eq(false)
    end

    # The room flag reaches clients through anonymous broadcasts that can't
    # refresh a per-user field, so folding it in would strand a "no" after
    # the room's media is turned back on.
    it "stays eligible while the room's media is off, but cannot publish" do
      private_room.update!(video_enabled: false)

      expect(member.guardian.eligible_to_screen_share_in_live_room?(private_room)).to eq(true)
      expect(member.guardian.can_screen_share_in_live_room?(private_room)).to eq(false)
      expect(member.guardian.can_publish_video_in_live_room?(private_room)).to eq(false)
    end

    it "is false for a user who cannot join the room" do
      expect(outsider.guardian.can_publish_video_in_live_room?(private_room)).to eq(false)
      expect(outsider.guardian.can_screen_share_in_live_room?(private_room)).to eq(false)
    end

    it "is false for anonymous visitors" do
      expect(anonymous_guardian.can_publish_video_in_live_room?(public_room)).to eq(false)
      expect(anonymous_guardian.can_screen_share_in_live_room?(public_room)).to eq(false)
    end
  end

  describe "live ingress permissions" do
    before do
      SiteSetting.live_livekit_ingress_enabled = true
      SiteSetting.live_livekit_ingress_allowed_groups = Group::AUTO_GROUPS[:logged_in_users].to_s
    end

    it "requires ingress enabled, screen share permission, and ingress allowed group" do
      expect(member.guardian.eligible_to_use_live_ingress?(public_room)).to eq(true)
      expect(member.guardian.can_use_live_ingress?(public_room)).to eq(true)

      SiteSetting.live_livekit_ingress_enabled = false
      expect(member.guardian.eligible_to_use_live_ingress?(public_room)).to eq(false)

      SiteSetting.live_livekit_ingress_enabled = true
      SiteSetting.live_screen_share_allowed_groups = ""
      expect(member.guardian.eligible_to_use_live_ingress?(public_room)).to eq(false)

      SiteSetting.live_screen_share_allowed_groups = Group::AUTO_GROUPS[:logged_in_users].to_s
      SiteSetting.live_livekit_ingress_allowed_groups = ""
      expect(member.guardian.eligible_to_use_live_ingress?(public_room)).to eq(false)
    end

    it "keeps stage listeners and rooms with video off eligible while denying active use" do
      private_room.update!(room_type: Live::Room::ROOM_TYPE_STAGE)
      expect(member.guardian.eligible_to_use_live_ingress?(private_room)).to eq(true)
      expect(member.guardian.can_use_live_ingress?(private_room)).to eq(false)

      public_room.update!(video_enabled: false)
      expect(member.guardian.eligible_to_use_live_ingress?(public_room)).to eq(true)
      expect(member.guardian.can_use_live_ingress?(public_room)).to eq(false)
    end
  end
end
