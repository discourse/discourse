# frozen_string_literal: true

RSpec.describe DiscourseAi::AiBot::ExternalBotConnection do
  fab!(:admin)
  fab!(:bot) { Fabricate(:bot, interactive_bot: true) }
  fab!(:agent) { Fabricate(:ai_agent, external_bot: true, user: bot) }

  describe "#connect_existing_bot!" do
    it "rejects an agent that has already been saved" do
      connection = described_class.new(agent, admin.guardian)

      expect { connection.connect_existing_bot!(generate_api_key: false) {} }.to raise_error(
        Discourse::InvalidAccess,
      )
    end

    it "allows a bot admin to connect another bot only without issuing a key" do
      enable_current_plugin
      actor = Fabricate(:bot, admin: true)
      candidate = Fabricate(:bot, interactive_bot: true)
      connection = Fabricate.build(:ai_agent, external_bot: true, user: candidate)
      service = described_class.new(connection, actor.guardian)

      expect { service.connect_existing_bot!(generate_api_key: true) {} }.to raise_error(
        Discourse::InvalidAccess,
      )
      expect(connection).not_to be_persisted
      expect { service.connect_existing_bot!(generate_api_key: false) {} }.to change(
        AiAgent,
        :count,
      ).by(1)
      expect(candidate.api_keys).to be_empty
    end
  end

  describe "#disconnect!" do
    before do
      enable_current_plugin
      bot.grant_moderation!
      bot.bot_role_grants.create!(role: :moderator, timeframe: "forever", granted_by: admin)
    end

    it "keeps the managed role unless explicitly asked to revoke it" do
      described_class.new(agent, admin.guardian).disconnect!(revoke_api_keys: false) { nil }

      expect(bot.reload).to be_moderator
      expect(bot.bot_role_grants.sole).to be_moderator
    end

    it "still disconnects if the sweeper closed the role after the editor loaded" do
      bot.bot_role_grants.sole.update!(timeframe: "day", expires_at: 1.minute.ago)
      connection = described_class.new(agent, admin.guardian)
      agent.user.bot_role_grants.load
      Jobs::ExpireBotRoles.new.execute({})

      connection.disconnect!(revoke_api_keys: false, revoke_roles: true) {}

      expect(agent).to be_destroyed
      expect(bot.reload).not_to be_moderator
    end

    it "revokes an overdue managed role and keeps the bot account" do
      bot.bot_role_grants.sole.update!(timeframe: "day", expires_at: 1.minute.ago)
      described_class
        .new(agent, admin.guardian)
        .disconnect!(revoke_api_keys: false, revoke_roles: true) { nil }

      expect(bot.reload).not_to be_moderator
      expect(bot.bot_role_grants).to be_empty
    end
  end
end
