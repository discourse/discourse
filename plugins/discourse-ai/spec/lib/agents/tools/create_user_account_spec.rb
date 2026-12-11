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

    result = tool.invoke

    expect(result).to include(created: true, active: true)
    expect(Jobs::InvitePasswordInstructionsEmail.jobs.last.fetch("args").sole).to include(
      "user_id" => result.fetch(:user_id),
    )
  end
end
