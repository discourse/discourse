# frozen_string_literal: true

RSpec.describe DiscourseReactions::AiAgentTools::TogglePostReaction do
  fab!(:user)
  fab!(:post)

  before do
    SiteSetting.discourse_ai_enabled = true
    SiteSetting.discourse_reactions_enabled = true
  end

  it "applies the approved reaction change and requires new approval when the state changes" do
    reaction = DiscourseReactions::Reaction.main_reaction_id
    parameters = { post_id: post.id, reaction: }
    context = DiscourseAi::Agents::BotContext.new(user:, post:)
    tool = described_class.new(parameters, context:, bot_user: Discourse.system_user, llm: nil)
    expect(tool.validation_error).to be_nil
    approval = tool.parameters_for_approval
    expect(approval[:operation]).to eq("add")

    context.reviewable_id = 1
    tool.parameters = approval
    expect(tool.invoke).to include(active: true)
    expect(tool.invoke).to include(
      error: I18n.t("discourse_reactions.ai_agent.reapproval_required"),
    )

    context.reviewable_id = nil
    tool.parameters = parameters
    expect(tool.validation_error).to be_nil
    approval = tool.parameters_for_approval
    expect(approval[:operation]).to eq("remove")

    context.reviewable_id = 2
    tool.parameters = approval
    expect(tool.invoke).to include(active: false)
  end
end
