# frozen_string_literal: true

RSpec.describe Documentation::AiAgentTools do
  it "returns an empty page for an offset greater than Ruby's index range" do
    SiteSetting.documentation_enabled = true
    SiteSetting.documentation_index_editor = true
    category = Fabricate(:category)
    requester = Fabricate(:admin)
    tool =
      described_class::ReadDocumentationIndex.new(
        { category_id: category.id, offset: 1 << 70 },
        bot_user: Discourse.system_user,
        llm: DiscourseAi::Completions::Llm.proxy(Fabricate(:llm_model)),
        context: DiscourseAi::Agents::BotContext.new(user: requester),
      )

    expect(tool.invoke).to eq(entries: [], next_offset: nil)
    SiteSetting.documentation_enabled = false
    expect(tool.invoke).to include(status: "error")
  end

  it "offers saved Documentation tools only while the index editor is enabled" do
    SiteSetting.documentation_enabled = true
    tools = [
      described_class::ReadDocumentationIndex,
      described_class::ListUnindexedDocumentationTopics,
      described_class::EditDocumentationIndex,
    ]
    saved_tools = tools.map { |tool| [tool.to_s.demodulize, {}, tool == tools.first] }
    agent = Fabricate(:ai_agent, tools: saved_tools).class_instance.new
    bot = DiscourseAi::Agents::Bot.new(Discourse.system_user, agent, Fabricate(:llm_model))
    context = DiscourseAi::Agents::BotContext.new

    SiteSetting.documentation_index_editor = false
    expect(DiscourseAi::Agents::Agent.all_available_tools & tools).to be_empty
    prompt = agent.craft_prompt(context)
    bot.force_tool_if_needed(prompt, context)
    expect(prompt.tools).to be_empty
    expect(prompt.tool_choice).to be_nil

    SiteSetting.documentation_index_editor = true
    prompt = agent.craft_prompt(context)
    bot.force_tool_if_needed(prompt, context)
    expect(prompt.tools.map(&:name)).to match_array(tools.map(&:name))
    expect(prompt.tool_choice).to eq(tools.first.name)
  end
end
