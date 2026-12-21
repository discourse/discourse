# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::SearchTagGroups do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)
  fab!(:public_tag) { Fabricate(:tag, name: "猫-public") }
  fab!(:staff_tag) { Fabricate(:tag, name: "staff-only") }
  fab!(:tag_group) do
    Fabricate(:tag_group, name: "Animals", tags: [public_tag]).tap do |group|
      group.update!(permissions: { "everyone" => 1 })
    end
  end
  fab!(:staff_group) do
    Fabricate(:tag_group, name: "Animals staff", tags: [staff_tag]).tap do |group|
      group.update!(permissions: { "staff" => 1 })
    end
  end

  before { SiteSetting.tagging_enabled = true }

  def tool(klass, user, parameters = {}, options = {})
    klass.new(
      parameters,
      bot_user: Discourse.system_user,
      llm: nil,
      agent_options: options,
      context: DiscourseAi::Agents::BotContext.new(user:),
    )
  end

  it "searches tag groups as the reader the private option allows" do
    expect(described_class.name).to eq("discourse_search_tag_groups")

    public_results = tool(described_class, admin, { q: "Animals" }).invoke[:results]
    expect(public_results.pluck(:name)).to contain_exactly("Animals")

    private_results =
      tool(described_class, admin, { q: "Animals" }, { "read_private" => true }).invoke[:results]
    expect(private_results.pluck(:name)).to contain_exactly("Animals", "Animals staff")

    # a member's private reads stay within the member's own access, not the bot's
    member_results =
      tool(described_class, user, { q: "Animals" }, { "read_private" => true }).invoke[:results]
    expect(member_results.pluck(:name)).to contain_exactly("Animals")

    SiteSetting.tagging_enabled = false
    expect(tool(described_class, admin, { q: "Animals" }).invoke).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.tag_groups.errors.unavailable"),
    )
  end

  it "lists and reads tag group settings for staff only" do
    list = DiscourseAi::Agents::Tools::ListTagGroups
    get = DiscourseAi::Agents::Tools::GetTagGroup

    expect([list.name, get.name]).to eq(%w[discourse_list_tag_groups discourse_get_tag_group])
    # other plugins can seed their own tag groups
    expect(tool(list, moderator).invoke[:tag_groups].pluck(:id)).to include(
      tag_group.id,
      staff_group.id,
    )
    expect(tool(get, moderator, { tag_group_id: tag_group.id }).invoke[:tag_group]).to include(
      id: tag_group.id,
    )

    member = DiscourseAi::Agents::BotContext.new(user:)
    expect(list.available_for_context?(member)).to eq(false)
    expect(tool(get, user, { tag_group_id: tag_group.id }).invoke).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.tag_groups.errors.not_allowed"),
    )
  end
end
