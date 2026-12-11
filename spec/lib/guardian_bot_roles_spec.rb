# frozen_string_literal: true

RSpec.describe Guardian do
  fab!(:admin)
  fab!(:bot)
  fab!(:human, :user)

  describe "bot staff roles" do
    it "allows independent role management only on eligible bots" do
      guardian = admin.guardian
      expect(guardian.can_grant_bot_role?(bot, :admin)).to eq(true)
      expect(guardian.can_grant_bot_role?(Discourse.system_user, :admin)).to eq(false)
      expect(guardian.can_grant_bot_role?(human, :admin)).to eq(false)
      expect(guardian.can_view_bot_roles?(bot)).to eq(true)
      expect(guardian.can_view_bot_roles?(Discourse.system_user)).to eq(false)

      bot.grant_admin!
      expect(guardian.can_grant_bot_role?(bot, :moderator)).to eq(false)
      expect(guardian.can_revoke_bot_role?(bot, :admin)).to eq(false)

      bot.bot_role_grants.create!(role: :admin, timeframe: "forever", granted_by: admin)
      expect(guardian.can_grant_bot_role?(bot, :moderator)).to eq(true)
      expect(guardian.can_change_bot_role?(bot, :admin)).to eq(true)
    end

    it "can remove a managed role without changing an unmanaged flag" do
      bot.grant_admin!
      bot.grant_moderation!
      bot.bot_role_grants.create!(role: :moderator, timeframe: "forever", granted_by: admin)

      expect(admin.guardian.can_revoke_bot_role?(bot, :moderator)).to eq(true)
      expect(admin.guardian.can_change_bot_role?(bot, :moderator)).to eq(false)
      expect(admin.guardian.can_revoke_bot_role?(bot, :admin)).to eq(false)
    end
  end
end
