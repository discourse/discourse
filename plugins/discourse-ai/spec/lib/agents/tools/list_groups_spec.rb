# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::ListGroups do
  fab!(:member, :user)
  fab!(:public_group) { Fabricate(:public_group, name: "cat_lovers") }
  fab!(:private_group) do
    Fabricate(
      :group,
      name: "secret_club",
      visibility_level: Group.visibility_levels[:members],
      members_visibility_level: Group.visibility_levels[:members],
    )
  end
  fab!(:post) { Fabricate(:post, user: member, raw: "A post about 猫 cats") }

  before do
    enable_current_plugin
    public_group.add(member)
    private_group.add(member)
  end

  def tool(klass, parameters, read_private: false)
    klass.new(
      parameters,
      bot_user: Discourse.system_user,
      llm: nil,
      agent_options: {
        "read_private" => read_private,
      },
      context: DiscourseAi::Agents::BotContext.new(user: member),
    )
  end

  it "reads groups, members and posts as the reader the private option allows" do
    get_group = DiscourseAi::Agents::Tools::GetGroup
    members = DiscourseAi::Agents::Tools::ListGroupMembers
    posts = DiscourseAi::Agents::Tools::ListGroupPosts

    expect([described_class, get_group, members, posts].map(&:name)).to eq(
      %w[
        discourse_list_groups
        discourse_get_group
        discourse_list_group_members
        discourse_list_group_posts
      ],
    )

    public_names = tool(described_class, {}).invoke[:groups].pluck(:name)
    expect(public_names).to include(public_group.name)
    expect(public_names).not_to include(private_group.name)
    private_names = tool(described_class, {}, read_private: true).invoke[:groups].pluck(:name)
    expect(private_names).to include(public_group.name, private_group.name)

    expect(tool(get_group, { name: private_group.name }).invoke[:status]).to eq("error")
    expect(
      tool(get_group, { name: private_group.name }, read_private: true).invoke[:group],
    ).to include(name: private_group.name)

    expect(tool(members, { name: public_group.name }).invoke[:members].pluck(:id)).to eq(
      [member.id],
    )
    expect(tool(posts, { name: public_group.name }).invoke[:posts].pluck(:id)).to eq([post.id])
  end

  it "lists a members-only roster only when private reads are on" do
    roster_group =
      Fabricate(:public_group, members_visibility_level: Group.visibility_levels[:members])
    roster_group.add(member)
    members = DiscourseAi::Agents::Tools::ListGroupMembers

    expect(tool(members, { name: roster_group.name }).invoke).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.groups.errors.not_allowed"),
    )
    expect(
      tool(members, { name: roster_group.name }, read_private: true).invoke[:members].pluck(:id),
    ).to eq([member.id])
  end
end
