# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::CreateWebhook do
  fab!(:admin)
  fab!(:approver, :admin)
  fab!(:moderator)
  fab!(:ai_agent)
  fab!(:event_type) { WebHookEventType.find_by!(name: "post_created") }
  fab!(:web_hook) do
    Fabricate(
      :web_hook,
      payload_url: "https://hooks.example.test/secret-path?token=topsecret",
      secret: "existing-secret-value",
      active: false,
      web_hook_event_types: [event_type],
    )
  end

  let(:create_tool) { DiscourseAi::Agents::Tools::CreateWebhook }
  let(:update_tool) { DiscourseAi::Agents::Tools::UpdateWebhook }
  let(:delete_tool) { DiscourseAi::Agents::Tools::DeleteWebhook }
  let(:ping_tool) { DiscourseAi::Agents::Tools::PingWebhook }
  let(:redeliver_tool) { DiscourseAi::Agents::Tools::RedeliverWebhookEvent }

  before { FinalDestination::SSRFDetector.stubs(:lookup_and_filter_ips).returns(["93.184.216.34"]) }

  def tool(klass, actor, parameters, reviewable_id: nil)
    context =
      if reviewable_id
        DiscourseAi::Agents::BotContext.new(user: actor, messages: [])
      else
        private_conversation_context(actor)
      end
    context.reviewable_id = reviewable_id
    klass.new(parameters, bot_user: Discourse.system_user, llm: nil, context:)
  end

  def approval(tool_name, parameters)
    action =
      AiToolAction.create!(
        tool_name:,
        tool_parameters: parameters,
        ai_agent:,
        bot_user_id: Discourse.system_user.id,
      )
    ReviewableAiToolAction.needs_review!(
      target: action,
      created_by: Discourse.system_user,
      reviewable_by_moderator: false,
    )
  end

  it "rejects invalid, non-admin, or public-topic webhook writes before approval" do
    all_tools = [create_tool, update_tool, delete_tool, ping_tool, redeliver_tool]
    expect(all_tools.map(&:name)).to eq(
      %w[
        discourse_create_webhook
        discourse_update_webhook
        discourse_delete_webhook
        discourse_ping_webhook
        discourse_redeliver_webhook_event
      ],
    )
    expect(all_tools.map(&:mandatory_approval?)).to all(eq(true))
    expect(all_tools.map(&:reviewable_by_moderator?)).to all(eq(false))
    expect(create_tool.signature.dig(:json_schema, "properties").keys).not_to include(
      "confirm_external_delivery",
      "confirm_activate",
    )

    ping_event =
      WebHookEvent.create!(
        web_hook:,
        status: 200,
        headers: { "X-Discourse-Event-Type" => "ping" }.to_json,
        payload: "{}",
      )
    public_context =
      DiscourseAi::Agents::BotContext.new(user: admin, topic: Fabricate(:topic), messages: [])
    public_call =
      create_tool.new(
        {
          payload_url: "https://hooks.example.test/public",
          content_type: "application/json",
          event_type_ids: [event_type.id],
        },
        bot_user: Discourse.system_user,
        llm: nil,
        context: public_context,
      )

    rejected = [
      public_call,
      tool(
        create_tool,
        moderator,
        {
          payload_url: "https://hooks.example.test/mod",
          content_type: "application/json",
          event_type_ids: [event_type.id],
        },
      ),
      tool(
        create_tool,
        admin,
        {
          payload_url: "https://hooks.example.test/short",
          content_type: "application/json",
          secret: "too-short",
          event_type_ids: [event_type.id],
        },
      ),
      tool(update_tool, admin, { webhook_id: web_hook.id, active: false }),
      tool(delete_tool, admin, { webhook_id: web_hook.id + 999 }),
      tool(redeliver_tool, admin, { webhook_id: web_hook.id, event_id: ping_event.id }),
    ]

    expect(create_tool.available_for_context?(public_context)).to eq(false)
    expect(create_tool.available_for_context?(private_conversation_context(moderator))).to eq(false)
    expect(rejected.map { it.validation_error&.dig(:status) }).to all(eq("error"))

    # validation_error must not mutate HABTM join rows before approval
    category = Fabricate(:category)
    web_hook.update!(category_ids: [category.id])
    expect(
      tool(update_tool, admin, { webhook_id: web_hook.id, category_ids: [] }).validation_error,
    ).to be_nil
    # failed update inside an outer transaction rolls back its savepoint instead of leaving partial writes
    original_event_type_ids = web_hook.web_hook_event_type_ids
    WebHook.transaction do
      expect do
        DiscourseMcp::Tools::UpdateWebhook.update!(
          { "webhook_id" => web_hook.id, "category_ids" => [], "event_type_ids" => [] },
          guardian: admin.guardian,
          require_confirmation: false,
        )
      end.to raise_error(DiscourseMcp::ToolError)
    end
    expect(web_hook.reload.category_ids).to eq([category.id])
    expect(web_hook.web_hook_event_type_ids).to eq(original_event_type_ids)
  end

  it "masks secrets in approval previews and runs approved create, update, ping, redeliver, and delete" do
    preview =
      tool(
        update_tool,
        admin,
        {
          webhook_id: web_hook.id,
          payload_url: "https://hooks.example.test/updated?token=newsecret",
          secret: "brand-new-secret-123",
          active: true,
        },
      )
    expect(preview.approval_parameters).to include(
      { label: "destination", value: "https://hooks.example.test" },
      { label: "payload_url", value: "https://hooks.example.test/[FILTERED]" },
      { label: "secret", value: "[FILTERED]" },
      { label: "active", value: "true" },
    )
    expect(preview.approval_parameters.to_s).not_to include(
      "brand-new-secret-123",
      "topsecret",
      "newsecret",
    )
    expect(preview.redacted_parameters).to include(
      payload_url: "https://hooks.example.test/[FILTERED]",
      secret: "[FILTERED]",
    )

    create_review =
      approval(
        create_tool.name,
        {
          payload_url: "https://hooks.example.test/new?token=createtoken",
          content_type: "application/json",
          secret: "signing-secret-value-123",
          event_type_ids: [event_type.id],
        },
      )
    expect(Reviewable.viewable_by(moderator).exists?(id: create_review.id)).to eq(false)
    serialized =
      ReviewableAiToolActionSerializer.new(
        create_review,
        scope: Guardian.new(admin),
        root: false,
      ).as_json
    expect(serialized[:tool_parameters]["secret"]).to eq("[FILTERED]")
    expect(serialized[:tool_parameters]["payload_url"]).to eq(
      "https://hooks.example.test/[FILTERED]",
    )
    create_review.perform(approver, :approve)
    expect(create_review.target.reload.tool_parameters["secret"]).to eq("[FILTERED]")
    expect(create_review.target.tool_parameters["payload_url"]).to eq(
      "https://hooks.example.test/[FILTERED]",
    )
    resolved_serialized =
      ReviewableAiToolActionSerializer.new(
        create_review.reload,
        scope: Guardian.new(admin),
        root: false,
      ).as_json
    expect(resolved_serialized[:tool_parameters]["payload_url"]).to eq(
      "https://hooks.example.test/[FILTERED]",
    )
    created = WebHook.find_by!(payload_url: "https://hooks.example.test/new?token=createtoken")

    update_review = approval(update_tool.name, { webhook_id: created.id, active: true })
    update_review.perform(approver, :approve)
    expect(created.reload.active).to eq(true)

    ping_review = approval(ping_tool.name, { webhook_id: created.id })
    expect_enqueued_with(
      job: :emit_web_hook_event,
      args: {
        web_hook_id: created.id,
        event_type: "ping",
        event_name: "ping",
        expected_destination_fingerprint: created.destination_fingerprint,
      },
    ) { ping_review.perform(approver, :approve) }

    event =
      WebHookEvent.create!(
        web_hook: created,
        status: 500,
        headers: { "X-Discourse-Event-Type" => "post" }.to_json,
        payload: '{"post":{"id":1}}',
      )
    allow(WebHookEmitter).to receive(:new)

    redeliver_review = approval(redeliver_tool.name, { webhook_id: created.id, event_id: event.id })
    redeliver_review.perform(approver, :approve)
    expect(WebHookEmitter).not_to have_received(:new)
    expect(RedeliveringWebhookEvent.exists?(web_hook_event_id: event.id, processing: false)).to eq(
      true,
    )

    delete_review = approval(delete_tool.name, { webhook_id: created.id })
    delete_review.perform(approver, :approve)
    expect(WebHook.exists?(id: created.id)).to eq(false)
  end
end
