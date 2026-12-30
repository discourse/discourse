# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::Tools::SetSlowMode do
  fab!(:llm_model)
  fab!(:bot_user, :admin)
  let(:llm) { DiscourseAi::Completions::Llm.proxy(llm_model) }
  fab!(:topic)
  fab!(:group)

  include_context "with AI bot enabled"

  def tool(params = nil, **kwargs)
    params ||= kwargs
    described_class.new(params, bot_user: bot_user, llm: llm, context: context)
  end

  let(:context) { DiscourseAi::Agents::BotContext.new }

  it "enables slow mode with allowed groups, Markdown notice, timer, staff log, and MessageBus reload" do
    messages =
      MessageBus.track_publish("/topic/#{topic.id}") do
        result =
          tool(
            topic_id: topic.id,
            slow_mode_seconds: 600,
            duration_hours: 2,
            allowed_groups: ["@#{group.name.upcase}"],
            notice: "Keep it **civil**.<script>alert(1)</script>",
            reason: "Heated discussion",
          ).invoke

        expect(result[:status]).to eq("success")
      end

    topic.reload
    expect(topic.slow_mode_seconds).to eq(600)
    expect(topic.topic_slow_mode.allowed_group_ids).to eq([group.id])
    expect(topic.topic_slow_mode.notice).to eq("Keep it **civil**.<script>alert(1)</script>")
    expect(topic.topic_slow_mode.cooked_notice).to include("<strong>civil</strong>")
    expect(topic.topic_slow_mode.cooked_notice).not_to include("<script>")
    expect(topic.slow_mode_topic_timer).to be_present
    expect(UserHistory.last.action).to eq(UserHistory.actions[:topic_slow_mode_set])
    expect(messages.map(&:data)).to include(reload_topic: true)
  end

  it "disables slow mode and clears settings, timer, and notifies clients when slow_mode_seconds is 0" do
    topic.update!(slow_mode_seconds: 600)
    TopicSlowMode.create!(topic:, allowed_group_ids: [group.id], notice: "Hold on")
    topic.set_or_create_timer(TopicTimer.types[:clear_slow_mode], 2.hours.from_now)

    messages =
      MessageBus.track_publish("/topic/#{topic.id}") do
        result = tool(topic_id: topic.id, slow_mode_seconds: 0, reason: "Discussion calmed").invoke
        expect(result[:status]).to eq("success")
      end

    topic.reload
    expect(topic.slow_mode_seconds).to eq(0)
    expect(topic.topic_slow_mode).to be_nil
    expect(topic.slow_mode_topic_timer).to be_nil
    expect(messages.map(&:data)).to include(reload_topic: true)
  end

  it "returns a clear error for unknown or invisible groups without changing the topic" do
    unknown_result =
      tool(
        topic_id: topic.id,
        slow_mode_seconds: 600,
        allowed_groups: [group.name, "nonexistent_group"],
        reason: "Restrict replies",
      ).invoke

    expect(unknown_result[:status]).to eq("error")
    expect(unknown_result[:error]).to include("nonexistent_group")
    expect(topic.reload.slow_mode_seconds).to eq(0)

    moderator = Fabricate(:moderator)
    owners_group = Fabricate(:group, visibility_level: Group.visibility_levels[:owners])
    mod_context = DiscourseAi::Agents::BotContext.new(user: moderator)
    invisible_result =
      described_class.new(
        {
          topic_id: topic.id,
          slow_mode_seconds: 600,
          allowed_groups: [owners_group.name],
          reason: "Restrict replies",
        },
        bot_user: bot_user,
        llm: llm,
        context: mod_context,
      ).invoke

    expect(invisible_result[:status]).to eq("error")
    expect(invisible_result[:error]).to include(owners_group.name)
    expect(topic.reload.slow_mode_seconds).to eq(0)
  end

  it "returns an error for invalid topic, blank reason, invalid duration, or invalid contract params" do
    expect(tool(topic_id: -1, slow_mode_seconds: 600, reason: "Test").invoke[:status]).to eq(
      "error",
    )
    expect(tool(topic_id: topic.id, slow_mode_seconds: 600, reason: " ").invoke[:status]).to eq(
      "error",
    )
    expect(
      tool(topic_id: topic.id, slow_mode_seconds: 600, duration_hours: 0, reason: "Test").invoke[
        :status
      ],
    ).to eq("error")
    expect(tool(topic_id: topic.id, slow_mode_seconds: -5, reason: "Test").invoke[:status]).to eq(
      "error",
    )
  end

  it "returns an error when context user lacks permission" do
    regular_user = Fabricate(:user, trust_level: TrustLevel[0])
    ctx = DiscourseAi::Agents::BotContext.new(user: regular_user)
    t =
      described_class.new(
        {
          topic_id: topic.id,
          slow_mode_seconds: 600,
          allowed_groups: ["nonexistent_group"],
          reason: "test",
        },
        bot_user: bot_user,
        llm: llm,
        context: ctx,
      )
    result = t.invoke

    expect(result[:status]).to eq("error")
    expect(result[:error]).to include("not allowed")
  end
end
