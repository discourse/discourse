# frozen_string_literal: true

RSpec.describe ChatIntegrationSlackEnabledSettingValidator do
  subject(:validator) { described_class.new }

  before do
    SiteSetting.chat_integration_slack_outbound_webhook_url = ""
    SiteSetting.chat_integration_slack_access_token = ""
  end

  it "allows turning Slack off without credentials" do
    expect(validator.valid_value?("f")).to eq(true)
  end

  # parity: plugin-chat-integration.needs-setup.slack
  it "refuses to turn Slack on without a webhook URL or an access token" do
    expect(validator.valid_value?("t")).to eq(false)
    expect(validator.error_message).to eq(
      I18n.t("site_settings.errors.chat_integration_slack_api_configs_are_empty"),
    )
  end

  it "allows turning Slack on with either credential" do
    SiteSetting.chat_integration_slack_access_token = "xoxb-token"
    expect(validator.valid_value?("t")).to eq(true)

    SiteSetting.chat_integration_slack_access_token = ""
    SiteSetting.chat_integration_slack_outbound_webhook_url = "https://hooks.slack.com/services/a"
    expect(validator.valid_value?("t")).to eq(true)
  end
end
