# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::Tools::CreateUserAccount do
  fab!(:admin)
  fab!(:private_topic) do
    Fabricate(:private_message_topic, user: admin, recipient: Discourse.system_user)
  end

  it "sends password setup instructions for the account created with the default active state" do
    tool =
      described_class.new(
        { username: "parity_account", name: "Parity Account", email: "parity-account@example.com" },
        bot_user: Discourse.system_user,
        llm: nil,
        context: DiscourseAi::Agents::BotContext.new(user: admin, topic: private_topic),
      )

    expect(tool.approval_parameters).to include(
      { label: "active", value: "true" },
      { label: "approved", value: "true" },
    )
    expect(tool.parameters_for_approval.with_indifferent_access).to include(
      "active" => true,
      "approved" => true,
    )
    result = tool.invoke

    expect(result).to include(created: true, active: true, approved: true)
    expect(Jobs::InvitePasswordInstructionsEmail.jobs.last.fetch("args").sole).to include(
      "user_id" => result.fetch(:user_id),
    )
  end

  it "sends password setup instructions while an account waits for activation" do
    tool =
      described_class.new(
        {
          username: "inactive_parity",
          name: "Inactive Parity Account",
          email: "inactive-parity-account@example.com",
          active: false,
        },
        bot_user: Discourse.system_user,
        llm: nil,
        context: DiscourseAi::Agents::BotContext.new(user: admin, topic: private_topic),
      )

    result = tool.invoke

    expect(result).to include(created: true, active: false)
    expect(Jobs::InvitePasswordInstructionsEmail.jobs.last.fetch("args").sole).to include(
      "user_id" => result.fetch(:user_id),
    )
  end
end
