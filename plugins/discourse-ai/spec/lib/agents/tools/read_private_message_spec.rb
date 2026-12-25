# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::ReadPrivateMessage do
  fab!(:admin)
  fab!(:other_user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:group) { Fabricate(:group, messageable_level: Group::ALIAS_LEVELS[:everyone]) }

  before { enable_current_plugin }

  def pm(user, raw: "A message about the upcoming launch", **targets)
    create_post(user:, raw:, archetype: Archetype.private_message, **targets)
  end

  def run(klass, arguments, llm: DiscourseAi::Completions::Llm.proxy(Fabricate(:llm_model)))
    klass.new(
      arguments,
      bot_user: Discourse.system_user,
      llm:,
      context: private_conversation_context(admin),
    ).invoke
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

  it "fits the page to the model's budget, and marks a post it cuts" do
    long_raw = (1..150).map { |i| "This is sentence #{i} of a long reply." }.join(" ")
    topic = pm(admin, target_usernames: [other_user.username], raw: long_raw).topic
    2.times { create_post(user: admin, topic_id: topic.id, raw: long_raw) }
    llm = DiscourseAi::Completions::Llm.proxy(Fabricate(:llm_model, max_prompt_tokens: 3_000))

    result = run(described_class, { topic_id: topic.id, post_limit: 3 }, llm:)

    expect(result[:meta]).to include(returned: 1, has_more: true)
    expect(result[:posts].first).to include(truncated: true)
    expect(result[:posts].first[:raw].length).to be < long_raw.length
    expect(llm.tokenizer.size(result.to_json)).to be <= 900

    # escaping more than doubles text like this in JSON
    html = pm(admin, target_usernames: [other_user.username], raw: "<b>&<i>&</i></b> " * 400)
    escaped = run(described_class, { topic_id: html.topic_id }, llm:)
    expect(escaped[:posts].first).to include(truncated: true, raw: start_with("<b>&"))
    expect(llm.tokenizer.size(escaped.to_json)).to be <= 900

    tiny = DiscourseAi::Completions::Llm.proxy(Fabricate(:llm_model, max_prompt_tokens: 100))
    expect(run(described_class, { topic_id: topic.id }, llm: tiny)).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.read_private_message.errors.too_large"),
    )
  end
end
