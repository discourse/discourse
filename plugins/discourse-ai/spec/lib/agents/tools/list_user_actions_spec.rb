# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::ListUserActions do
  fab!(:member, :user)
  fab!(:author) { Fabricate(:user, trust_level: TrustLevel[2]) }
  fab!(:group)
  fab!(:private_category) { Fabricate(:private_category, group:) }

  before do
    enable_current_plugin
    group.add(member)
  end

  def tool_for(user, parameters, read_private: false)
    described_class.new(
      parameters,
      bot_user: Discourse.system_user,
      llm: nil,
      agent_options: {
        "read_private" => read_private,
      },
      context: DiscourseAi::Agents::BotContext.new(user:),
    )
  end

  def log_action(action_type, post)
    UserAction.create!(
      action_type:,
      user: author,
      acting_user: author,
      target_topic: post.topic,
      target_post: post,
    )
  end

  it "lists a user's activity as the reader the private option allows" do
    public_post = Fabricate(:post, user: author)
    private_post =
      Fabricate(:post, user: author, topic: Fabricate(:topic, category: private_category))
    [public_post, private_post].each { |post| log_action(UserAction::REPLY, post) }

    expect(described_class.name).to eq("discourse_list_user_actions")
    public_ids = tool_for(member, { username: author.username }).invoke[:actions].pluck(:post_id)
    expect(public_ids).to eq([public_post.id])
    private_ids =
      tool_for(member, { username: author.username }, read_private: true).invoke[:actions].pluck(
        :post_id,
      )
    expect(private_ids).to contain_exactly(public_post.id, private_post.id)
  end

  it "leaves out private message activity even for the user's own requests" do
    pm_post = Fabricate(:private_message_post, user: author)
    log_action(UserAction::NEW_PRIVATE_MESSAGE, pm_post)
    arguments = { "username" => author.username, "action_types" => ["private_messages_sent"] }

    with_private_messages =
      described_class.mcp_tool.implementation.list!(arguments, guardian: author.guardian) { true }
    expect(with_private_messages[:actions].pluck(:post_id)).to eq([pm_post.id])
    expect(tool_for(author, arguments, read_private: true).invoke[:actions]).to be_empty
  end
end
