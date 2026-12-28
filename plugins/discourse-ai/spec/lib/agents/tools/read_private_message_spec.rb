# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::ReadPrivateMessage do
  fab!(:admin)
  fab!(:other_user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:group) { Fabricate(:group, messageable_level: Group::ALIAS_LEVELS[:everyone]) }

  before { enable_current_plugin }

  def pm(user, raw: "A message about the upcoming launch", **targets)
    create_post(user:, raw:, archetype: Archetype.private_message, **targets)
  end

  def run(
    klass,
    arguments,
    llm: DiscourseAi::Completions::Llm.proxy(Fabricate(:llm_model)),
    limit: nil
  )
    context = private_conversation_context(admin)
    # the bot sets this from its tool result guard before it runs tools
    context.tool_result_token_limit = limit
    klass.new(arguments, bot_user: Discourse.system_user, llm:, context:).invoke
  end

  # the guard returns a result unchanged when the tool already cut it cleanly
  def uncut?(guard, result)
    guard.cap([result.to_json]) == [result.to_json]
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

  it "cuts a long page at whole posts, so the bot's guard never cuts it" do
    long_raw = (1..150).map { |i| "This is sentence #{i} of a long reply." }.join(" ")
    topic = pm(admin, target_usernames: [other_user.username], raw: long_raw).topic
    2.times { create_post(user: admin, topic_id: topic.id, raw: long_raw) }
    llm = DiscourseAi::Completions::Llm.proxy(Fabricate(:llm_model, max_prompt_tokens: 16_000))
    guard = DiscourseAi::Completions::ToolResultGuard.new(llm)
    one_post =
      llm.tokenizer.size(run(described_class, { topic_id: topic.id, post_limit: 1 }, llm:).to_json)

    result = run(described_class, { topic_id: topic.id, post_limit: 3 }, llm:, limit: one_post + 20)

    expect(result[:meta]).to include(returned: 1, has_more: true, next_start_post: 2)
    expect(result[:posts].first).to include(raw: long_raw, truncated: false)
    expect(uncut?(guard, result)).to eq(true)
    expect(guard.result_limit).to be < one_post * 3

    # one post longer than the limit is cut and marked; HTML more than doubles in JSON
    html = pm(admin, target_usernames: [other_user.username], raw: "<b>&<i>&</i></b> " * 400)
    escaped = run(described_class, { topic_id: html.topic_id }, llm:, limit: 300)
    expect(escaped[:posts].first).to include(truncated: true, raw: start_with("<b>&"))
    expect(llm.tokenizer.size(escaped.to_json)).to be <= 300

    expect(run(described_class, { topic_id: topic.id }, llm:, limit: 10)).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.read_private_message.errors.too_large"),
    )
  end

  it "lists a long mailbox page with a smaller per_page that reads on without a gap" do
    list = DiscourseAi::Agents::Tools::ListPrivateMessages
    8.times { |i| pm(other_user, target_usernames: [admin.username], raw: "Launch note #{i} 猫") }
    full = run(list, { per_page: 8 })
    ids = full[:messages].pluck(:topic_id)
    llm = DiscourseAi::Completions::Llm.proxy(Fabricate(:llm_model))
    limit = llm.tokenizer.size(full.to_json) / 2

    first = run(list, { per_page: 8 }, limit:)
    per_page = first[:meta][:per_page]
    second = run(list, { page: first[:meta][:page] + 1, per_page: }, limit:)

    expect(per_page).to be < 8
    expect(first[:meta]).to include(page: 0, has_more: true)
    expect(llm.tokenizer.size(first.to_json)).to be <= limit
    expect(first[:messages].pluck(:topic_id) + second[:messages].pluck(:topic_id)).to eq(
      ids.first(per_page * 2),
    )

    # page 1 of 4 starts at message 4; room for 3 gives per_page 2, page 2
    three = llm.tokenizer.size(run(list, { per_page: 3 }).to_json) + 5
    later = run(list, { page: 1, per_page: 4 }, limit: three)
    after = run(list, { page: later[:meta][:page] + 1, per_page: 2 }, limit: three)
    expect(later[:meta]).to include(page: 2, per_page: 2, has_more: true)
    expect((later[:messages] + after[:messages]).pluck(:topic_id)).to eq(ids[4, 4])
  end
end
