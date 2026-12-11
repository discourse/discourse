# frozen_string_literal: true

require "rails_helper"

RSpec.describe Live::AgentBot do
  before do
    SiteSetting.live_enabled = true
    SiteSetting.live_livekit_url = "wss://test.livekit.cloud"
    SiteSetting.live_livekit_api_key = "key"
    SiteSetting.live_livekit_api_secret = "secret"
  end

  describe "disabling agents" do
    before { SiteSetting.live_livekit_agent_enabled = true }

    it "stops agents only after commit" do
      Live::AgentManager
        .expects(:stop_all!)
        .once
        .with do
          expect(DB.transaction_open?).to eq(false)
          true
        end

      SiteSetting.transaction(requires_new: true) { SiteSetting.live_livekit_agent_enabled = false }
    end

    it "does not stop agents on rollback" do
      Live::AgentManager.expects(:stop_all!).never

      SiteSetting.transaction(requires_new: true) do
        SiteSetting.live_livekit_agent_enabled = false
        raise ActiveRecord::Rollback
      end
    end
  end

  describe ".ensure!" do
    it "creates a bot when enabled and reuses it when enabled again" do
      SiteSetting.live_livekit_agent_enabled = true
      bot = described_class.user

      expect(bot.username).to eq("livekit_agent_bot")
      expect(bot).to be_bot
      expect(bot).to be_active
      expect(bot).not_to be_staff
      expect(described_class).to be_available
      SiteSetting.live_livekit_agent_enabled = false
      expect(described_class).not_to be_available
      SiteSetting.live_livekit_agent_enabled = true
      expect(described_class.user.id).to eq(bot.id)
    end

    it "refuses to take over an existing username" do
      user = Fabricate(:user, username: "livekit_agent_bot")

      expect { SiteSetting.live_livekit_agent_enabled = true }.to raise_error(
        Discourse::InvalidParameters,
      )
      expect(described_class.user).to be_nil
      expect(user.reload).not_to be_bot
    end

    it "requires a configured Cloud project" do
      SiteSetting.live_livekit_url = "wss://livekit.example.com"
      expect { SiteSetting.live_livekit_agent_enabled = true }.to raise_error(
        Discourse::InvalidParameters,
      )
      expect(described_class.user).to be_nil
    end
  end
end
