# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::Tools::ChangeTopicTags do
  fab!(:llm_model)
  fab!(:bot_user, :admin)
  let(:llm) { DiscourseAi::Completions::Llm.proxy(llm_model) }
  fab!(:post)
  fab!(:tag1, :tag) { Fabricate(:tag, name: "alpha") }
  fab!(:tag2, :tag) { Fabricate(:tag, name: "beta") }

  before do
    enable_current_plugin
    SiteSetting.ai_bot_enabled = true
    SiteSetting.tagging_enabled = true
  end

  def tool(params = nil, **kwargs)
    params ||= kwargs
    described_class.new(params, bot_user: bot_user, llm: llm, context: context)
  end

  let(:context) { DiscourseAi::Agents::BotContext.new }
  let(:topic) { post.topic }

  it "previews complete tag sets for append, replacement, and removal" do
    topic.tags << tag1
    tags_tool = tool(topic_id: topic.id, tags: ["Beta!"], reason: "Adding tag")
    title = Nokogiri::HTML5.fragment(Chat::Message.cook(tags_tool.approval_title))
    expect(title.at_css("a").text).to eq(topic.title)
    expect(title.at_css("a")["href"]).to eq(topic.url)
    expect(tags_tool.approval_changes).to eq(
      [{ label: "Changing tags:", before: "alpha", after: "alpha, beta" }],
    )
    expect(tags_tool.approval_parameters).to be_empty
    expect(
      tool(topic_id: topic.id, tags: ["beta"], replace: true, reason: "Retagging").approval_changes,
    ).to eq([{ label: "Changing tags:", before: "alpha", after: "beta" }])
    expect(
      tool(topic_id: topic.id, tags: [], replace: true, reason: "Removing").approval_changes,
    ).to eq([{ label: "Changing tags:", before: "alpha", after: "No tags" }])
    expect(topic.reload.tags.pluck(:name)).to eq(["alpha"])
  end

  it "sets tags on the topic" do
    result = tool(topic_id: topic.id, tags: %w[alpha beta], reason: "Adding relevant tags").invoke

    expect(result[:status]).to eq("success")
    expect(topic.reload.tags.pluck(:name)).to contain_exactly("alpha", "beta")
  end

  it "appends to existing tags by default" do
    topic.tags << tag1

    result = tool(topic_id: topic.id, tags: %w[beta], reason: "Adding tag").invoke

    expect(result[:status]).to eq("success")
    expect(topic.reload.tags.pluck(:name)).to contain_exactly("alpha", "beta")
  end

  it "replaces existing tags when replace is true" do
    topic.tags << tag1

    result = tool(topic_id: topic.id, tags: %w[beta], reason: "Retagging", replace: true).invoke

    expect(result[:status]).to eq("success")
    expect(topic.reload.tags.pluck(:name)).to contain_exactly("beta")
  end

  it "sets a public edit reason when public_edit_reason is true" do
    result =
      tool(
        topic_id: topic.id,
        tags: %w[alpha],
        reason: "Categorizing",
        public_edit_reason: true,
      ).invoke

    expect(result[:status]).to eq("success")
    expect(post.reload.edit_reason).to eq("Categorizing")
  end

  it "does not set a public edit reason by default" do
    result = tool(topic_id: topic.id, tags: %w[alpha], reason: "Categorizing").invoke

    expect(result[:status]).to eq("success")
    expect(post.reload.edit_reason).to be_nil
  end

  it "returns an error when topic is not found" do
    result = tool(topic_id: -1, tags: %w[alpha], reason: "Test").invoke

    expect(result[:status]).to eq("error")
  end

  it "returns an error when reason is blank" do
    result = tool(topic_id: topic.id, tags: %w[alpha], reason: " ").invoke

    expect(result[:status]).to eq("error")
  end

  it "returns an error when tagging is disabled" do
    SiteSetting.tagging_enabled = false

    result = tool(topic_id: topic.id, tags: %w[alpha], reason: "Test").invoke

    expect(result[:status]).to eq("error")
  end

  it "returns an error when context user lacks permission" do
    regular_user = Fabricate(:user, trust_level: TrustLevel[0])
    ctx = DiscourseAi::Agents::BotContext.new(user: regular_user)
    t =
      described_class.new(
        { topic_id: topic.id, tags: %w[alpha], reason: "test" },
        bot_user: bot_user,
        llm: llm,
        context: ctx,
      )
    result = t.invoke

    expect(result[:status]).to eq("error")
    expect(result[:error]).to include("not allowed")
  end

  it "checks new tags against the context user's tag permissions, not the bot's" do
    topic_owner = Fabricate(:user, trust_level: TrustLevel[1], refresh_auto_groups: true)
    topic.update!(user: topic_owner)
    ctx = DiscourseAi::Agents::BotContext.new(user: topic_owner)

    described_class.new(
      { topic_id: topic.id, tags: %w[brand-new-tag], reason: "test" },
      bot_user: bot_user,
      llm: llm,
      context: ctx,
    ).invoke

    expect(Tag.exists?(name: "brand-new-tag")).to eq(false)
    expect(topic.reload.tags).to be_empty
  end
end
