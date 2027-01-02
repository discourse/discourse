# frozen_string_literal: true

RSpec.describe LiveLivekitAgentValidator do
  subject(:validator) { described_class.new }

  it "allows turning the agent off without LiveKit Cloud" do
    expect(validator.valid_value?("f")).to eq(true)
  end

  # parity: plugin-live.needs-setup.agent
  it "refuses to turn the agent on until LiveKit Cloud is configured" do
    SiteSetting.live_livekit_url = "wss://livekit.example.com"
    SiteSetting.live_livekit_api_key = "key"
    SiteSetting.live_livekit_api_secret = "secret"

    expect(validator.valid_value?("t")).to eq(false)
    expect(validator.error_message).to eq(
      I18n.t("site_settings.errors.live_livekit_agent_requires_cloud"),
    )
  end

  it "allows turning the agent on with LiveKit Cloud credentials" do
    SiteSetting.live_livekit_url = "wss://example.livekit.cloud"
    SiteSetting.live_livekit_api_key = "key"
    SiteSetting.live_livekit_api_secret = "secret"

    expect(validator.valid_value?("t")).to eq(true)
  end
end
