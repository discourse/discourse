# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::Tools::RepositoryReadTool do
  fab!(:user)
  fab!(:topic) { Fabricate(:private_message_topic, user:, recipient: Discourse.system_user) }

  it "checks repository access before interpreting the requested source mode" do
    tool =
      DiscourseAi::Agents::Tools::ReadSource.new(
        { path: "app/models/topic.rb", mode: "working_tree" },
        bot_user: Discourse.system_user,
        llm: DiscourseAi::Agents::WorkflowTool::TOKEN_BUDGET,
        context: DiscourseAi::Agents::BotContext.new(user:, topic:),
        agent_options: {
          read_private: true,
        },
      )

    expect(tool.invoke).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.forum_read.repository_access_required"),
    )
  end
end
