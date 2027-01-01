# frozen_string_literal: true
require "rails_helper"

RSpec.describe Live::InvitesController do
  fab!(:user) { Fabricate(:user, trust_level: TrustLevel[2]) }
  fab!(:invitee) { Fabricate(:user, trust_level: TrustLevel[2]) }
  fab!(:room_owner) { Fabricate(:user, trust_level: TrustLevel[2]) }
  fab!(:room) { Fabricate(:live_room, creator: room_owner, public: true) }
  fab!(:private_room) { Fabricate(:live_room, creator: room_owner, public: false) }

  before do
    SiteSetting.live_enabled = true
    SiteSetting.live_allowed_groups =
      "#{Group::AUTO_GROUPS[:anonymous_users]}|#{Group::AUTO_GROUPS[:logged_in_users]}"
    SiteSetting.live_analytics_enabled = true
  end

  describe "#create" do
    it "records the invite and notifies the invitee, including a live alert with the invite URL" do
      sign_in(user)

      messages =
        MessageBus.track_publish("/notification-alert/#{invitee.id}") do
          post "/live/rooms/#{room.id}/invites.json", params: { usernames: [invitee.username] }
        end

      expect(response.status).to eq(200)
      expect(response.parsed_body["invited_usernames"]).to eq([invitee.username])

      invite = Live::Invite.find_by(room_id: room.id, user_id: invitee.id)
      expect(invite.invited_by_id).to eq(user.id)
      expect(invite.source).to eq(Live::Invite::SOURCES[:notification])
      expect(invite.redeemed_at).to be_nil

      notification = invitee.notifications.order(:id).last
      expect(notification.notification_type).to eq(Notification.types[:live_invitation])
      expect(notification.high_priority).to eq(true)
      data = JSON.parse(notification.data)
      expect(data["room_slug"]).to eq(room.slug)
      expect(data["room_name"]).to eq(room.name)
      expect(data["display_username"]).to eq(user.username)

      expect(messages.size).to eq(1)
      expect(messages.first.data[:post_url]).to eq(
        "/live/r/#{room.slug}/invited-by/#{user.username_lower}",
      )
    end

    it "disconnects a call's DM as soon as a third person is invited" do
      SiteSetting.live_chat_enabled = true
      SiteSetting.chat_enabled = true
      channel =
        Fabricate(:direct_message_channel, users: [user, room_owner], threading_enabled: false)
      call =
        Live::EphemeralRoomManager.create!(
          creator: room_owner,
          name: "Private call",
          moderators: [user],
          chat_channel_id: channel.id,
        )
      sign_in(user)

      messages =
        MessageBus.track_publish do
          post "/live/rooms/#{call.id}/invites.json", params: { usernames: [invitee.username] }
        end

      expect(response.status).to eq(200)
      expect(call.reload.chat_channel_id).to be_nil
      expect(channel.chatable.users).to contain_exactly(user, room_owner)
      expect(channel.user_chat_channel_memberships.where(user_id: invitee.id)).not_to exist
      disabled = messages.find { |message| message.data[:type] == "chat_disabled" }
      expect(disabled.channel).to eq(Live.room_channel(call.id))
      expect(disabled.user_ids).to include(user.id, room_owner.id)

      call.room_memberships.find_by!(user: invitee).destroy!
      expect(call.reload.chat_channel_id).to be_nil
    end

    it "does not duplicate the invite or re-notify when the same user is invited again" do
      sign_in(user)

      2.times do
        post "/live/rooms/#{room.id}/invites.json", params: { usernames: [invitee.username] }
      end

      expect(Live::Invite.where(room_id: room.id, user_id: invitee.id).count).to eq(1)
      expect(
        invitee.notifications.where(notification_type: Notification.types[:live_invitation]).count,
      ).to eq(1)
    end

    it "notifies again once an unredeemed invite is more than a day old" do
      invite = Live::Invite.create!(room_id: room.id, user_id: invitee.id, invited_by_id: user.id)
      invite.update_columns(updated_at: 2.days.ago)
      sign_in(user)

      post "/live/rooms/#{room.id}/invites.json", params: { usernames: [invitee.username] }

      expect(
        invitee.notifications.where(notification_type: Notification.types[:live_invitation]).count,
      ).to eq(1)
      expect(invite.reload.updated_at).to be_within(1.minute).of(Time.current)
    end

    it "does not notify a redeemed invite again" do
      Live::Invite.create!(
        room_id: room.id,
        user_id: invitee.id,
        invited_by_id: user.id,
        redeemed_at: 2.days.ago,
        updated_at: 2.days.ago,
      )
      sign_in(user)

      post "/live/rooms/#{room.id}/invites.json", params: { usernames: [invitee.username] }

      expect(invitee.notifications.count).to eq(0)
    end

    it "silently drops the notification when the invitee has muted the inviter" do
      MutedUser.create!(user_id: invitee.id, muted_user_id: user.id)
      sign_in(user)

      post "/live/rooms/#{room.id}/invites.json", params: { usernames: [invitee.username] }

      # Reported as invited so mute status can't be probed.
      expect(response.parsed_body["invited_usernames"]).to eq([invitee.username])
      expect(invitee.notifications.count).to eq(0)
    end

    it "silently drops the notification when the invitee does not accept personal messages" do
      invitee.user_option.update!(allow_private_messages: false)
      sign_in(user)

      post "/live/rooms/#{room.id}/invites.json", params: { usernames: [invitee.username] }

      expect(response.parsed_body["invited_usernames"]).to eq([invitee.username])
      expect(invitee.notifications.count).to eq(0)
    end

    it "silently drops the notification when the inviter is silenced" do
      user.update!(silenced_till: 1.year.from_now)
      sign_in(user)

      post "/live/rooms/#{room.id}/invites.json", params: { usernames: [invitee.username] }

      expect(response.parsed_body["invited_usernames"]).to eq([invitee.username])
      expect(invitee.notifications.count).to eq(0)
    end

    it "still notifies staff when the inviter is silenced, as personal messages do" do
      user.update!(silenced_till: 1.year.from_now)
      admin = Fabricate(:admin)
      sign_in(user)

      post "/live/rooms/#{room.id}/invites.json", params: { usernames: [admin.username] }

      expect(response.parsed_body["invited_usernames"]).to eq([admin.username])
      expect(admin.notifications.count).to eq(1)
    end

    it "rate limits invite notifications per day" do
      RateLimiter.enable
      SiteSetting.live_max_invites_per_day = 1
      other_invitee = Fabricate(:user, trust_level: TrustLevel[2])
      sign_in(user)

      post "/live/rooms/#{room.id}/invites.json",
           params: {
             usernames: [invitee.username, other_invitee.username],
           }

      expect(response.status).to eq(429)
      expect(
        Notification.where(notification_type: Notification.types[:live_invitation]).count,
      ).to eq(1)
    end

    it "skips the inviter themselves and users outside the allowed groups" do
      SiteSetting.live_allowed_groups = Group::AUTO_GROUPS[:trust_level_2]
      outsider = Fabricate(:user, trust_level: TrustLevel[0])
      sign_in(user)

      post "/live/rooms/#{room.id}/invites.json",
           params: {
             usernames: [user.username, outsider.username],
           }

      expect(response.status).to eq(200)
      expect(response.parsed_body["invited_usernames"]).to be_empty
      expect(response.parsed_body["skipped_usernames"]).to contain_exactly(
        user.username,
        outsider.username,
      )
      expect(Live::Invite.count).to eq(0)
      expect(outsider.notifications.count).to eq(0)
    end

    it "rejects a usernames list over the per-request maximum instead of truncating it" do
      sign_in(user)

      usernames = (1..Live::InvitesController::MAX_USERS_PER_REQUEST + 1).map { |i| "user#{i}" }
      post "/live/rooms/#{room.id}/invites.json", params: { usernames: usernames }

      expect(response.status).to eq(400)
      expect(Live::Invite.count).to eq(0)
    end

    it "returns 403 when a non-manager invites to a private room" do
      private_room.room_memberships.create!(
        user: user,
        role: Live::RoomMembership::ROLE_PARTICIPANT,
      )
      sign_in(user)

      post "/live/rooms/#{private_room.id}/invites.json", params: { usernames: [invitee.username] }

      expect(response.status).to eq(403)
      expect(Live::Invite.count).to eq(0)
    end

    it "grants a private-room invitee a participant membership" do
      sign_in(room_owner)

      post "/live/rooms/#{private_room.id}/invites.json", params: { usernames: [invitee.username] }

      expect(response.status).to eq(200)
      membership = private_room.room_memberships.find_by(user_id: invitee.id)
      expect(membership.role).to eq(Live::RoomMembership::ROLE_PARTICIPANT)
    end

    it "requires a logged-in user" do
      post "/live/rooms/#{room.id}/invites.json", params: { usernames: [invitee.username] }

      expect(response.status).to eq(403)
    end

    context "when the room is ephemeral" do
      fab!(:call_room) do
        Fabricate(:live_room, creator: room_owner, public: false, ephemeral: true)
      end

      it "sends a call-flavored notification and publishes a ring event to the invitee" do
        sign_in(room_owner)

        ring_messages =
          MessageBus.track_publish("/live/call-ring/#{invitee.id}") do
            post "/live/rooms/#{call_room.id}/invites.json",
                 params: {
                   usernames: [invitee.username],
                 }
          end

        expect(response.status).to eq(200)

        notification = invitee.notifications.order(:id).last
        data = JSON.parse(notification.data)
        expect(data["call"]).to eq(true)

        expect(ring_messages.size).to eq(1)
        expect(ring_messages.first.data[:room_id]).to eq(call_room.id)
        expect(ring_messages.first.data[:caller_username]).to eq(room_owner.username)
      end

      it "sends the call's push right away, even if the invitee is active" do
        Fabricate(:bound_push_subscription, user: invitee)
        invitee.update!(last_seen_at: Time.zone.now)
        sign_in(room_owner)

        post "/live/rooms/#{call_room.id}/invites.json", params: { usernames: [invitee.username] }

        job = Jobs::DeliverPushNotification.jobs.last
        expect(job["at"]).to be_nil

        PushNotificationPusher.expects(:push).once
        Jobs::DeliverPushNotification.new.execute(job["args"].first.symbolize_keys)
      end

      it "drops the push when the job starts after ringing has ended" do
        freeze_time
        Fabricate(:bound_push_subscription, user: invitee)
        sign_in(room_owner)

        post "/live/rooms/#{call_room.id}/invites.json", params: { usernames: [invitee.username] }

        args = Jobs::DeliverPushNotification.jobs.last["args"].first.symbolize_keys
        freeze_time(Live::RoomInviter::RING_SECONDS.seconds.from_now)
        PushNotificationPusher.expects(:push).never
        HubPushNotificationPusher.expects(:push).never
        Jobs::DeliverPushNotification.new.execute(args)
      end

      it "rings again once the previous ring has run out, but not while it is still sounding" do
        sign_in(room_owner)

        2.times do
          post "/live/rooms/#{call_room.id}/invites.json", params: { usernames: [invitee.username] }
        end
        expect(invitee.notifications.count).to eq(1)

        Live::Invite.find_by(room_id: call_room.id, user_id: invitee.id).update_columns(
          updated_at: 2.minutes.ago,
        )
        post "/live/rooms/#{call_room.id}/invites.json", params: { usernames: [invitee.username] }

        expect(invitee.notifications.count).to eq(2)
      end
    end
  end

  describe "#suggestions" do
    fab!(:closest_companion) { Fabricate(:user, trust_level: TrustLevel[2]) }
    fab!(:brief_companion) { Fabricate(:user, trust_level: TrustLevel[2]) }

    let(:base_time) { Time.zone.now.change(usec: 0) }

    before do
      Fabricate(
        :live_session,
        user: user,
        room: room,
        joined_at: base_time - 2.hours,
        left_at: base_time - 1.hour,
      )
      Fabricate(
        :live_session,
        user: closest_companion,
        room: room,
        joined_at: base_time - 2.hours,
        left_at: base_time - 90.minutes,
      )
      Fabricate(
        :live_session,
        user: brief_companion,
        room: room,
        joined_at: base_time - 70.minutes,
        left_at: base_time - 1.hour,
      )
    end

    it "returns companions from this room ordered by time spent together" do
      # Time shared elsewhere must not leak into this room's suggestions.
      other_room = Fabricate(:live_room, creator: room_owner, public: true)
      stranger = Fabricate(:user, trust_level: TrustLevel[2])
      Fabricate(
        :live_session,
        user: user,
        room: other_room,
        joined_at: 2.hours.ago,
        left_at: 1.hour.ago,
      )
      Fabricate(
        :live_session,
        user: stranger,
        room: other_room,
        joined_at: 2.hours.ago,
        left_at: 1.hour.ago,
      )

      sign_in(user)

      get "/live/rooms/#{room.id}/invites/suggestions.json"

      expect(response.status).to eq(200)
      suggestions = response.parsed_body["suggestions"]
      expect(suggestions.map { |suggestion| suggestion["username"] }).to eq(
        [closest_companion.username, brief_companion.username],
      )
      expect(suggestions.first["total_seconds"]).to eq(30.minutes.to_i)
    end

    it "caps time from sessions the orphan sweep closed late and skips sub-five-minute brushes" do
      stale_companion = Fabricate(:user, trust_level: TrustLevel[2])
      brush_companion = Fabricate(:user, trust_level: TrustLevel[2])
      # A dev-instance style pair: both "open" for weeks before being closed.
      Fabricate(
        :live_session,
        user: user,
        room: room,
        joined_at: base_time - 28.days,
        left_at: base_time - 1.day,
      )
      Fabricate(
        :live_session,
        user: stale_companion,
        room: room,
        joined_at: base_time - 28.days,
        left_at: base_time - 1.day,
      )
      Fabricate(
        :live_session,
        user: brush_companion,
        room: room,
        joined_at: base_time - 62.minutes,
        left_at: base_time - 1.hour,
      )

      sign_in(user)

      get "/live/rooms/#{room.id}/invites/suggestions.json"

      suggestions = response.parsed_body["suggestions"]
      stale = suggestions.find { |suggestion| suggestion["username"] == stale_companion.username }
      expect(stale["total_seconds"]).to eq(12.hours.to_i)
      expect(suggestions.map { |suggestion| suggestion["username"] }).not_to include(
        brush_companion.username,
      )
    end

    it "excludes companions who no longer have access to live rooms" do
      SiteSetting.live_allowed_groups = Group::AUTO_GROUPS[:trust_level_2]
      closest_companion.change_trust_level!(TrustLevel[0])
      sign_in(user)

      get "/live/rooms/#{room.id}/invites/suggestions.json"

      expect(response.parsed_body["suggestions"].map { |s| s["username"] }).to eq(
        [brief_companion.username],
      )
    end

    it "excludes companions who are already in the call" do
      Live::ParticipantTracker.add(room.id, closest_companion.id)
      sign_in(user)

      get "/live/rooms/#{room.id}/invites/suggestions.json"

      expect(response.parsed_body["suggestions"].map { |s| s["username"] }).to eq(
        [brief_companion.username],
      )
    ensure
      Live::ParticipantTracker.remove(room.id, closest_companion.id)
    end

    it "returns an empty list when analytics are disabled" do
      SiteSetting.live_analytics_enabled = false
      sign_in(user)

      get "/live/rooms/#{room.id}/invites/suggestions.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["suggestions"]).to eq([])
    end
  end
end
