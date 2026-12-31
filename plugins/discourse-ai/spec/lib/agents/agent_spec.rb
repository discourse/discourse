#frozen_string_literal: true

module FakeExternalPlugin
  class FakeExternalTool < DiscourseAi::Agents::Tools::Tool
    def self.signature
      { name: "fake_external_tool", description: "A fake tool", parameters: [] }
    end

    def self.name
      "fake_external_tool"
    end

    def invoke
      { result: "ok" }
    end
  end
end

class FakeExternalAgent < DiscourseAi::Agents::Agent
  def tools
    [FakeExternalPlugin::FakeExternalTool]
  end

  def system_prompt
    "Test agent"
  end
end

class FakeExternalBotAgent < FakeExternalAgent
  def self.supports_bot_user?
    true
  end
end

class TestAgent < DiscourseAi::Agents::Agent
  def tools
    [
      DiscourseAi::Agents::Tools::ListTags,
      DiscourseAi::Agents::Tools::Search,
      DiscourseAi::Agents::Tools::Image,
    ]
  end

  def system_prompt
    <<~PROMPT
      {site_url}
      {site_title}
      {site_description}
      {participants}
      {username}
      {time}
      {date}
      {resource_url}
      {inferred_concepts}
    PROMPT
  end
end

RSpec.describe DiscourseAi::Agents::Agent do
  let(:agent) { TestAgent.new }

  let(:topic_with_users) do
    topic = Topic.new
    topic.allowed_users = [User.new(username: "joe"), User.new(username: "jane")]
    topic
  end

  let(:resource_url) { "https://path-to-resource" }
  let(:inferred_concepts) { %w[bulbassaur charmander squirtle].join(", ") }

  let(:context_user) { User.new(username: "alice") }

  let(:context) do
    DiscourseAi::Agents::BotContext.new(
      site_url: Discourse.base_url,
      site_title: "test site title",
      site_description: "test site description",
      time: Time.zone.now,
      participants: topic_with_users.allowed_users.map(&:username).join(", "),
      user: context_user,
      resource_url: resource_url,
      inferred_concepts: inferred_concepts,
    )
  end

  fab!(:admin)
  fab!(:user)
  fab!(:upload)

  before { enable_current_plugin }

  after do
    # we are rolling back transactions so we can create poison cache
    AiAgent.agent_cache.flush!
  end

  it "includes read_post in the configurable tool catalog" do
    expect(described_class.all_available_tools).to include(DiscourseAi::Agents::Tools::ReadPost)
  end

  it "never resolves a custom spawn_agent through the fallback tool path" do
    custom_tool = Fabricate(:ai_tool, tool_name: "spawn_agent")
    child = Fabricate(:ai_agent)
    agent_record = Fabricate(:ai_agent, subagent_ids: [child.id])
    agent_record.update_columns(tools: [["custom-#{custom_tool.id}", nil, false]])
    tool_call =
      DiscourseAi::Completions::ToolCall.new(
        id: "spawn-1",
        name: "spawn_agent",
        parameters: {
          agent_id: child.id,
          prompt: "Check this",
        },
      )

    resolved =
      agent_record.class_instance.new.find_tool(
        tool_call,
        bot_user: user,
        llm: nil,
        context: DiscourseAi::Agents::BotContext.new(user: user),
      )

    expect(resolved).to be_nil
  end

  it "renders the system prompt" do
    freeze_time

    rendered = agent.craft_prompt(context)
    system_message = rendered.messages.first[:content]

    expect(system_message).to include(Discourse.base_url)
    expect(system_message).to include("test site title")
    expect(system_message).to include("test site description")
    expect(system_message).to include("joe, jane")
    expect(system_message).to include("alice")
    expect(system_message).not_to include("{username}")
    expect(system_message).to include(Time.zone.now.to_s)
    expect(system_message).to include(resource_url)
    expect(system_message).to include(inferred_concepts)

    tools = rendered.tools

    expect(tools.find { |t| t.name == "discourse_search" }).to be_present
    expect(tools.find { |t| t.name == "tags" }).to be_present

    # needs to be configured so it is not available
    expect(tools.find { |t| t.name == "image" }).to be_nil
  end

  it "leaves {username} literal when no user is present" do
    context_without_user =
      DiscourseAi::Agents::BotContext.new(
        site_url: Discourse.base_url,
        site_title: "test site title",
        site_description: "test site description",
        time: Time.zone.now,
        participants: topic_with_users.allowed_users.map(&:username).join(", "),
        resource_url: resource_url,
        inferred_concepts: inferred_concepts,
      )

    rendered = agent.craft_prompt(context_without_user)
    system_message = rendered.messages.first[:content]

    expect(system_message).to include("{username}")
  end

  it "can parse string that are wrapped in quotes" do
    tool_call =
      DiscourseAi::Completions::ToolCall.new(
        name: "discourse_search",
        id: "call_JtYQMful5QKqw97XFsHzPweB",
        parameters: {
          search_query: "\"quoted search term\"",
        },
      )

    tool_instance =
      DiscourseAi::Agents::General.new.find_tool(tool_call, bot_user: nil, llm: nil, context: nil)

    expect(tool_instance.parameters[:search_query]).to eq("quoted search term")
  end

  it "enforces enums" do
    tool_call =
      DiscourseAi::Completions::ToolCall.new(
        name: "discourse_search",
        id: "call_JtYQMful5QKqw97XFsHzPweB",
        parameters: {
          max_posts: "3.2",
          status: "cow",
          foo: "bar",
        },
      )

    tool_instance =
      DiscourseAi::Agents::General.new.find_tool(tool_call, bot_user: nil, llm: nil, context: nil)

    expect(tool_instance.parameters.key?(:status)).to eq(false)

    tool_call =
      DiscourseAi::Completions::ToolCall.new(
        name: "discourse_search",
        id: "call_JtYQMful5QKqw97XFsHzPweB",
        parameters: {
          max_posts: "3.2",
          status: "open",
          foo: "bar",
        },
      )

    tool_instance =
      DiscourseAi::Agents::General.new.find_tool(tool_call, bot_user: nil, llm: nil, context: nil)

    expect(tool_instance.parameters[:status]).to eq("open")
  end

  it "enforces boolean enums when false is not allowed" do
    custom_tool =
      AiTool.create!(
        name: "Summary only",
        tool_name: "summary_only",
        description: "Summary only tool",
        summary: "Summary only",
        parameters: [{ name: "summary", type: "boolean", enum: [true] }],
        script: "function invoke(params) { return params; }",
        created_by_id: Discourse.system_user.id,
      )
    agent_record =
      AiAgent.create!(
        name: "BooleanEnumAgent",
        description: "Test",
        system_prompt: "Test",
        tools: [["custom-#{custom_tool.id}", nil, false]],
        allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
      )
    agent_instance = agent_record.class_instance.new

    [false, "false"].each do |rejected_value|
      tool_call =
        DiscourseAi::Completions::ToolCall.new(
          id: "enum-bool",
          name: "summary_only",
          parameters: {
            summary: rejected_value,
          },
        )
      tool_instance = agent_instance.find_tool(tool_call, bot_user: nil, llm: nil, context: nil)
      expect(tool_instance.parameters).to eq({})
    end

    custom_tool.update!(parameters: [{ name: "summary", type: "boolean", enum: %w[true false] }])
    tool_call =
      DiscourseAi::Completions::ToolCall.new(
        id: "enum-bool-str",
        name: "summary_only",
        parameters: {
          summary: false,
        },
      )
    tool_instance = agent_instance.find_tool(tool_call, bot_user: nil, llm: nil, context: nil)
    expect(tool_instance.parameters).to eq({ summary: false })
  end

  it "can coerce integers" do
    tool_call =
      DiscourseAi::Completions::ToolCall.new(
        name: "discourse_search",
        id: "call_JtYQMful5QKqw97XFsHzPweB",
        parameters: {
          max_posts: "3.2",
          search_query: "hello world",
          foo: "bar",
        },
      )

    search =
      DiscourseAi::Agents::General.new.find_tool(tool_call, bot_user: nil, llm: nil, context: nil)

    expect(search.parameters[:max_posts]).to eq(3)
    expect(search.parameters[:search_query]).to eq("hello world")
    expect(search.parameters.key?(:foo)).to eq(false)
  end

  describe "custom agents" do
    it "is able to find custom agents" do
      Group.refresh_automatic_groups!

      # define an ai agent everyone can see
      agent =
        AiAgent.create!(
          name: "zzzpun_bot",
          description: "you write puns",
          system_prompt: "you are pun bot",
          tools: ["Image"],
          allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
        )

      custom_agent = DiscourseAi::Agents::Agent.all(user: user).last
      expect(custom_agent.name).to eq("zzzpun_bot")
      expect(custom_agent.description).to eq("you write puns")

      instance = custom_agent.new
      expect(instance.tools).to eq([DiscourseAi::Agents::Tools::Image])
      expect(instance.craft_prompt(context).messages.first[:content]).to eq("you are pun bot")

      # should update
      agent.update!(name: "zzzpun_bot2")
      custom_agent = DiscourseAi::Agents::Agent.all(user: user).last
      expect(custom_agent.name).to eq("zzzpun_bot2")

      # can be disabled
      agent.update!(enabled: false)
      last_agent = DiscourseAi::Agents::Agent.all(user: user).last
      expect(last_agent.name).not_to eq("zzzpun_bot2")

      agent.update!(enabled: true)
      # no groups have access
      agent.update!(allowed_group_ids: [])

      last_agent = DiscourseAi::Agents::Agent.all(user: user).last
      expect(last_agent.name).not_to eq("zzzpun_bot2")
    end
  end

  describe "available agents" do
    it "includes enabled agents by default" do
      Group.refresh_automatic_groups!

      SiteSetting.ai_google_custom_search_api_key = "abc"
      SiteSetting.ai_google_custom_search_cx = "abc123"

      # Note: Artist and Designer agents require custom image generation tools
      # configured via AiTool. Testing them would require creating tools within
      # the test transaction, which causes query isolation issues. They are tested
      # separately in their respective tool specs.
      # Filter to only system agents with specific classes (reject base Agent class)
      agents =
        DiscourseAi::Agents::Agent
          .all(user: user)
          .select(&:system)
          .map(&:superclass)
          .reject { |klass| klass == DiscourseAi::Agents::Agent }
      expect(agents).to include(
        DiscourseAi::Agents::General,
        DiscourseAi::Agents::Creative,
        DiscourseAi::Agents::DiscourseHelper,
        DiscourseAi::Agents::Discover,
        DiscourseAi::Agents::GithubHelper,
        DiscourseAi::Agents::Researcher,
        DiscourseAi::Agents::SettingsExplorer,
        DiscourseAi::Agents::SqlHelper,
      )

      expect(agents).not_to include(
        DiscourseAi::Agents::AskAiQueryRewriter,
        DiscourseAi::Agents::AskAiSynthesis,
        DiscourseAi::Agents::AskAiReporter,
      )

      # it should allow staff access to WebArtifactCreator
      admin_agents =
        DiscourseAi::Agents::Agent
          .all(user: admin)
          .select(&:system)
          .map(&:superclass)
          .reject { |klass| klass == DiscourseAi::Agents::Agent }
      expect(admin_agents).to include(
        DiscourseAi::Agents::General,
        DiscourseAi::Agents::Creative,
        DiscourseAi::Agents::DiscourseHelper,
        DiscourseAi::Agents::Discover,
        DiscourseAi::Agents::GithubHelper,
        DiscourseAi::Agents::Researcher,
        DiscourseAi::Agents::SettingsExplorer,
        DiscourseAi::Agents::SqlHelper,
        DiscourseAi::Agents::WebArtifactCreator,
      )

      expect(admin_agents).not_to include(
        DiscourseAi::Agents::AskAiQueryRewriter,
        DiscourseAi::Agents::AskAiSynthesis,
        DiscourseAi::Agents::AskAiReporter,
      )

      # omits agents if key is missing
      SiteSetting.ai_google_custom_search_api_key = ""
      SiteSetting.ai_artifact_security = "disabled"

      # Filter to only system agents with specific agent classes (not the base Agent class)
      # The base Agent class appears for agents that don't have required tools available
      system_agent_classes =
        DiscourseAi::Agents::Agent
          .all(user: admin)
          .select(&:system)
          .map(&:superclass)
          .reject { |klass| klass == DiscourseAi::Agents::Agent }

      expect(system_agent_classes).to include(
        DiscourseAi::Agents::General,
        DiscourseAi::Agents::SqlHelper,
        DiscourseAi::Agents::SettingsExplorer,
        DiscourseAi::Agents::Creative,
        DiscourseAi::Agents::DiscourseHelper,
        DiscourseAi::Agents::Discover,
        DiscourseAi::Agents::GithubHelper,
      )

      AiAgent.find(DiscourseAi::Agents::Agent.system_agents[DiscourseAi::Agents::General]).update!(
        enabled: false,
      )

      system_agent_classes_after_disable =
        DiscourseAi::Agents::Agent
          .all(user: user)
          .select(&:system)
          .map(&:superclass)
          .reject { |klass| klass == DiscourseAi::Agents::Agent }

      expect(system_agent_classes_after_disable).to contain_exactly(
        DiscourseAi::Agents::SqlHelper,
        DiscourseAi::Agents::SettingsExplorer,
        DiscourseAi::Agents::Creative,
        DiscourseAi::Agents::DiscourseHelper,
        DiscourseAi::Agents::Discover,
        DiscourseAi::Agents::GithubHelper,
      )
    end
  end

  describe ".sync_external_registry!" do
    fab!(:fake_plugin) do
      plugin = Plugin::Instance.new
      plugin.path = "#{Rails.root.join("spec/fixtures/plugins/my_plugin/plugin.rb")}"
      plugin
    end

    def register_fake_feature(
      module_name: :test_module,
      feature: :test_feature,
      agent_klass: FakeExternalAgent
    )
      DiscoursePluginRegistry.register_external_ai_feature(
        { module_name:, feature:, agent_klass:, enabled_by_setting: nil },
        fake_plugin,
      )
    end

    def external_agent_row(agent_klass)
      AiAgent.new(system: true, id: described_class.external_agent_id(agent_klass))
    end

    def reset_external_registry!
      described_class.instance_variable_set(:@external_registry_signature, nil)
      described_class.instance_variable_set(:@system_agents, nil)
      described_class.instance_variable_set(:@system_agents_by_id, nil)
      described_class.instance_variable_set(:@external_tools_by_name, nil)
    end

    before do
      # reset cache so sync runs fresh
      reset_external_registry!
    end

    after do
      DiscoursePluginRegistry._raw_external_ai_features.reject! do |entry|
        entry[:value][:module_name] == :test_module
      end
      DiscoursePluginRegistry._raw_external_ai_tools.reject! do |entry|
        entry[:plugin] == fake_plugin
      end
      # remove fake entries from the registry
      reset_external_registry!
    end

    it "registers standalone tools without an agent" do
      DiscourseAi.register_tools([FakeExternalPlugin::FakeExternalTool], plugin: fake_plugin)

      expect(described_class.external_tools).to include(FakeExternalPlugin::FakeExternalTool)
      expect(AiAgent.new(tools: ["FakeExternalTool"]).class_instance.new.tools).to eq(
        [FakeExternalPlugin::FakeExternalTool],
      )
    end

    it "raises when two plugins register tools with the same class name" do
      impostor = Class.new(DiscourseAi::Agents::Tools::Tool)
      impostor.define_singleton_method(:to_s) { "OtherPlugin::FakeExternalTool" }
      DiscourseAi.register_tools(
        [FakeExternalPlugin::FakeExternalTool, impostor],
        plugin: fake_plugin,
      )

      2.times do
        expect { described_class.external_tools }.to raise_error(
          ArgumentError,
          /FakeExternalTool.*already registered/,
        )
      end
    end

    it "raises when a tool name normalises to a built-in tool" do
      %w[OtherPlugin::SearchTool OtherPlugin::Tags].each do |name|
        reset_external_registry!
        impostor = Class.new(DiscourseAi::Agents::Tools::Tool)
        impostor.define_singleton_method(:to_s) { name }
        DiscourseAi.register_tools([impostor], plugin: fake_plugin)

        expect { described_class.external_tools }.to raise_error(
          ArgumentError,
          /#{name.demodulize}.*built-in/,
        )

        DiscoursePluginRegistry._raw_external_ai_tools.reject! do |entry|
          entry[:plugin] == fake_plugin
        end
      end
    end

    it "registers an external agent once under a stable id, with its tools" do
      register_fake_feature(feature: :feature_one)
      register_fake_feature(feature: :feature_two)

      expected_id = described_class.external_agent_id(FakeExternalAgent)
      expect(described_class.system_agents[FakeExternalAgent]).to eq(expected_id)
      expect(described_class.system_agents_by_id[expected_id]).to eq(FakeExternalAgent)
      expect(FakeExternalAgent.new.available_tools).to include(FakeExternalPlugin::FakeExternalTool)

      described_class.instance_variable_set(:@external_tools_by_name, nil)

      expect(described_class.external_tool_by_name("FakeExternalTool")).to eq(
        FakeExternalPlugin::FakeExternalTool,
      )
    end

    it "lets an external agent opt into a bot user" do
      register_fake_feature(feature: :bot_feature, agent_klass: FakeExternalBotAgent)
      register_fake_feature

      opted_in = external_agent_row(FakeExternalBotAgent)
      default = external_agent_row(FakeExternalAgent)

      expect(opted_in.can_have_bot_user?).to eq(true)
      expect(default.can_have_bot_user?).to eq(false)
    end

    it "does not overwrite a builtin agent when registered as an external agent_klass" do
      builtin_id = described_class.system_agents[DiscourseAi::Agents::SqlHelper]

      register_fake_feature(feature: :sql_feature, agent_klass: DiscourseAi::Agents::SqlHelper)

      expect(described_class.system_agents[DiscourseAi::Agents::SqlHelper]).to eq(builtin_id)
    end

    it "keeps the external agent in system_agents even when the plugin is disabled" do
      register_fake_feature

      expect(described_class.system_agents).to have_key(FakeExternalAgent)

      fake_plugin.stubs(:enabled?).returns(false)
      reset_external_registry!

      expect(described_class.system_agents).to have_key(FakeExternalAgent)
    end
  end

  it "adds each tool's instructions once when discovery loads it" do
    record = Fabricate(:ai_agent, tools: %w[InstallPopularTheme GenerateAppearanceChange])
    agent = record.class_instance.new
    context =
      DiscourseAi::Agents::BotContext.new(
        user: Fabricate(:admin),
        allow_tool_discovery: true,
        messages: [{ type: :user, content: "Which themes can I use?" }],
      )
    SiteSetting.ai_tool_discovery_min_tokens = 0
    prompt = agent.craft_prompt(context)
    installer = DiscourseAi::Agents::Tools::InstallPopularTheme
    generator = DiscourseAi::Agents::Tools::GenerateAppearanceChange
    options = "Appearance options for this administrator"

    expect(prompt.tools.map(&:name)).to eq(["tool_discovery"])
    expect(prompt.messages.first[:content]).not_to include(options)
    expect(prompt.messages.first[:content]).not_to include(installer.custom_system_message)

    context.tool_discovery.lookup([installer.name])
    agent.prepare_next_completion(prompt:, context:, llm: nil)
    context.tool_discovery.lookup([generator.name])
    agent.prepare_next_completion(prompt:, context:, llm: nil)

    expect(prompt.tools.map(&:name)).to include(installer.name, generator.name)
    system_message = prompt.messages.first[:content]
    expect(system_message.scan(installer.custom_system_message).size).to eq(1)
    expect(system_message.scan(generator.custom_system_message).size).to eq(1)
    expect(system_message.scan(options).size).to eq(1)
  end

  describe "#craft_prompt" do
    fab!(:vector_def, :embedding_definition)

    before do
      Group.refresh_automatic_groups!
      SiteSetting.ai_embeddings_selected_model = vector_def.id
      SiteSetting.ai_embeddings_enabled = true
    end

    let(:ai_agent) { DiscourseAi::Agents::Agent.all(user: user).first.new }

    let(:with_cc) do
      context.messages = [{ content: "Tell me the time", type: :user }]
      context
    end

    def prompt_tool_names(prompt)
      prompt.tools.map(&:name)
    end

    context "when a agent has no uploads" do
      it "doesn't expose the uploaded document search tool" do
        expect(prompt_tool_names(ai_agent.craft_prompt(with_cc))).not_to include(
          "search_uploaded_documents",
        )
      end
    end

    context "when a agent has RAG uploads" do
      before do
        stored_ai_agent = AiAgent.find(ai_agent.id)
        UploadReference.ensure_exist!(target: stored_ai_agent, upload_ids: [upload.id])
      end

      it "exposes uploaded documents as a tool instead of injecting snippets into the prompt" do
        prompt = ai_agent.craft_prompt(with_cc)

        expect(prompt_tool_names(prompt)).to include("search_uploaded_documents")
        expect(prompt.messages.first[:content]).to include("search_uploaded_documents")
        expect(prompt.messages.first[:content]).not_to include(
          "The following texts will give you additional guidance",
        )
      end

      it "finds the uploaded document search tool" do
        tool_call =
          DiscourseAi::Completions::ToolCall.new(
            name: "search_uploaded_documents",
            id: "call_uploaded_docs",
            parameters: {
              query: "time",
            },
          )

        tool = ai_agent.find_tool(tool_call, bot_user: nil, llm: nil, context: with_cc)

        expect(tool).to be_a(DiscourseAi::Agents::Tools::SearchUploadedDocuments)
        expect(tool.agent).to eq(ai_agent)
      end
    end

    context "when the agent has examples" do
      fab!(:examples_agent) do
        Fabricate(
          :ai_agent,
          examples: [["User message", "assistant response"]],
          allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
        )
      end

      it "includes them before the context messages" do
        custom_agent = DiscourseAi::Agents::Agent.find_by(id: examples_agent.id, user: user).new

        post_system_prompt_msgs = custom_agent.craft_prompt(with_cc).messages.last(3)

        expect(post_system_prompt_msgs).to contain_exactly(
          { content: "User message", type: :user },
          { content: "assistant response", type: :model },
          { content: "Tell me the time", type: :user },
        )
      end
    end
  end
end
