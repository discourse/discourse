# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::Tools::WebhookWriteTool do
  fab!(:admin)
  fab!(:private_topic) do
    Fabricate(:private_message_topic, user: admin, recipient: Discourse.system_user)
  end

  it "rejects a destination with a query when validating an approval" do
    tool =
      DiscourseAi::Agents::Tools::CreateWebhook.new(
        {
          payload_url: "https://example.com/hooks?key=test",
          content_type: "application/json",
          event_type_ids: [WebHookEventType::TYPES[:post_created]],
          confirm_external_delivery: true,
        },
        context: DiscourseAi::Agents::BotContext.new(user: admin, topic: private_topic),
        bot_user: Discourse.system_user,
        llm: nil,
      )

    expect(tool.validation_error).to include(
      error: I18n.t("mcp.errors.webhook_invalid_destination"),
    )
  end
end
