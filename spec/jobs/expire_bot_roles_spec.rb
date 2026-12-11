# frozen_string_literal: true

RSpec.describe Jobs::ExpireBotRoles do
  fab!(:admin)
  fab!(:bot)

  describe "#execute" do
    it "preserves independent roles and audits keys through the actual removal time once" do
      freeze_time
      bot.grant_admin!
      bot.grant_moderation!
      bot.bot_role_grants.create!(
        role: :admin,
        timeframe: "day",
        granted_by: admin,
        created_at: 1.day.ago,
        expires_at: 2.minutes.ago,
      )
      bot.bot_role_grants.create!(role: :moderator, timeframe: "forever", granted_by: admin)
      included_key =
        Fabricate(
          :api_key,
          created_by: bot,
          created_at: 2.hours.ago,
          revoked_at: 1.hour.ago,
          description: "During the grant",
        )
      excluded_key =
        Fabricate(
          :api_key,
          created_by: bot,
          created_at: 2.days.ago,
          description: "Before the grant",
        )
      late_key =
        Fabricate(
          :api_key,
          created_by: bot,
          created_at: 1.minute.ago,
          description: "After the deadline",
        )
      expired_key =
        Fabricate(
          :api_key,
          created_by: bot,
          created_at: 90.minutes.ago,
          description: "Expired during the grant",
        )
      expired_key.update_columns(expires_at: 30.minutes.ago)
      live_audit =
        BotRoleStateSerializer
          .new(bot, root: false, scope: admin.guardian)
          .as_json
          .dig(:admin, :key_audit)
      expect(live_audit).to include(count: 3, created_through: Time.current.utc.iso8601(6))
      bound_key = Fabricate(:api_key, created_by: admin, user: bot, description: "Bound to the bot")

      2.times { described_class.new.execute({}) }

      expect(bot.reload).not_to be_admin
      expect(bot).to be_moderator
      expect(bot.groups.pluck(:id)).not_to include(Group::AUTO_GROUPS[:admins])
      expect(bot.groups.pluck(:id)).to include(Group::AUTO_GROUPS[:staff])
      log =
        UserHistory.where(action: UserHistory.actions[:revoke_admin], target_user_id: bot.id).sole
      expect(log.acting_user_id).to eq(Discourse.system_user.id)
      expect(log.context).to include(
        "##{included_key.id} #{included_key.description} (revoked)",
        "##{expired_key.id} #{expired_key.description} (expired)",
        "##{late_key.id} #{late_key.description} (active)",
      )
      expect(log.context).not_to include(excluded_key.description, bound_key.description)
      expect(BotRoleGrant::KeyAudit.last_for(bot)).to include(
        count: 3,
        created_by_id: bot.id,
        created_through: Time.current.utc.iso8601(6),
      )
      expect(
        UserHistorySerializer
          .new(log, scope: admin.guardian)
          .as_json
          .dig(:user_history, :bot_role_key_audit),
      ).to include(count: 3)
      expect(excluded_key.reload.revoked_at).to be_nil
      expect(bound_key.reload.revoked_at).to be_nil
    end

    it "removes expired privileges even when the audit write fails" do
      bot.grant_admin!
      bot.bot_role_grants.create!(
        role: :admin,
        timeframe: "day",
        granted_by: admin,
        expires_at: Time.current,
      )
      StaffActionLogger.any_instance.stubs(:log_revoke_admin).raises(StandardError)

      described_class.new.execute({})

      expect(bot.reload).not_to be_admin
      expect(bot.bot_role_grants).to be_empty
    end

    it "removes expired admin privileges without reading the Redis confirmation cache" do
      freeze_time
      bot.grant_admin!
      bot.bot_role_grants.create!(
        role: :admin,
        timeframe: "day",
        granted_by: admin,
        expires_at: 1.minute.from_now,
      )
      _, token =
        BotAdminConfirmation.publish!(
          bot:,
          guardian: admin.guardian,
          attributes: {
            timeframe: "week",
          },
          method: "email",
        )
      freeze_time(2.minutes.from_now)
      unavailable = true
      allow(Discourse.redis).to receive(:get).and_wrap_original do |get, key|
        raise Redis::CannotConnectError if unavailable && key == "bot-admin-confirmation:#{bot.id}"
        get.call(key)
      end

      described_class.new.execute({})

      unavailable = false
      expect(bot.reload).not_to be_admin
      expect(bot.bot_role_grants).to be_empty
      expect { BotAdminConfirmation.find!(token) }.to raise_error(BotAdminConfirmation::Expired)
    end

    it "continues expiring other grants when removal fails for one bot" do
      failing_bot = Fabricate(:bot, moderator: true)
      failing_grant =
        failing_bot.bot_role_grants.create!(
          role: :moderator,
          timeframe: "day",
          granted_by: admin,
          expires_at: 1.minute.ago,
        )
      bot.grant_moderation!
      bot.bot_role_grants.create!(
        role: :moderator,
        timeframe: "day",
        granted_by: admin,
        expires_at: 1.minute.ago,
      )
      allow(BotRoleGrant).to receive(
        :expire_or_clean_up!,
      ).and_wrap_original do |original, id, user_id:|
        raise "Simulated expiry failure" if id == failing_grant.id
        original.call(id, user_id:)
      end

      described_class.new.execute({})

      expect(failing_bot.reload).to be_moderator
      expect(bot.reload).not_to be_moderator
      expect(bot.bot_role_grants).to be_empty
    end

    it "cleans up orphaned forever grants without modifying an unmanaged flag" do
      bot.update!(admin: true)
      bot.bot_role_grants.create!(role: :moderator, timeframe: "forever", granted_by: admin)

      described_class.new.execute({})

      expect(bot.reload).to be_admin
      expect(bot.bot_role_grants).to be_empty
    end
  end
end
