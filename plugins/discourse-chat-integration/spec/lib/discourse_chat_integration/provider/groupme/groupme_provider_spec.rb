# frozen_string_literal: true

RSpec.describe DiscourseChatIntegration::Provider::GroupmeProvider do
  let(:post) { Fabricate(:post) }

  it "classifies bot IDs as a secret setting" do
    expect(SiteSetting.secret_settings).to include(:chat_integration_groupme_bot_ids)
  end

  it "filters bot IDs from single and bulk setting parameters" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    value = "example-bot-id"

    expect(filter.filter("chat_integration_groupme_bot_ids" => value)).to eq(
      "chat_integration_groupme_bot_ids" => "[FILTERED]",
    )
    expect(
      filter.filter(
        "settings" => {
          "chat_integration_groupme_bot_ids" => {
            "value" => value,
            "backfill" => false,
          },
        },
      ),
    ).to eq("settings" => { "chat_integration_groupme_bot_ids" => "[FILTERED]" })
  end

  describe ".trigger_notifications" do
    before do
      SiteSetting.chat_integration_groupme_enabled = true
      SiteSetting.chat_integration_groupme_bot_ids = "1a2b3c4d5e6f7g"
      SiteSetting.chat_integration_groupme_instance_names = "my instance"
    end

    let(:chan1) do
      DiscourseChatIntegration::Channel.create!(
        provider: "groupme",
        data: {
          groupme_instance_name: "my instance",
        },
      )
    end

    it "sends a request" do
      stub1 = stub_request(:post, "https://api.groupme.com/v3/bots/post").to_return(status: 200)
      described_class.trigger_notification(post, chan1, nil)
      expect(stub1).to have_been_requested.once
    end

    it "handles errors correctly" do
      stub1 =
        stub_request(:post, "https://api.groupme.com/v3/bots/post").to_return(
          status: 404,
          body: "{ \"error\": \"Not Found\"}",
        )
      expect(stub1).to have_been_requested.times(0)
      expect { described_class.trigger_notification(post, chan1, nil) }.to raise_exception(
        DiscourseChatIntegration::ProviderError,
      ) do |error|
        expect(error.info).to eq(
          error_key: "chat_integration.provider.groupme.errors.not_found",
          groupme_name: "my instance",
          response_code: "404",
          success_rate: "0/1",
        )
      end
      expect(stub1).to have_been_requested.once
    end
  end

  describe ".get_channel_by_name" do
    it "returns the right channel" do
      expected =
        DiscourseChatIntegration::Channel.create!(
          provider: "groupme",
          data: {
            groupme_instance_name: "my instance",
          },
        )
      expect(described_class.get_channel_by_name("my instance")).to eq(expected)
    end
  end
end
