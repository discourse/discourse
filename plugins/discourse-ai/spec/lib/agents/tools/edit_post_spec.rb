# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::Tools::EditPost do
  fab!(:llm_model)
  fab!(:bot_user, :admin)
  let(:llm) { DiscourseAi::Completions::Llm.proxy(llm_model) }
  fab!(:post) { Fabricate(:post, raw: "Original content") }

  include_context "with AI bot enabled"

  def tool(params = nil, **kwargs)
    params ||= kwargs
    described_class.new(params, bot_user: bot_user, llm: llm, context: context)
  end

  let(:context) { DiscourseAi::Agents::BotContext.new }

  it "previews content and title changes using the linked post and shared diff fields" do
    post.topic.update!(title: "A [draft] *topic*")
    post_tool =
      tool(
        post_id: post.id,
        raw: "<script>alert('test')</script>\nUpdated content",
        title: "New title",
        edit_reason: "Requested by admin",
      )
    heading = Nokogiri::HTML5.fragment(Chat::Message.cook(post_tool.approval_title))
    expect(heading.at_css("a").text).to eq("#{post.topic.title} · post ##{post.post_number}")
    expect(heading.at_css("a")["href"]).to eq(post.url)
    expect(post_tool.approval_changes).to eq(
      [
        {
          label: "Changing content:",
          before: post.raw,
          after: "<script>alert('test')</script>\nUpdated content",
        },
        { label: "Changing topic title:", before: post.topic.title, after: "New title" },
      ],
    )
    expect(post_tool.approval_parameters).to be_empty
    expect(post.reload.raw).to eq("Original content")
    expect(post.topic.reload.title).to eq("A [draft] *topic*")

    title_tool = tool(post_id: post.id, title: "Another title", edit_reason: "Testing")
    expect(title_tool.approval_changes).to eq(
      [{ label: "Changing topic title:", before: post.topic.title, after: "Another title" }],
    )
  end

  it "falls back to the generic preview when the requester cannot see the post" do
    private_category = Fabricate(:private_category, group: Group[:staff])
    hidden_post =
      Fabricate(:post, raw: "Secret", topic: Fabricate(:topic, category: private_category))
    requester_context = DiscourseAi::Agents::BotContext.new(user: Fabricate(:user))
    post_tool =
      described_class.new(
        { post_id: hidden_post.id, raw: "Changed", edit_reason: "Testing" },
        bot_user: bot_user,
        llm: llm,
        context: requester_context,
      )

    expect(post_tool.approval_title).to eq(post_tool.summary)
    expect(post_tool.approval_changes).to be_empty
  end

  it "falls back to the generic preview when the post's topic was deleted" do
    post.topic.trash!(Discourse.system_user)
    post_tool = tool(post_id: post.id, raw: "Changed", edit_reason: "Testing")

    expect(post_tool.approval_title).to eq(post_tool.summary)
    expect(post_tool.approval_changes).to be_empty
  end

  it "edits the post content" do
    expect(described_class.name).to eq("discourse_update_post")
    expect(described_class::LEGACY_NAME).to eq("edit_post")

    result = tool(post_id: post.id, raw: "Updated content", edit_reason: "Fixing typo").invoke

    expect(result[:status]).to eq("success")
    expect(post.reload.raw).to eq("Updated content")
    expect(post.edit_reason).to be_nil
  end

  it "refuses private message posts before and during execution" do
    pm = Fabricate(:private_message_topic, user: bot_user)
    pm_post = Fabricate(:post, topic: pm, user: bot_user, raw: "Private content")
    pm_tool = tool(post_id: pm_post.id, raw: "Changed", edit_reason: "Should not edit PM")

    expect(pm_tool.validation_error[:status]).to eq("error")
    expect(pm_tool.invoke[:status]).to eq("error")
    expect(pm_post.reload.raw).to eq("Private content")
  end

  it "includes topic title changes in approval_changes even for a reply post" do
    reply = Fabricate(:post, topic: post.topic, post_number: 2, raw: "Reply")
    reply_tool = tool(post_id: reply.id, title: "Renamed title", edit_reason: "Testing")

    expect(reply_tool.approval_changes).to eq(
      [{ label: "Changing topic title:", before: post.topic.title, after: "Renamed title" }],
    )
  end

  it "sets a public edit reason when public_edit_reason is true" do
    result =
      tool(
        post_id: post.id,
        raw: "Updated content",
        edit_reason: "Fixing typo",
        public_edit_reason: true,
      ).invoke

    expect(result[:status]).to eq("success")
    expect(post.reload.edit_reason).to eq("Fixing typo")
  end

  it "edits the topic title via the first post" do
    first_post = post.topic.first_post

    result =
      tool(post_id: first_post.id, title: "New Topic Title", edit_reason: "Better title").invoke

    expect(result[:status]).to eq("success")
    expect(first_post.topic.reload.title).to eq("New Topic Title")
  end

  it "returns an error when post is not found" do
    result = tool(post_id: -1, raw: "Content", edit_reason: "Reason").invoke

    expect(result[:status]).to eq("error")
  end

  it "returns an error when neither raw nor title is provided" do
    result = tool(post_id: post.id, edit_reason: "No changes").invoke

    expect(result[:status]).to eq("error")
  end

  it "returns an error when edit_reason is blank" do
    result = tool(post_id: post.id, raw: "Content", edit_reason: " ").invoke

    expect(result[:status]).to eq("error")
  end

  it "returns an error when context user lacks permission" do
    regular_user = Fabricate(:user, trust_level: TrustLevel[0])
    other_post = Fabricate(:post)
    ctx = DiscourseAi::Agents::BotContext.new(user: regular_user)
    t =
      described_class.new(
        { post_id: other_post.id, raw: "New content", edit_reason: "test" },
        bot_user: bot_user,
        llm: llm,
        context: ctx,
      )
    result = t.invoke

    expect(result[:status]).to eq("error")
    expect(result[:error]).to include("not allowed")
  end

  it "does not change the topic title when the context user can edit a post but not the topic" do
    wiki_post = Fabricate(:post, wiki: true)
    original_title = wiki_post.topic.title
    wiki_editor = Fabricate(:user, trust_level: TrustLevel[1], refresh_auto_groups: true)
    own_reply = Fabricate(:post, topic: wiki_post.topic, user: wiki_editor)
    ctx = DiscourseAi::Agents::BotContext.new(user: wiki_editor)

    first_post_result =
      described_class.new(
        { post_id: wiki_post.id, title: "Renamed by the tool", edit_reason: "test" },
        bot_user: bot_user,
        llm: llm,
        context: ctx,
      ).invoke
    described_class.new(
      {
        post_id: own_reply.id,
        raw: "Reply edited",
        title: "Renamed by the tool",
        edit_reason: "test",
      },
      bot_user: bot_user,
      llm: llm,
      context: ctx,
    ).invoke

    expect(first_post_result[:error]).to eq(
      I18n.t("discourse_ai.ai_bot.edit_post.errors.title_not_allowed"),
    )
    expect(wiki_post.topic.reload.title).to eq(original_title)
  end
end
