# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::Tools::CloseTopic do
  fab!(:llm_model)
  fab!(:bot_user, :admin)
  let(:llm) { DiscourseAi::Completions::Llm.proxy(llm_model) }
  fab!(:topic)

  include_context "with AI bot enabled"

  def tool(params = nil, **kwargs)
    params ||= kwargs
    described_class.new(params, bot_user: bot_user, llm: llm, context: context)
  end

  let(:context) { DiscourseAi::Agents::BotContext.new }

  it "previews both directions with the topic title and explicit states" do
    target = topic
    target.update!(closed: false)
    action_tool = tool(topic_id: target.id, closed: true, reason: "Testing")
    title = Nokogiri::HTML5.fragment(Chat::Message.cook(action_tool.approval_title))
    expect(title.at_css("a").text).to eq(target.title)
    expect(title.at_css("a")["href"]).to eq(target.url)
    expect(action_tool.approval_changes).to eq(
      [{ label: "Changing status:", before: "Open", after: "Closed" }],
    )
    expect(action_tool.approval_parameters).to be_empty
    expect(target.reload.closed).to eq(false)

    target.update!(closed: true)
    expect(tool(topic_id: target.id, closed: false, reason: "Testing").approval_changes).to eq(
      [{ label: "Changing status:", before: "Closed", after: "Open" }],
    )
  end

  it "falls back to the generic preview when the requester cannot see the topic" do
    private_topic = Fabricate(:topic, category: Fabricate(:private_category, group: Group[:staff]))
    requester_context = DiscourseAi::Agents::BotContext.new(user: Fabricate(:user))
    action_tool =
      described_class.new(
        { topic_id: private_topic.id, closed: true, reason: "Testing" },
        bot_user: bot_user,
        llm: llm,
        context: requester_context,
      )

    expect(action_tool.approval_title).to eq(action_tool.summary)
    expect(action_tool.approval_changes).to be_empty
  end

  it "closes the topic when closed is true" do
    expect(described_class.name).to eq("discourse_set_topic_closed")
    expect(described_class::LEGACY_NAME).to eq("close_topic")

    result = tool(topic_id: topic.id, closed: true, reason: "Off-topic discussion").invoke

    expect(result[:status]).to eq("success")
    expect(topic.reload.closed).to eq(true)
  end

  it "refuses private messages before and during execution" do
    pm = Fabricate(:private_message_topic, user: bot_user)
    pm_tool = tool(topic_id: pm.id, closed: true, reason: "Should not close PM")

    expect(pm_tool.validation_error[:status]).to eq("error")
    expect(pm_tool.invoke[:status]).to eq("error")
    expect(pm.reload.closed).to eq(false)
  end

  it "rejects non-boolean closed values before and during execution" do
    string_tool = tool(topic_id: topic.id, closed: "false", reason: "Testing")
    missing_tool = tool(topic_id: topic.id, reason: "Testing")

    expect(string_tool.validation_error[:status]).to eq("error")
    expect(string_tool.invoke[:status]).to eq("error")
    expect(missing_tool.validation_error[:status]).to eq("error")
    expect(topic.reload.closed).to eq(false)
  end

  it "opens the topic when closed is false" do
    topic.update!(closed: true)

    result = tool(topic_id: topic.id, closed: false, reason: "Reopening for discussion").invoke

    expect(result[:status]).to eq("success")
    expect(topic.reload.closed).to eq(false)
  end

  it "preserves closed: false when parsed through an agent tool call" do
    topic.update!(closed: true)
    agent =
      AiAgent.create!(
        name: "CloseTopicTestAgent",
        description: "Test",
        system_prompt: "Test",
        tools: ["CloseTopic"],
        allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
      )
    tool_call =
      DiscourseAi::Completions::ToolCall.new(
        id: "reopen-1",
        name: described_class.name,
        parameters: {
          topic_id: topic.id,
          closed: false,
          reason: "Reopening through agent",
        },
      )

    parsed_tool = agent.class_instance.new.find_tool(tool_call, bot_user:, llm:, context:)
    expect(parsed_tool.invoke[:status]).to eq("success")
    expect(topic.reload.closed).to eq(false)
  end

  it "posts the reason as a small action when public_reason is true" do
    result =
      tool(
        topic_id: topic.id,
        closed: true,
        reason: "Off-topic discussion",
        public_reason: true,
      ).invoke

    expect(result[:status]).to eq("success")
    small_action = topic.ordered_posts.last
    expect(small_action.post_type).to eq(Post.types[:small_action])
    expect(small_action.raw).to eq("Off-topic discussion")
  end

  it "does not post the reason when public_reason is false" do
    result =
      tool(
        topic_id: topic.id,
        closed: true,
        reason: "Off-topic discussion",
        public_reason: false,
      ).invoke

    expect(result[:status]).to eq("success")
    small_action = topic.ordered_posts.last
    expect(small_action.raw).to be_blank
  end

  it "returns an error when topic is not found" do
    result = tool(topic_id: -1, closed: true, reason: "Test").invoke

    expect(result[:status]).to eq("error")
  end

  it "returns an error when reason is blank" do
    result = tool(topic_id: topic.id, closed: true, reason: " ").invoke

    expect(result[:status]).to eq("error")
  end

  it "returns an error when context user lacks permission" do
    regular_user = Fabricate(:user, trust_level: TrustLevel[0])
    ctx = DiscourseAi::Agents::BotContext.new(user: regular_user)
    t =
      described_class.new(
        { topic_id: topic.id, closed: true, reason: "test" },
        bot_user: bot_user,
        llm: llm,
        context: ctx,
      )
    result = t.invoke

    expect(result[:status]).to eq("error")
    expect(result[:error]).to include("not allowed")
  end
end
