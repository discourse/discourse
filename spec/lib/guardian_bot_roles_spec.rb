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

    it "does not allow bots other than system to grant or revoke staff access" do
      bot.grant_admin!
      guardian = bot.guardian
      expect(guardian.can_grant_admin?(human)).to eq(false)
      expect(guardian.can_grant_moderation?(human)).to eq(false)
      human.grant_moderation!
      expect(guardian.can_revoke_admin?(admin)).to eq(false)
      expect(guardian.can_revoke_moderation?(human)).to eq(false)
      expect(Discourse.system_user.guardian.can_revoke_admin?(admin)).to eq(true)
    end

    it "does not allow bots other than system to manage external ids or strip auth factors" do
      SiteSetting.discourse_connect_url = "https://www.example.com/sso"
      SiteSetting.discourse_connect_secret = "x" * 10
      SiteSetting.enable_discourse_connect = true

      bot.grant_admin!
      bot_guardian = bot.guardian

      expect(bot_guardian.can_manage_external_ids?).to eq(false)
      expect(bot_guardian.can_disable_second_factor?(human)).to eq(false)
      expect(bot_guardian.can_delete_sso_record?(human)).to eq(false)
      expect(bot_guardian.can_delete_user_associated_accounts?(human)).to eq(false)

      [admin.guardian, Discourse.system_user.guardian].each do |privileged_guardian|
        expect(privileged_guardian.can_manage_external_ids?).to eq(true)
        expect(privileged_guardian.can_disable_second_factor?(human)).to eq(true)
        expect(privileged_guardian.can_delete_sso_record?(human)).to eq(true)
        expect(privileged_guardian.can_delete_user_associated_accounts?(human)).to eq(true)
      end
    end

    it "reserves DiscourseConnect trust configuration for human admins and the system user" do
      bot.grant_admin!
      SiteSetting::DISCOURSE_CONNECT_TRUST_SETTINGS.each do |setting|
        expect(bot.guardian.can_manage_site_setting?(setting)).to eq(false)
        expect(admin.guardian.can_manage_site_setting?(setting)).to eq(true)
        expect(Discourse.system_user.guardian.can_manage_site_setting?(setting)).to eq(true)
      end
      expect(bot.guardian.can_manage_site_setting?(:discourse_connect_overrides_bio)).to eq(true)
    end
  end
end
