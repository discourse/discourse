# frozen_string_literal: true

describe Documentation::AgentTools do
  fab!(:admin)
  fab!(:user)
  fab!(:group)
  fab!(:category)
  fab!(:index) { Fabricate(:documentation_index, category:) }
  fab!(:section) { Fabricate(:documentation_sidebar_section, index:, title: "Testing") }
  fab!(:topic) { Fabricate(:topic, category:) }
  fab!(:link) do
    Fabricate(
      :documentation_sidebar_link,
      sidebar_section: section,
      topic:,
      href: topic.relative_url,
    )
  end

  before do
    SiteSetting.discourse_ai_enabled = true
    SiteSetting.documentation_enabled = true
    SiteSetting.documentation_index_editor = true
  end

  def run(
    tool_class,
    user,
    parameters,
    agent_options: {},
    max_prompt_tokens: 100_000,
    context: DiscourseAi::Agents::BotContext.new(user:)
  )
    llm_model = Fabricate(:llm_model, max_prompt_tokens:)
    tool_class.new(
      parameters,
      bot_user: Discourse.system_user,
      llm: DiscourseAi::Completions::Llm.proxy(llm_model),
      agent_options:,
      context:,
    ).invoke
  end

  def private_context(user)
    topic = Fabricate(:private_message_topic, user:, recipient: Discourse.system_user)
    DiscourseAi::Agents::BotContext.new(user:, topic:, messages: [])
  end

  describe Documentation::AgentTools::ReadDocumentationIndex do
    it "reads public sidebars by default and private ones with read private" do
      expect(described_class.name).to eq("discourse_documentation_index_read")
      expect(
        run(described_class, user, { category_id: category.id })[:sections],
      ).to contain_exactly(include(text: "Testing"))

      category.set_permissions(group => :full)
      category.save!
      group.add(user)

      expect(run(described_class, user, { category_id: category.id })).to eq(
        status: "error",
        error: I18n.t("mcp_tools.errors.category_not_found"),
      )
      expect(
        run(
          described_class,
          user,
          { category_id: category.id },
          agent_options: {
            "read_private" => true,
          },
        )[
          :sections
        ],
      ).to contain_exactly(include(text: "Testing"))
    end

    it "returns a page of entries when the sidebar is too large for the model" do
      Fabricate.times(
        30,
        :documentation_sidebar_link,
        sidebar_section: section,
        href: "https://docs.example.com/guide",
      )

      result = run(described_class, user, { category_id: category.id }, max_prompt_tokens: 1_000)

      expect(result[:sections]).to be_nil
      expect(result[:entries]).to include(include(type: "section", text: "Testing"))
      expect(result[:next_offset]).to be_present
    end
  end

  describe Documentation::AgentTools::ListUnindexedDocumentationTopics do
    it "lists topics missing from the sidebar for an admin in a private conversation" do
      unindexed = Fabricate(:topic, category:)
      parameters = { category_id: category.id }

      expect(described_class.name).to eq("discourse_documentation_index_list_unindexed_topics")
      expect(described_class.available_for_context?(private_context(admin))).to eq(true)
      expect(
        run(described_class, admin, parameters, context: private_context(admin))[:topics],
      ).to include(include(id: unindexed.id))

      expect(described_class.available_for_context?(private_context(user))).to eq(false)
      expect(run(described_class, user, parameters, context: private_context(user))).to eq(
        status: "error",
        error: I18n.t("mcp_tools.errors.category_not_found"),
      )
    end

    it "refuses an admin in a public topic, where other people would read the titles" do
      public_context =
        DiscourseAi::Agents::BotContext.new(
          user: admin,
          topic: Fabricate(:topic, user: admin),
          messages: [],
        )

      expect(described_class.available_for_context?(public_context)).to eq(false)
      expect(
        run(described_class, admin, { category_id: category.id }, context: public_context),
      ).to eq(
        status: "error",
        error: I18n.t("documentation.errors.unindexed_topics_private_conversation_required"),
      )
    end
  end
end
