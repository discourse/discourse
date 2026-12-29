# frozen_string_literal: true

RSpec.describe User::GrantBotRole do
  describe ".call" do
    subject(:result) { described_class.call(params:, guardian: admin.guardian) }

    fab!(:admin)
    fab!(:bot)

    let(:params) { { bot_id: bot.id, role: "moderator", timeframe: "day" } }

    it "creates a grant and refreshes the automatic groups without a welcome message" do
      freeze_time
      expect { expect(result).to run_successfully }.not_to change(
        Jobs::SendSystemMessage.jobs,
        :size,
      )
      expect(bot.bot_role_grants.sole).to have_attributes(
        granted_by: admin,
        expires_at: be_within(0.000001).of(1.day.from_now),
      )
      expect(bot.groups.pluck(:id)).to include(
        Group::AUTO_GROUPS[:moderators],
        Group::AUTO_GROUPS[:staff],
      )
    end

    it "replaces an orphaned record and actually grants its role" do
      orphan =
        bot.bot_role_grants.create!(role: :moderator, timeframe: "forever", granted_by: admin)

      expect(result).to run_successfully
      expect(bot.reload).to be_moderator
      expect(bot.bot_role_grants.sole.id).not_to eq(orphan.id)
      expect(bot.groups.pluck(:id)).to include(Group::AUTO_GROUPS[:moderators])
    end

    it "does not accept confirmation from request params" do
      params.merge!(role: "admin", confirmation: "two_factor")

      expect(result).to fail_a_policy(:confirmed_admin_grant)
      expect(bot.reload).not_to be_admin
    end

    it "changes only the expected grant and keeps its original window start" do
      old_grant =
        bot.bot_role_grants.create!(
          role: :moderator,
          timeframe: "day",
          granted_by: admin,
          created_at: 1.hour.ago,
          expires_at: 1.day.from_now,
        )
      bot.grant_moderation!
      params.merge!(expected_grant_id: old_grant.id, timeframe: "forever")

      expect(result).to run_successfully
      expect(bot.bot_role_grants.sole).to have_attributes(
        id: old_grant.id,
        created_at: old_grant.reload.created_at,
        expires_at: nil,
      )
    end

    it "does not let a stale confirmation extend a replacement grant after a sweep" do
      bot.grant_moderation!
      old_grant =
        bot.bot_role_grants.create!(
          role: :moderator,
          timeframe: "day",
          granted_by: admin,
          expires_at: Time.current,
        )
      Jobs::ExpireBotRoles.new.execute({})
      expect(described_class.call(params:, guardian: admin.guardian)).to run_successfully
      replacement = bot.bot_role_grants.sole
      params.merge!(expected_grant_id: old_grant.id, timeframe: "forever")

      expect(result).to fail_a_policy(:matches_expected_grant)
      expect(replacement.reload.timeframe).to eq("day")
    end

    it "rejects a grant if the actor is demoted before the lock is acquired" do
      guardian = admin.guardian
      User.where(id: admin.id).update_all(admin: false)

      expect(described_class.call(params:, guardian:)).to fail_a_policy(
        :actor_can_administer_bot_roles,
      )
      expect(bot.reload).not_to be_moderator
      expect(bot.bot_role_grants).to be_empty
    end

    it "rejects a grant if the actor is suspended before the lock is acquired" do
      guardian = admin.guardian
      User.where(id: admin.id).update_all(suspended_till: 1.day.from_now)

      expect(described_class.call(params:, guardian:)).to fail_a_policy(
        :actor_can_administer_bot_roles,
      )
      expect(bot.reload).not_to be_moderator
      expect(bot.bot_role_grants).to be_empty
    end
  end
end
