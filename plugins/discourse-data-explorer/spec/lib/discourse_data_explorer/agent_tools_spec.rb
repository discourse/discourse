# frozen_string_literal: true

RSpec.describe DiscourseDataExplorer::AgentTools do
  fab!(:admin)
  fab!(:approver, :admin)
  fab!(:member, :user)
  fab!(:group)
  fab!(:ai_agent)
  fab!(:query) { Fabricate(:query, sql: "SELECT id FROM users ORDER BY id", user: admin) }

  before do
    SiteSetting.discourse_ai_enabled = true
    SiteSetting.data_explorer_enabled = true
    group.add(member)
    Fabricate(:query_group, query:, group:)
  end

  def tool(klass, user, parameters, reviewable_id: nil)
    # approval replays a write with no conversation
    context =
      if reviewable_id
        DiscourseAi::Agents::BotContext.new(user:, messages: [])
      else
        private_conversation_context(user)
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

  it "reads queries for admins and runs them, capped, for members of their groups" do
    get_query = described_class::GetQuery
    run_query = described_class::RunQuery
    stub_const(run_query, :MAX_ROWS, 1) do
      expect(tool(run_query, member, { id: query.id, limit: "ALL" }).invoke[:rows].size).to eq(1)
    end

    expect([get_query.name, run_query.name]).to eq(%w[discourse_get_query discourse_run_query])
    expect(tool(get_query, admin, { id: query.id }).invoke).to include(sql: query.sql)
    expect(tool(get_query, member, { id: query.id }).invoke[:status]).to eq("error")

    # query results are only for readers the query allows, not everyone in a public topic
    public_topic =
      DiscourseAi::Agents::BotContext.new(user: admin, topic: Fabricate(:topic), messages: [])
    expect([get_query, run_query].map { it.available_for_context?(public_topic) }).to eq(
      [false, false],
    )
  end

  it "rejects writes that can't succeed before they reach a reviewer" do
    create_query = described_class::CreateQuery
    update_query = described_class::UpdateQuery
    rejected = [
      tool(create_query, admin, { name: "No SQL" }),
      tool(create_query, admin, { name: "Bad", sql: "SELECT 1\u0000" }),
      tool(create_query, admin, { draft_token: "old", requester_id: admin.id }),
      tool(create_query, member, { name: "Member", sql: "SELECT 1" }),
      tool(update_query, admin, { id: query.id }),
      tool(described_class::DeleteQuery, admin, { id: query.id + 1 }),
    ]

    expect(rejected.map { it.validation_error&.dig(:status) }).to all(eq("error"))
    expect(tool(update_query, admin, { id: query.id, name: "Renamed" }).validation_error).to be_nil
  end

  it "updates and deletes a query once approved, and only once" do
    preview = tool(described_class::UpdateQuery, admin, { id: query.id, sql: "SELECT 2" })
    expect(preview.approval_parameters).to include(
      { label: "query", value: query.name },
      { label: "current sql", value: query.sql },
      { label: "sql", value: "SELECT 2" },
    )

    update = approval(described_class::UpdateQuery.name, { id: query.id, name: "Renamed" })
    delete = approval(described_class::DeleteQuery.name, { id: query.id })

    update.perform(approver, :approve)
    expect(query.reload.name).to eq("Renamed")

    delete.perform(approver, :approve)
    expect(query.reload.hidden).to eq(true)

    query.update!(hidden: false)
    replay =
      tool(described_class::DeleteQuery, approver, { id: query.id }, reviewable_id: delete.id)
    expect(replay.invoke).to include(status: "error")
    expect(query.reload.hidden).to eq(false)
  end

  it "leaves an approval pending when authoring is denied or it was queued by the old tool" do
    legacy = approval("create_data_explorer_query", { draft_token: "old", requester_id: admin.id })
    expect { legacy.perform(approver, :approve) }.to raise_error(
      Discourse::InvalidAccess,
    ) do |error|
      expect(error.custom_message_params[:error]).to eq(
        I18n.t("discourse_data_explorer.agent_tools.legacy_request"),
      )
    end
    expect(legacy.reload).to be_pending

    reviewable = approval(described_class::DeleteQuery.name, { id: query.id })
    DiscourseAi::Agents::AdminAssistantAccess.stubs(:check).returns(
      DiscourseAi::Agents::AdminAssistantAccess::Result.new(allowed: false, message: nil),
    )

    expect { reviewable.perform(approver, :approve) }.to raise_error(Discourse::InvalidAccess)
    expect(reviewable.reload).to be_pending
    expect(query.reload.hidden).to eq(false)
  end
end
