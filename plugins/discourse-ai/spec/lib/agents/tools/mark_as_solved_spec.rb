# frozen_string_literal: true

return unless defined?(::DiscourseSolved)

RSpec.describe DiscourseAi::Agents::Tools::MarkAsSolved do
  fab!(:llm_model)
  fab!(:bot_user, :admin)
  let(:llm) { DiscourseAi::Completions::Llm.proxy(llm_model) }
  fab!(:topic)
  fab!(:post) { Fabricate(:post, topic: topic) }
  fab!(:reply, :post) { Fabricate(:post, topic: topic) }
  fab!(:reply2, :post) { Fabricate(:post, topic: topic) }

  include_context "with AI bot enabled"

  before do
    SiteSetting.solved_enabled = true
    SiteSetting.allow_solved_on_all_topics = true
  end

  def tool(params = nil, **kwargs)
    params ||= kwargs
    described_class.new(params, bot_user: bot_user, llm: llm, context: context)
  end

  let(:context) { DiscourseAi::Agents::BotContext.new }

  it "previews marking, replacing, and removing a solution and links to the affected post" do
    solution_tool = tool(post_id: reply.id, solved: true, reason: "Testing")
    heading = Nokogiri::HTML5.fragment(Chat::Message.cook(solution_tool.approval_title))
    expect(heading.at_css("a")["href"]).to eq(topic.url)
    expect(solution_tool.approval_changes).to eq(
      [{ label: "Changing solution:", before: "No solution", after: "Post ##{reply.post_number}" }],
    )
    question = Nokogiri::HTML5.fragment(Chat::Message.cook(solution_tool.approval_question))
    expect(question.at_css("a")["href"]).to eq(reply.url)
    expect(solution_tool.approval_parameters).to be_empty
    expect(topic.reload.solved).to be_nil

    DiscourseSolved::AcceptAnswer.call!(
      params: {
        post_id: reply.id,
      },
      guardian: Discourse.system_user.guardian,
    )
    expect(tool(post_id: reply.id, solved: false, reason: "Testing").approval_changes).to eq(
      [{ label: "Changing solution:", before: "Post ##{reply.post_number}", after: "No solution" }],
    )
    expect(tool(post_id: reply2.id, solved: true, reason: "Testing").approval_changes).to eq(
      [
        {
          label: "Changing solution:",
          before: "Post ##{reply.post_number}",
          after: "Post ##{reply2.post_number}",
        },
      ],
    )
    SiteSetting.solved_allow_multiple_solutions = true
    expect(tool(post_id: reply2.id, solved: true, reason: "Testing").approval_changes).to eq(
      [
        {
          label: "Changing solution:",
          before: "Post ##{reply.post_number}",
          after: "Post ##{reply.post_number}, Post ##{reply2.post_number}",
        },
      ],
    )
  end

  it "marks a post as the accepted solution" do
    expect(described_class.name).to eq("discourse_solved_solution_set")
    expect(AiToolAction.new(tool_name: "mark_as_solved").tool_class).to eq(described_class)

    result = tool(post_id: reply.id, solved: true, reason: "This answers the question").invoke

    expect(result[:status]).to eq("success")
    expect(topic.reload.solved).to be_present
    expect(topic.topic_answers[0].post).to eq(reply)
  end

  it "checks availability and refuses personal message posts including deleted PMs" do
    expect(described_class.available_for_context?(context)).to eq(true)
    SiteSetting.solved_enabled = false
    expect(described_class.available_for_context?(context)).to eq(false)
    SiteSetting.solved_enabled = true

    pm_topic = Fabricate(:private_message_topic, user: bot_user)
    pm_reply = Fabricate(:post, topic: pm_topic, user: bot_user)
    expect(tool(post_id: pm_reply.id, solved: true, reason: "Private").validation_error).to eq(
      status: "error",
      error: I18n.t("mcp.errors.post_not_found"),
    )
    expect(tool(post_id: pm_reply.id, solved: true, reason: "Private").invoke).to eq(
      status: "error",
      error: I18n.t("mcp.errors.post_not_found"),
    )

    pm_topic.trash!(bot_user)
    expect(tool(post_id: pm_reply.id, solved: true, reason: "Deleted private").invoke).to eq(
      status: "error",
      error: I18n.t("mcp.errors.post_not_found"),
    )

    DiscourseSolved::AcceptAnswer.call!(params: { post_id: reply.id }, guardian: bot_user.guardian)
    reply.trash!(bot_user)
    expect(tool(post_id: reply.id, solved: false, reason: "Remove deleted solution").invoke).to eq(
      status: "success",
      message: I18n.t("discourse_ai.ai_bot.mark_as_solved.success"),
    )
    expect(topic.reload.solved).to be_nil

    allow(described_class).to receive(:mcp_tool).and_return(nil)
    expect(described_class.name).to eq("discourse_solved_solution_set")
    expect(described_class.available_for_context?(context)).to eq(false)
  end

  it "unmarks existing solution when accepting another one" do
    result = tool(post_id: reply.id, solved: true, reason: "This answers the question").invoke
    expect(result[:status]).to eq("success")
    expect(topic.reload.solved).to be_present
    expect(topic.topic_answers.length).to eq(1)
    expect(topic.topic_answers[0].post).to eq(reply)

    result = tool(post_id: reply2.id, solved: true, reason: "This answers the question").invoke
    expect(result[:status]).to eq("success")
    expect(topic.reload.solved).to be_present
    expect(topic.topic_answers.length).to eq(1)
    expect(topic.topic_answers[0].post).to eq(reply2)
  end

  it "unmarks a post as the accepted solution" do
    DiscourseSolved::AcceptAnswer.call!(
      params: {
        post_id: reply.id,
      },
      guardian: Guardian.new(Discourse.system_user),
    )

    result = tool(post_id: reply.id, solved: false, reason: "Not the right answer").invoke

    expect(result[:status]).to eq("success")
    expect(topic.reload.solved).to be_nil
  end

  it "returns an error when reason is blank" do
    result = tool(post_id: reply.id, solved: true, reason: " ").invoke

    expect(result[:status]).to eq("error")
  end

  it "respects context user permissions via guardian" do
    return unless defined?(::DiscourseSolved)

    regular_user = Fabricate(:user, trust_level: TrustLevel[0])
    ctx = DiscourseAi::Agents::BotContext.new(user: regular_user)
    t =
      described_class.new(
        { post_id: reply.id, solved: true, reason: "test" },
        bot_user: bot_user,
        llm: llm,
        context: ctx,
      )
    result = t.invoke

    expect(result[:status]).to eq("error")
  end

  describe "with multiple solutions enabled" do
    before { SiteSetting.solved_allow_multiple_solutions = true }

    it "can accept/unaccept multiple solutions" do
      result = tool(post_id: reply.id, solved: true, reason: "This answers the question").invoke
      expect(result[:status]).to eq("success")
      expect(topic.reload.solved).to be_present
      expect(topic.topic_answers.length).to eq(1)
      expect(topic.topic_answers[0].post).to eq(reply)

      result = tool(post_id: reply2.id, solved: true, reason: "This answers the question").invoke
      expect(result[:status]).to eq("success")
      expect(topic.reload.solved).to be_present
      expect(topic.topic_answers.length).to eq(2)
      expect(topic.topic_answers[0].post).to eq(reply)
      expect(topic.topic_answers[1].post).to eq(reply2)

      result = tool(post_id: reply.id, solved: false, reason: "Not the right answer").invoke
      expect(result[:status]).to eq("success")
      expect(topic.reload.solved).to be_present
      expect(topic.topic_answers.length).to eq(1)
      expect(topic.topic_answers[0].post).to eq(reply2)

      result = tool(post_id: reply2.id, solved: false, reason: "Not the right answer").invoke
      expect(result[:status]).to eq("success")
      expect(topic.reload.solved).to be_nil
    end
  end
end
