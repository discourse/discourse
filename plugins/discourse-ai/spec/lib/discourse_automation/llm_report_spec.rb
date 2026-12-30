# frozen_string_literal: true

return if !defined?(DiscourseAutomation)

describe DiscourseAutomation do
  let(:automation) { Fabricate(:automation, script: "llm_report", enabled: true) }

  fab!(:llm_model)

  fab!(:user)
  fab!(:post)

  def add_automation_field(name, value, type: "text")
    automation.fields.create!(
      component: type,
      name: name,
      metadata: {
        value: value,
      },
      target: "script",
    )
  end

  before { enable_current_plugin }

  it "can trigger via automation" do
    add_automation_field("sender", user.username, type: "user")
    add_automation_field("receivers", [user.username], type: "email_group_user")
    add_automation_field(
      "agent_id",
      DiscourseAi::Agents::Agent.system_agents[DiscourseAi::Agents::ReportRunner],
    )

    add_automation_field("model", llm_model.id)
    add_automation_field("title", "Weekly report")

    DiscourseAi::Completions::Llm.with_prepared_responses(["An Amazing Report!!!"]) do
      automation.trigger!
    end

    pm = Topic.where(title: "Weekly report").first
    expect(pm.posts.first.raw).to eq("An Amazing Report!!!")
  end

  it "can target a topic" do
    add_automation_field("sender", user.username, type: "user")
    add_automation_field("topic_id", "#{post.topic_id}")
    add_automation_field(
      "agent_id",
      DiscourseAi::Agents::Agent.system_agents[DiscourseAi::Agents::ReportRunner],
    )
    add_automation_field("model", llm_model.id)

    DiscourseAi::Completions::Llm.with_prepared_responses(["An Amazing Report!!!"]) do
      automation.trigger!
    end

    expect(post.topic.reload.ordered_posts.last.raw).to eq("An Amazing Report!!!")
  end

  it "keeps the originally selected sender and receivers when usernames change during generation" do
    sender = Fabricate(:user, username: "rep_sender")
    receiver = Fabricate(:user, username: "rep_receiver")
    add_automation_field("sender", sender.username, type: "user")
    add_automation_field("receivers", [receiver.username], type: "email_group_user")
    add_automation_field(
      "agent_id",
      DiscourseAi::Agents::Agent.system_agents[DiscourseAi::Agents::ReportRunner],
    )
    add_automation_field("model", llm_model.id)
    add_automation_field("title", "Weekly report")

    freed_receiver_username = receiver.username
    reclaimed_receiver = nil
    bot = Object.new
    bot.define_singleton_method(:reply) do |_ctx, llm_args: nil, &blk|
      sender.update!(username: "sender_renamed")
      receiver.update!(username: "receiver_renamed")
      reclaimed_receiver = Fabricate(:user, username: freed_receiver_username)
      blk.call("An Amazing Report!!!", nil, nil)
    end
    DiscourseAi::Agents::Bot.stubs(:as).returns(bot)

    automation.trigger!

    report = Topic.where(title: "Weekly report").first
    expect(report.user_id).to eq(sender.id)
    expect(report.allowed_users.pluck(:id)).to include(receiver.id)
    expect(report.allowed_users.pluck(:id)).not_to include(reclaimed_receiver.id)
  end
end
