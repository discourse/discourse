# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::GetReport do
  fab!(:moderator)
  fab!(:user)

  before { enable_current_plugin }

  def tool_for(user, parameters)
    described_class.new(
      parameters,
      bot_user: Discourse.system_user,
      llm: nil,
      context: private_conversation_context(user),
    )
  end

  it "reads a report for staff, but not reports that can show personal messages" do
    Fabricate(:topic, created_at: 1.day.ago)

    expect(described_class.name).to eq("discourse_get_report")
    expect(described_class.available_for_context?(private_conversation_context(moderator))).to eq(
      true,
    )
    expect(tool_for(moderator, { report_type: "topics" }).invoke[:report]).to include(
      "type" => "topics",
    )
    expect(tool_for(Fabricate(:admin), { report_type: "topic_view_stats" }).invoke).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.get_report.errors.private_message_report"),
    )

    expect(described_class.available_for_context?(private_conversation_context(user))).to eq(false)
    expect(tool_for(user, { report_type: "topics" }).invoke).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.get_report.errors.not_allowed"),
    )
  end

  it "sends the model a schema without keywords some providers reject, but still checks them" do
    schema_json = described_class.signature[:json_schema].to_json
    expect(schema_json).not_to include('"not"', '"propertyNames"')

    long_filter = { report_type: "topics", filters: { ("x" * 101) => "1" } }
    result = tool_for(moderator, long_filter).invoke
    expect(result[:status]).to eq("error")
    expect(result[:error]).to start_with(
      I18n.t("discourse_ai.ai_bot.mcp_tool.invalid_arguments", problems: "").strip,
    )
  end
end
