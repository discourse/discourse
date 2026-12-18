# frozen_string_literal: true

RSpec.describe DiscourseDataExplorer::AdminAssistant::GenerateQuery do
  fab!(:admin)

  let(:context) { DiscourseAi::Agents::BotContext.new(user: admin, messages: []) }
  let(:tool) do
    described_class.new(
      { description: "Recent users" },
      bot_user: Discourse.system_user,
      llm: nil,
      context:,
    )
  end
  let(:query) do
    {
      name: "Recent users",
      description: "Lists recent users",
      sql: "SELECT id AS user_id FROM users",
    }
  end

  before do
    SiteSetting.discourse_ai_enabled = true
    SiteSetting.data_explorer_enabled = true
    SiteSetting.data_explorer_ai_queries_enabled = true
    DiscourseDataExplorer::AdminAssistant::Capability.stubs(:status).returns(:available)
  end

  it "returns the generated query for discourse_create_query without saving it" do
    DiscourseDataExplorer::QueryGeneration
      .expects(:call)
      .with(user: admin, ai_description: "Recent users")
      .returns(query)

    result = nil
    expect { result = tool.invoke }.not_to change { DiscourseDataExplorer::Query.count }
    expect(result).to eq(query.merge(status: "success"))
  end

  it "denies policy before query generation and rejects oversized requests" do
    DiscourseDataExplorer::AdminAssistant::Capability.stubs(:status).returns(:restricted)
    DiscourseDataExplorer::QueryGeneration.expects(:call).never
    expect(tool.invoke[:status]).to eq("error")

    DiscourseDataExplorer::AdminAssistant::Capability.stubs(:status).returns(:available)
    tool.parameters[:description] = "x" * (described_class::MAX_DESCRIPTION_LENGTH + 1)
    expect(tool.invoke[:status]).to eq("error")
  end

  describe "explaining unavailable query generation" do
    def system_prompt
      DiscourseAi::Agents::AdminAssistant.new.craft_prompt(context).system_message_text
    end

    before { DiscourseDataExplorer::AdminAssistant::Capability.unstub(:status) }

    it "tells the model when a site policy denies query generation" do
      DiscourseAi::Agents::AdminAssistantAccess.stubs(:check).returns(
        DiscourseAi::Agents::AdminAssistantAccess::Result.new(
          allowed: false,
          message: "Upgrade to create queries.",
        ),
      )

      expect(system_prompt).to include(
        "Data Explorer query generation is not available",
        "Upgrade to create queries.",
      )
    end

    it "names the setting when AI query generation is turned off" do
      SiteSetting.data_explorer_ai_queries_enabled = false

      expect(system_prompt).to include(
        "Data Explorer query generation is not available",
        "data_explorer_ai_queries_enabled",
      )
    end

    it "explains when the Data Explorer plugin itself is disabled" do
      SiteSetting.data_explorer_enabled = false

      expect(system_prompt).to include(
        "Data Explorer query generation is not available",
        "site settings are turned off: `data_explorer_enabled`",
      )
    end

    it "names the setting even when the site locale has an older translation" do
      SiteSetting.data_explorer_ai_queries_enabled = false

      I18n.with_locale(:pl_PL) do
        expect(system_prompt).to include(
          I18n.t("discourse_data_explorer.admin_assistant.availability.generation_disabled"),
          "data_explorer_ai_queries_enabled",
        )
      end
    end

    it "says nothing when query generation is available" do
      DiscourseDataExplorer::AdminAssistant::Capability.stubs(:public_status).returns(:available)

      expect(system_prompt).not_to include("Data Explorer query generation is not available")
    end
  end
end
