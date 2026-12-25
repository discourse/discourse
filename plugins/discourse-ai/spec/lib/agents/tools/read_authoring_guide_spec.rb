# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::ReadAuthoringGuide do
  fab!(:admin)
  fab!(:user)
  # fabricated before Rails.root is stubbed, which a topic title needs
  fab!(:admin_pm) do
    Fabricate(:private_message_topic, user: admin, recipient: Discourse.system_user)
  end
  fab!(:user_pm) { Fabricate(:private_message_topic, user:, recipient: Discourse.system_user) }

  around do |example|
    Dir.mktmpdir do |directory|
      @root = Pathname.new(directory)
      @root.join(".skills/example").mkpath
      @root.join(".skills/example/SKILL.md").write(<<~MARKDOWN)
        ---
        name: example
        description: Example authoring instructions
        ---
        First line
      MARKDOWN
      example.run
    end
  end

  before { DiscourseMcp::Tools::AuthoringGuideSupport.stubs(:root).returns(@root) }

  def context_for(user)
    topic = user == admin ? admin_pm : user_pm
    DiscourseAi::Agents::BotContext.new(user:, topic:, messages: [])
  end

  def tool(klass, user, parameters = {})
    klass.new(parameters, bot_user: Discourse.system_user, llm: nil, context: context_for(user))
  end

  it "lists and reads guides under the MCP tools' names for administrators only" do
    list = DiscourseAi::Agents::Tools::ListAuthoringGuides
    path = ".skills/example/SKILL.md"

    expect([list.name, described_class.name]).to eq(
      %w[discourse_list_authoring_guides discourse_read_authoring_guide],
    )
    expect(tool(list, admin).invoke[:skills]).to contain_exactly(include(name: "example", path:))
    expect(tool(described_class, admin, { path:, start_line: 5 }).invoke).to include(
      content: "First line\n",
      next_line: nil,
    )

    member = context_for(user)
    expect(described_class.available_for_context?(member)).to eq(false)
    expect(tool(described_class, user, { path: }).invoke).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.authoring_guides.errors.not_allowed"),
    )
  end
end
