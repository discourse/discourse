# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::CreateTagGroup do
  fab!(:moderator)
  fab!(:approver, :moderator)
  fab!(:user)
  fab!(:ai_agent)
  fab!(:tag) { Fabricate(:tag, name: "猫-tag") }
  fab!(:tag_group) { Fabricate(:tag_group, name: "Existing Group", tags: [tag]) }

  let(:create_tool) { DiscourseAi::Agents::Tools::CreateTagGroup }
  let(:update_tool) { DiscourseAi::Agents::Tools::UpdateTagGroup }
  let(:delete_tool) { DiscourseAi::Agents::Tools::DeleteTagGroup }

  before { SiteSetting.tagging_enabled = true }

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
      reviewable_by_moderator: true,
    )
  end

  it "rejects invalid or unauthorized writes before they reach a reviewer" do
    expect([create_tool.name, update_tool.name, delete_tool.name]).to eq(
      %w[discourse_create_tag_group discourse_update_tag_group discourse_delete_tag_group],
    )
    expect([create_tool, update_tool, delete_tool].map(&:mandatory_approval?)).to all(eq(true))
    expect(delete_tool.signature.dig(:json_schema, "properties").keys).to eq(%w[tag_group_id])

    other_group = Fabricate(:tag_group, name: "Other Group")
    public_context =
      DiscourseAi::Agents::BotContext.new(user: moderator, topic: Fabricate(:topic), messages: [])
    public_call =
      create_tool.new(
        { name: "Public" },
        bot_user: Discourse.system_user,
        llm: nil,
        context: public_context,
      )

    rejected = [
      public_call,
      tool(create_tool, user, { name: "Member Group" }),
      tool(create_tool, moderator, { name: "Existing Group" }),
      tool(create_tool, moderator, { name: "Needs Confirm", tags: [{ name: "new-tag" }] }),
      tool(update_tool, moderator, { tag_group_id: tag_group.id }),
      tool(update_tool, moderator, { tag_group_id: tag_group.id, name: other_group.name.downcase }),
      tool(update_tool, moderator, { tag_group_id: tag_group.id + 999, name: "Missing" }),
      tool(delete_tool, moderator, { tag_group_id: tag_group.id + 999 }),
    ]

    expect(create_tool.available_for_context?(public_context)).to eq(false)
    expect(rejected.map { it.validation_error&.dig(:status) }).to all(eq("error"))
    expect(Tag.exists?(name: "new-tag")).to eq(false)
    expect(
      tool(
        update_tool,
        moderator,
        { tag_group_id: tag_group.id, name: "existing group" },
      ).validation_error,
    ).to be_nil

    SiteSetting.tagging_enabled = false
    expect(create_tool.available_for_context?(private_conversation_context(moderator))).to eq(false)
    expect(tool(create_tool, moderator, { name: "Off" }).validation_error).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.tag_groups.errors.unavailable"),
    )
  end

  it "creates, updates, and deletes a tag group once approved, and refuses unapproved or replayed calls" do
    expect(tool(create_tool, moderator, { name: "Direct" }).invoke).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.mcp_tool.approval_required"),
    )
    expect(TagGroup.exists?(name: "Direct")).to eq(false)

    create_review = approval(create_tool.name, { name: "猫 Group", tags: [{ id: tag.id }] })
    create_review.perform(approver, :approve)
    created = TagGroup.find_by!(name: "猫 Group")
    expect(created.tags).to contain_exactly(tag)

    preview = tool(update_tool, moderator, { tag_group_id: created.id, name: "猫 Renamed" })
    expect(preview.approval_parameters).to include(
      { label: "tag group", value: "猫 Group" },
      { label: "name", value: "猫 Renamed" },
    )

    update_review = approval(update_tool.name, { tag_group_id: created.id, name: "猫 Renamed" })
    update_review.perform(approver, :approve)
    expect(created.reload.name).to eq("猫 Renamed")

    delete_review = approval(delete_tool.name, { tag_group_id: created.id })
    mismatched =
      tool(delete_tool, approver, { tag_group_id: tag_group.id }, reviewable_id: delete_review.id)
    expect(mismatched.invoke).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.mcp_tool.approval_required"),
    )

    delete_review.perform(approver, :approve)
    expect(TagGroup.exists?(id: created.id)).to eq(false)

    # replaying an already-approved reviewable is refused
    replay =
      tool(delete_tool, approver, { tag_group_id: created.id }, reviewable_id: delete_review.id)
    expect(replay.invoke).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.mcp_tool.approval_required"),
    )
    expect(TagGroup.exists?(id: tag_group.id)).to eq(true)
  end
end
