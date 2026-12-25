# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::ReadSource do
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
      @root.join("app").mkpath
      @root.join("app/example.rb").write("class Example\n  ORIGINAL = true\nend\n")
      git("init", "-q")
      git("add", ".")
      git(
        "-c",
        "user.name=Source tests",
        "-c",
        "user.email=source@example.com",
        "-c",
        "commit.gpgsign=false",
        "commit",
        "-qm",
        "Source snapshot",
      )
      @revision = git("rev-parse", "HEAD").strip
      example.run
    end
  end

  before do
    DiscourseMcp::Tools::SourceSupport.stubs(:root).returns(@root)
    Discourse.stubs(:git_version).returns(@revision)
  end

  def git(*arguments)
    output, errors, status = Open3.capture3("git", "-C", @root.to_s, *arguments)
    raise errors unless status.success?
    output
  end

  def context_for(user)
    topic = user == admin ? admin_pm : user_pm
    DiscourseAi::Agents::BotContext.new(user:, topic:, messages: [])
  end

  def tool(klass, user, parameters)
    klass.new(parameters, bot_user: Discourse.system_user, llm: nil, context: context_for(user))
  end

  it "searches and reads committed source under the MCP tools' names for administrators only" do
    search = DiscourseAi::Agents::Tools::SearchSource
    @root.join("app/example.rb").write("class Example\n  LOCAL_EDIT = true\nend\n")

    expect([described_class.name, search.name]).to eq(
      %w[discourse_read_source discourse_search_source],
    )
    expect(tool(search, admin, { query: "ORIGINAL" }).invoke[:matches]).to contain_exactly(
      include(path: "app/example.rb", line: 2),
    )
    # an unknown mode reads the reported revision, never the working tree
    expect(
      tool(described_class, admin, { path: "app/example.rb", mode: "other" }).invoke,
    ).to include(mode: "committed", content: include("ORIGINAL"))

    member = context_for(user)
    expect(search.available_for_context?(member)).to eq(false)
    expect(tool(described_class, user, { path: "app/example.rb" }).invoke).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.source.errors.not_allowed"),
    )
  end
end
