# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::ListWebhooks do
  fab!(:admin)
  fab!(:user)
  fab!(:web_hook) { Fabricate(:web_hook, secret: "very-secret-value") }
  fab!(:web_hook_event) { Fabricate(:web_hook_event, web_hook:, payload: '{"raw":"private"}') }

  def tool(klass, user, parameters = {})
    klass.new(
      parameters,
      bot_user: Discourse.system_user,
      llm: nil,
      context: DiscourseAi::Agents::BotContext.new(user:),
    )
  end

  it "reads webhooks and their deliveries, without bodies or secrets, for administrators only" do
    get_webhook = DiscourseAi::Agents::Tools::GetWebhook
    deliveries = DiscourseAi::Agents::Tools::ListWebhookDeliveries

    expect([described_class, get_webhook, deliveries].map(&:name)).to eq(
      %w[discourse_list_webhooks discourse_get_webhook discourse_list_webhook_events],
    )
    expect(tool(described_class, admin).invoke[:webhooks].pluck(:id)).to eq([web_hook.id])
    webhook = tool(get_webhook, admin, { webhook_id: web_hook.id }).invoke
    expect(webhook[:webhook]).to include(id: web_hook.id)
    expect(webhook.to_s).not_to include(web_hook.secret)

    delivery = tool(deliveries, admin, { webhook_id: web_hook.id }).invoke[:events].sole
    expect(delivery).to include(id: web_hook_event.id)
    expect(delivery.to_s).not_to include("private")
    expect(
      tool(deliveries, admin, { webhook_id: web_hook.id, include_content: true }).invoke[:status],
    ).to eq("error")
    # without a caller's permission block, the shared operation leaves bodies out
    expect(
      deliveries
        .mcp_tool
        .implementation
        .list!({ "webhook_id" => web_hook.id, "include_content" => true }, guardian: admin.guardian)
        .to_s,
    ).not_to include("private")

    member = DiscourseAi::Agents::BotContext.new(user:)
    expect(described_class.available_for_context?(member)).to eq(false)
    expect(tool(described_class, user).invoke).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.webhooks.errors.not_allowed"),
    )
  end
end
