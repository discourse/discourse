# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::GetUser do
  fab!(:member, :user)
  fab!(:author) { Fabricate(:user, username: "cat_author", trust_level: TrustLevel[2]) }
  fab!(:group)
  fab!(:private_category) { Fabricate(:private_category, group:) }

  before do
    enable_current_plugin
    group.add(member)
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

  it "reads profiles and posts as the reader the private option allows" do
    public_post = Fabricate(:post, user: author, raw: "A public post about 猫 cats")
    private_post =
      Fabricate(:post, user: author, topic: Fabricate(:topic, category: private_category))
    [public_post, private_post].each do |post|
      UserAction.create!(
        action_type: UserAction::NEW_TOPIC,
        user: author,
        acting_user: author,
        target_topic: post.topic,
        target_post: post,
      )
    end
    summary = DiscourseAi::Agents::Tools::GetUserSummary
    posts = DiscourseAi::Agents::Tools::ListUserPosts

    expect([described_class, summary, posts].map(&:name)).to eq(
      %w[discourse_get_user discourse_get_user_summary discourse_list_user_posts],
    )
    expect(tool(described_class, { username: author.username }).invoke).to include(id: author.id)
    expect(tool(summary, { username: author.username }).invoke).to include(
      username: author.username,
    )
    expect(tool(described_class, { username: "nobody_here" }).invoke).to eq(
      status: "error",
      error: I18n.t("mcp.errors.user_not_found"),
    )

    public_ids = tool(posts, { username: author.username }).invoke[:posts].pluck(:id)
    expect(public_ids).to eq([public_post.id])
    private_ids =
      tool(posts, { username: author.username }, read_private: true).invoke[:posts].pluck(:id)
    expect(private_ids).to contain_exactly(public_post.id, private_post.id)
  end

  it "reads profiles hidden from anonymous visitors only when private reads are on" do
    SiteSetting.hide_user_profiles_from_public = true

    [described_class, DiscourseAi::Agents::Tools::GetUserSummary].each do |klass|
      expect(tool(klass, { username: author.username }).invoke).to eq(
        status: "error",
        error: I18n.t("mcp.errors.user_not_found"),
      )
      expect(tool(klass, { username: author.username }, read_private: true).invoke).to include(
        username: author.username,
      )
    end
  end
end
