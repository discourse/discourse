# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::AdminAssistant do
  fab!(:admin)
  fab!(:approver, :admin)
  fab!(:llm_model)
  fab!(:admin_assistant) do
    load Rails.root.join("plugins/discourse-ai/db/fixtures/agents/603_ai_agents.rb") # rubocop:disable Discourse/Plugins/UseRequireRelative
    AiAgent.find(DiscourseAi::Agents::Agent.system_agents[described_class])
  end

  let(:query) do
    {
      name: "Recent users",
      description: "Lists recent users",
      sql: "SELECT id AS user_id FROM users",
    }
  end

  before do
    enable_current_plugin
    SiteSetting.discourse_ai_enabled = true
    SiteSetting.data_explorer_enabled = true
    DiscourseDataExplorer::AdminAssistant::Capability.stubs(:status).returns(:available)
    DiscourseDataExplorer::QueryGeneration.stubs(:call).returns(query)
  end

  it "generates a query, queues the save for admins to approve, and saves it when approved" do
    generate =
      DiscourseAi::Completions::ToolCall.new(
        id: "generate",
        name: "generate_data_explorer_query",
        parameters: {
          description: "Recent users",
        },
      )
    create =
      DiscourseAi::Completions::ToolCall.new(
        id: "create",
        name: "discourse_create_query",
        parameters: query,
      )
    context =
      DiscourseAi::Agents::BotContext.new(
        user: admin,
        messages: [{ type: :user, content: "Make me a recent users report" }],
      )

    DiscourseAi::Completions::Llm.with_prepared_responses([[generate], [create]]) do
      DiscourseAi::Agents::Bot
        .as(admin, agent: admin_assistant.class_instance.new, model: llm_model)
        .reply(context) { |_partial| }
    end

    reviewable = ReviewableAiToolAction.sole
    expect(reviewable.target.tool_parameters).to eq(query.stringify_keys)
    expect(DiscourseDataExplorer::Query.where(name: query[:name])).to be_empty
    expect(Reviewable.viewable_by(Fabricate(:moderator))).not_to include(reviewable)

    reviewable.perform(approver, :approve)
    expect(DiscourseDataExplorer::Query.find_by(name: query[:name])).to have_attributes(
      **query,
      user_id: approver.id,
    )
  end
end
