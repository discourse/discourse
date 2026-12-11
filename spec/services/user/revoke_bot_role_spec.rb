# frozen_string_literal: true

RSpec.describe User::RevokeBotRole do
  describe ".call" do
    subject(:result) { described_class.call(params:, guardian: admin.guardian) }

    fab!(:admin)
    fab!(:bot)

    let(:grant) do
      bot.grant_moderation!
      bot.bot_role_grants.create!(role: :moderator, timeframe: "forever", granted_by: admin)
    end
    let(:params) { { bot_id: bot.id, role: "moderator", expected_grant_id: grant.id } }

    it "revokes the expected role and removes the automatic group membership" do
      expect(result).to run_successfully
      expect(bot.reload).not_to be_moderator
      expect(bot.bot_role_grants).to be_empty
      expect(bot.groups.pluck(:id)).not_to include(Group::AUTO_GROUPS[:moderators])
    end

    it "leaves a replacement grant alone when the expected grant id differs" do
      params[:expected_grant_id] = grant.id + 1

      expect(result).to fail_a_policy(:matches_expected_grant)
      expect(bot.reload).to be_moderator
      expect(bot.bot_role_grants.sole).to eq(grant)
    end

    it "rejects a revocation if the actor is demoted before the lock is acquired" do
      guardian = admin.guardian
      User.where(id: admin.id).update_all(admin: false)

      expect(described_class.call(params:, guardian:)).to fail_a_policy(
        :actor_can_administer_bot_roles,
      )
      expect(bot.reload).to be_moderator
      expect(bot.bot_role_grants.sole).to eq(grant)
    end
  end
end
