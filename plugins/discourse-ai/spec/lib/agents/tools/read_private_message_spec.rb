# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::ReadPrivateMessage do
  fab!(:admin)
  fab!(:other_user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:group) { Fabricate(:group, messageable_level: Group::ALIAS_LEVELS[:everyone]) }

  before { enable_current_plugin }

  def pm(user, raw: "A message about the upcoming launch", **targets)
    create_post(user:, raw:, archetype: Archetype.private_message, **targets)
  end

  def tool(klass, arguments = {})
    klass.new(
      arguments,
      bot_user: Discourse.system_user,
      llm: nil,
      context: private_conversation_context(admin),
    )
  end

  def run(klass, arguments)
    tool(klass, arguments).invoke
  end

  it "reads only the PMs an admin takes part in, though an admin can open any PM" do
    list = DiscourseAi::Agents::Tools::ListPrivateMessages
    own = pm(other_user, target_usernames: [admin.username], raw: "Our 猫 plan for the launch")
    group.add(admin)
    group_pm = pm(other_user, target_group_names: [group.name]).topic
    others =
      pm(other_user, target_usernames: [Fabricate(:user, refresh_auto_groups: true).username])
    outside_group = Fabricate(:group)

    expect([list.name, described_class.name]).to eq(
      %w[discourse_list_private_messages discourse_read_private_message],
    )
    expect(run(list, { group_name: group.name })[:messages].pluck(:topic_id)).to eq([group_pm.id])
    expect(run(described_class, { topic_id: own.topic_id })[:posts]).to contain_exactly(
      include(raw: "Our 猫 plan for the launch"),
    )
    expect(run(described_class, { topic_id: group_pm.id })[:topic_id]).to eq(group_pm.id)

    expect(run(described_class, { topic_id: others.topic_id })).to eq(
      status: "error",
      error: I18n.t("mcp.errors.private_message_not_found"),
    )
    not_allowed = {
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.list_private_messages.errors.not_allowed"),
    }
    expect(run(list, { username: other_user.username })).to eq(not_allowed)
    expect(run(list, { group_name: outside_group.name })).to eq(not_allowed)
    # a missing group gets the same answer, so a hidden group's name stays hidden
    expect(run(list, { group_name: "no-such-group" })).to eq(not_allowed)
  end

  def fits_within(limit)
    ->(value) { value.to_json.length <= limit }
  end

  def no_room
    { status: "error", error: I18n.t("discourse_ai.ai_bot.mcp_tool.no_room") }
  end

  it "fits a page to a limit by dropping whole posts, and cuts a post only when one is left" do
    long_raw = (1..150).map { |i| "This is sentence #{i} of a long reply." }.join(" ")
    topic = pm(admin, target_usernames: [other_user.username], raw: long_raw).topic
    2.times { create_post(user: admin, topic_id: topic.id, raw: long_raw) }
    page = run(described_class, { topic_id: topic.id, post_limit: 3 })
    one_post = page.deep_dup.tap { |result| result[:posts] = result[:posts].first(1) }
    limit = one_post.to_json.length + 50

    whole = tool(described_class).fit_result(page.deep_dup, fits_within(limit))
    expect(whole[:posts]).to contain_exactly(
      include(post_number: 1, raw: long_raw, truncated: false),
    )
    expect(whole[:meta]).to include(returned: 1, has_more: true)

    cut = tool(described_class).fit_result(page.deep_dup, fits_within(limit / 2))
    expect(cut[:posts]).to contain_exactly(include(truncated: true))
    expect(long_raw).to start_with(cut[:posts].first[:raw].presence)
    expect(cut.to_json.length).to be <= limit / 2

    # with no room for even the PM's details, a short error, never a cut in the middle
    expect(tool(described_class).fit_result(page.deep_dup, fits_within(120))).to eq(no_room)
    # a long translation of the error must not make the guard cut the PM instead
    expect(tool(described_class).fit_result(page.deep_dup, fits_within(40))).to eq(
      status: "error",
      error: "no_room",
    )
  end

  it "fits a mailbox page with a per_page that reads on from the same message" do
    list = DiscourseAi::Agents::Tools::ListPrivateMessages
    8.times { |i| pm(other_user, target_usernames: [admin.username], raw: "Launch note #{i} 猫") }
    ids = run(list, { per_page: 8 })[:messages].pluck(:topic_id)
    page = run(list, { page: 1, per_page: 4 })
    limit = page.merge(messages: page[:messages].first(3)).to_json.length

    fitted = tool(list).fit_result(page, fits_within(limit))
    next_page = run(list, { page: fitted[:meta][:page] + 1, per_page: fitted[:meta][:per_page] })

    expect(fitted[:meta]).to include(page: 2, per_page: 2, has_more: true)
    expect((fitted[:messages] + next_page[:messages]).pluck(:topic_id)).to eq(ids[4, 4])
    expect(tool(list).fit_result(page, fits_within(120))).to eq(no_room)
  end
end
