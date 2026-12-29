# frozen_string_literal: true

RSpec.describe BotRoleGrant do
  describe ".deadline" do
    it "adds a calendar month rather than a fixed duration" do
      now = Time.utc(2026, 1, 31, 12)
      expect(described_class.deadline("month", nil, now:)).to eq(Time.utc(2026, 2, 28, 12))
    end

    it "normalizes a custom deadline with an offset" do
      now = Time.utc(2026, 1, 31)
      expect(described_class.deadline("custom", "2026-01-31T18:05:00+08:00", now:)).to eq(
        Time.utc(2026, 1, 31, 10, 5),
      )
      expect {
        described_class.deadline("custom", "2026-01-31T08:00:00+08:00", now:)
      }.to raise_error(Discourse::InvalidParameters)
    end
  end

  describe "key audit log metadata" do
    fab!(:admin)
    fab!(:bot)

    it "ignores malformed audit JSON when serializing a log row" do
      new_value = "#{BotRoleGrant::KeyAudit::MARKER}not-json"
      log = StaffActionLogger.new(admin).log_revoke_admin(bot, new_value:)

      payload = UserHistorySerializer.new(log, root: false, scope: admin.guardian).as_json
      expect(payload).not_to have_key(:bot_role_key_audit)
      expect(payload[:new_value]).to eq(new_value)
    end

    it "logs a zero-key audit as a sentence without an empty list" do
      bot.grant_admin!
      grant = bot.bot_role_grants.create!(role: :admin, timeframe: "forever", granted_by: admin)

      grant.close!(actor: admin, reason: :revoked)
      log =
        UserHistory.where(action: UserHistory.actions[:revoke_admin], target_user_id: bot.id).sole
      expect(log.context).to eq(I18n.t("bot_roles.audit.no_keys"))
    end
  end

  describe "return destinations" do
    fab!(:admin)
    fab!(:bot)

    it "falls back to the bot page if a named resolver returns a path with a backslash" do
      resolver = ->(*) { "/admin/\\unexpected" }
      DiscoursePluginRegistry.stubs(:bot_role_return_destinations).returns(
        [["test_destination", resolver]],
      )

      expect(
        BotRoleGrant::ReturnDestination.resolve(bot, admin.guardian, "test_destination", 1),
      ).to eq("/admin/users/#{bot.id}/#{bot.username}")
    end
  end
end
