# frozen_string_literal: true

RSpec.describe DiscourseAi::AiBot::BotFeature do
  fab!(:llm_model)
  fab!(:group) { Fabricate(:group, full_name: "Support team") }

  before do
    enable_current_plugin
    SiteSetting.ai_bot_enabled = false
    SiteSetting.ai_bot_allowed_groups = group.id.to_s
    SiteSetting.ai_default_llm_model = ""
    SiteSetting.ai_bot_enabled_llms = ""
    AiAgent.where(system: true).update_all(enabled: false)
  end

  it "counts enabled LLM agents with a personal-message bot and usable tools, including custom agents" do
    general = AiAgent.find(-1)
    researcher = AiAgent.find(-5)
    creative = AiAgent.find(-6)
    [general, researcher, creative].each do |agent|
      agent.update!(enabled: true, allow_personal_messages: true, allowed_group_ids: [group.id])
    end
    creative.update!(allow_personal_messages: false, allow_topic_mentions: true)
    staff = Group.find(Group::AUTO_GROUPS[:staff])
    custom =
      Fabricate(:ai_agent, allow_personal_messages: true, allowed_group_ids: [group.id, staff.id])
    Fabricate(:ai_agent, external_bot: true, user: Fabricate(:bot, interactive_bot: true))
    DiscourseAi::Completions::Llm.with_prepared_responses(["OK", ["OK"]]) do
      SiteSetting.ai_default_llm_model = llm_model.id
    end
    SiteSetting.ai_bot_add_to_community_section = true
    SiteSetting.ai_bot_add_to_header = false
    general.ensure_user!
    custom.ensure_user!

    expect(described_class.new.as_json).to eq(
      enabled: false,
      can_enable: true,
      allowed_groups: [{ id: group.id, name: group.name, full_name: group.full_name }],
      ai_agents: 2,
      agent_groups: [
        { id: group.id, name: group.name, full_name: group.full_name, count: 2 },
        { id: staff.id, name: staff.name, full_name: staff.full_name, count: 1 },
      ],
      bot_accounts_to_create: 2,
      models: [llm_model.display_name],
      sidebar_link: true,
      header_button: false,
    )
  end

  it "reports missing bot accounts even without any configured models" do
    AiAgent.find(-1).update!(
      enabled: true,
      allow_personal_messages: true,
      allowed_group_ids: [group.id],
    )

    expect(described_class.new.as_json).to include(
      can_enable: true,
      ai_agents: 1,
      bot_accounts_to_create: 1,
      models: [],
    )
  end

  it "excludes anonymous visitors who can only preview conversations from the audience" do
    SiteSetting.ai_bot_allowed_groups = [group.id, Group::AUTO_GROUPS[:anonymous_users]].join("|")

    expect(described_class.new.as_json[:allowed_groups].pluck(:id)).to eq([group.id])
  end

  it "reports no eligible AI agents, accounts or models when none apply" do
    DiscourseAi::Completions::Llm.with_prepared_responses(["OK", ["OK"]]) do
      SiteSetting.ai_default_llm_model = llm_model.id
    end
    Fabricate(:ai_agent, external_bot: true, user: Fabricate(:bot, interactive_bot: true))

    Fabricate(
      :ai_agent,
      allow_personal_messages: true,
      user: Fabricate(:bot),
      allowed_group_ids: [],
    )
    expect(described_class.new.as_json).to include(
      ai_agents: 0,
      agent_groups: [],
      bot_accounts_to_create: 0,
      models: [],
    )
  end

  it "skips preview queries when the AI bot feature is already enabled" do
    SiteSetting.ai_bot_enabled = true
    SiteSetting.ai_bot_add_to_community_section = true

    payload = nil
    queries = track_sql_queries { payload = described_class.new.as_json }

    expect(payload).to eq(enabled: true, sidebar_link: true)
    expect(queries).to be_empty
  end
end
