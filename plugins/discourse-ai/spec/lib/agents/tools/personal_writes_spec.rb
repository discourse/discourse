# frozen_string_literal: true

describe DiscourseAi::Agents::Tools do
  fab!(:user)

  before { enable_current_plugin }

  def invoke(tool_class, params, context: private_conversation_context(user))
    tool_class.new(params, bot_user: Discourse.system_user, llm: nil, context:).invoke
  end

  it "saves and deletes the requester's own drafts while blocking personal message drafts" do
    save_tool = DiscourseAi::Agents::Tools::SaveDraft
    delete_tool = DiscourseAi::Agents::Tools::DeleteDraft

    expect(save_tool.signature.dig(:json_schema, "properties", "action", "enum")).not_to include(
      "privateMessage",
    )

    saved = invoke(save_tool, { draft_key: Draft::NEW_TOPIC, title: "Hello", reply: "Draft body" })
    expect(saved).to include(draft_key: Draft::NEW_TOPIC, saved: true)
    expect(Draft.get(user, Draft::NEW_TOPIC, saved[:sequence])).to include("Draft body")

    # omitting sequence must not silently overwrite an existing first draft at sequence 0
    expect(invoke(save_tool, { draft_key: Draft::NEW_TOPIC, reply: "Overwrite" })).to eq(
      status: "error",
      error: I18n.t("mcp.errors.draft_sequence_conflict"),
    )
    expect(Draft.get(user, Draft::NEW_TOPIC, saved[:sequence])).to include("Draft body")

    replaced =
      invoke(
        save_tool,
        { draft_key: Draft::NEW_TOPIC, sequence: saved[:sequence], reply: "Updated body" },
      )
    expect(replaced).to include(draft_key: Draft::NEW_TOPIC, saved: true)
    expect(Draft.get(user, Draft::NEW_TOPIC, replaced[:sequence])).to include("Updated body")

    deleted = invoke(delete_tool, { draft_key: Draft::NEW_TOPIC, sequence: replaced[:sequence] })
    expect(deleted).to eq(draft_key: Draft::NEW_TOPIC, deleted: true)
    expect(Draft.exists?(user_id: user.id, draft_key: Draft::NEW_TOPIC)).to eq(false)

    # invisible PM topic key must not reveal that the topic is a PM
    other_pm_key = "topic_#{Fabricate(:private_message_topic).id}"
    expect(invoke(save_tool, { draft_key: other_pm_key, reply: "Probe" })).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.save_draft.errors.topic_not_accessible"),
    )
    expect(invoke(delete_tool, { draft_key: other_pm_key, sequence: 0 })).to eq(
      draft_key: other_pm_key,
      deleted: true,
    )

    # requester's own PM draft is refused on both save and delete
    own_pm = Fabricate(:private_message_topic, user:)
    own_pm_key = "topic_#{own_pm.id}"
    expect(invoke(save_tool, { draft_key: own_pm_key, reply: "PM reply" })).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.get_draft.errors.private_message_draft"),
    )
    Draft.set(user, own_pm_key, 0, { reply: "Existing PM draft" }.to_json)
    expect(invoke(delete_tool, { draft_key: own_pm_key, sequence: 0 })).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.get_draft.errors.private_message_draft"),
    )
    expect(Draft.exists?(user_id: user.id, draft_key: own_pm_key)).to eq(true)
  end

  it "uploads a file for the requester and enforces avatar restrictions" do
    upload_tool = DiscourseAi::Agents::Tools::UploadFile
    expect(upload_tool.signature.dig(:json_schema, "properties")).not_to have_key("user_id")

    image_data = Base64.strict_encode64(file_from_fixtures("smallest.png").read)
    result = invoke(upload_tool, { upload_type: "composer", image_data:, filename: "tiny.png" })
    expect(result).to include(original_filename: "tiny.png", extension: "png")
    expect(Upload.exists?(id: result[:id], user_id: user.id)).to eq(true)

    SiteSetting.discourse_connect_overrides_avatar = true
    blocked = invoke(upload_tool, { upload_type: "avatar", image_data:, filename: "avatar.png" })
    expect(blocked).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.personal_writes.errors.not_allowed"),
    )
  end

  it "updates the requester's own profile and sets or clears their status" do
    update_tool = DiscourseAi::Agents::Tools::UpdateUser
    status_tool = DiscourseAi::Agents::Tools::SetUserStatus

    expect(update_tool.signature.dig(:json_schema, "properties")).not_to have_key("username")
    updated = invoke(update_tool, { bio_raw: "Updated bio", location: "Sydney" })
    expect(updated).to include(success: true, username: user.username)
    expect(user.user_profile.reload.bio_raw).to eq("Updated bio")

    other_upload = Fabricate(:upload, user: Fabricate(:user))
    expect(invoke(update_tool, { upload_id: other_upload.id })).to include(status: "error")

    SiteSetting.enable_user_status = false
    expect(status_tool.available_on_site?).to eq(false)
    expect(status_tool.available_for_context?(private_conversation_context(user))).to eq(false)
    expect(invoke(status_tool, { description: "At lunch", emoji: "pizza" })).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.personal_writes.errors.not_allowed"),
    )

    SiteSetting.enable_user_status = true
    expect(status_tool.available_on_site?).to eq(true)
    expect(status_tool.available_for_context?(private_conversation_context(user))).to eq(true)
    expect(status_tool.signature[:json_schema]).not_to have_key("oneOf")
    expect(invoke(status_tool, {})).to include(status: "error")

    expect(invoke(status_tool, { description: "At lunch", emoji: "pizza" })).to eq(success: true)
    expect(user.reload.user_status.description).to eq("At lunch")

    expect(invoke(status_tool, { clear: true })).to eq(success: true)
    expect(user.reload.user_status).to be_nil
  end

  it "hides and refuses personal write tools outside private conversations" do
    public_context =
      DiscourseAi::Agents::BotContext.new(user:, topic: Fabricate(:topic, user:), messages: [])
    tools = [
      DiscourseAi::Agents::Tools::SaveDraft,
      DiscourseAi::Agents::Tools::DeleteDraft,
      DiscourseAi::Agents::Tools::UploadFile,
      DiscourseAi::Agents::Tools::UpdateUser,
      DiscourseAi::Agents::Tools::SetUserStatus,
    ]

    expect(tools.map { it.available_for_context?(public_context) }).to all(eq(false))
    expect(
      invoke(
        DiscourseAi::Agents::Tools::SaveDraft,
        { draft_key: Draft::NEW_TOPIC, reply: "x" },
        context: public_context,
      ),
    ).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.mcp_tool.private_conversation_required"),
    )
  end
end
