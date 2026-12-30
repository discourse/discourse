# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::CreateUserAccount do
  fab!(:admin)
  fab!(:approver, :admin)
  fab!(:moderator)
  fab!(:ai_agent)
  fab!(:inactive_user) { Fabricate(:user, active: false, approved: false) }

  let(:create_tool) { DiscourseAi::Agents::Tools::CreateUserAccount }
  let(:activation_tool) { DiscourseAi::Agents::Tools::ManageUserActivation }

  def tool(klass, actor, parameters, reviewable_id: nil)
    context =
      if reviewable_id
        DiscourseAi::Agents::BotContext.new(user: actor, messages: [])
      else
        private_conversation_context(actor)
      end
    context.reviewable_id = reviewable_id
    klass.new(parameters, bot_user: Discourse.system_user, llm: nil, context:)
  end

  def approval(tool_name, parameters, reviewable_by_moderator:)
    action =
      AiToolAction.create!(
        tool_name:,
        tool_parameters: parameters,
        ai_agent:,
        bot_user_id: Discourse.system_user.id,
      )
    ReviewableAiToolAction.needs_review!(
      target: action,
      created_by: Discourse.system_user,
      reviewable_by_moderator:,
    )
  end

  it "rejects invalid, unauthorized, or public-topic user admin writes before approval" do
    expect([create_tool.name, activation_tool.name]).to eq(
      %w[discourse_create_user discourse_manage_user_activation],
    )
    expect([create_tool, activation_tool].map(&:mandatory_approval?)).to all(eq(true))
    expect(create_tool.reviewable_by_moderator?).to eq(false)
    expect(activation_tool.reviewable_by_moderator?).to eq(true)
    expect(activation_tool.signature.dig(:json_schema, "properties").keys).to contain_exactly(
      "username",
      "action",
    )

    public_context =
      DiscourseAi::Agents::BotContext.new(user: admin, topic: Fabricate(:topic), messages: [])
    public_call =
      create_tool.new(
        {
          username: "public_new",
          email: "public_new@example.com",
          name: "Public New",
          password: "a-very-strong-password-123",
        },
        bot_user: Discourse.system_user,
        llm: nil,
        context: public_context,
      )

    rejected = [
      public_call,
      tool(
        create_tool,
        moderator,
        {
          username: "mod_new",
          email: "mod_new@example.com",
          name: "Mod New",
          password: "a-very-strong-password-123",
        },
      ),
      tool(
        create_tool,
        admin,
        { username: "short_pw", email: "short_pw@example.com", name: "Short Pw", password: "123" },
      ),
      tool(activation_tool, moderator, { username: "nonexistent_user", action: "activate" }),
      tool(activation_tool, moderator, { username: admin.username, action: "deactivate" }),
    ]

    expect(create_tool.available_for_context?(public_context)).to eq(false)
    expect(create_tool.available_for_context?(private_conversation_context(moderator))).to eq(false)
    expect(rejected.map { it.validation_error&.dig(:status) }).to all(eq("error"))
    expect(
      tool(
        activation_tool,
        moderator,
        { username: inactive_user.username, action: "activate_and_approve" },
      ).validation_error,
    ).to be_nil

    staged = Fabricate(:staged, email: "staged_convert@example.com")
    expect(
      tool(
        create_tool,
        admin,
        {
          username: "staged_converted",
          email: staged.email,
          name: "Staged Converted",
          password: "a-very-strong-password-123",
        },
      ).validation_error,
    ).to be_nil
    expect(
      tool(
        create_tool,
        admin,
        { username: "blank_pw", email: "blank_pw@example.com", name: "Blank Pw", password: "   " },
      ).validation_error&.dig(:status),
    ).to eq("error")
  end

  it "masks credentials in approval previews and creates, activates, approves, and deactivates users once approved" do
    preview =
      tool(
        create_tool,
        admin,
        {
          username: "alice_new",
          email: "alice_new@example.com",
          name: "Alice 猫",
          password: "super-secret-password-99",
          invite_code: "secret-invite-42",
        },
      )
    expect(preview.approval_parameters).to include(
      { label: "username", value: "alice_new" },
      { label: "password", value: "[FILTERED]" },
      { label: "invite_code", value: "[FILTERED]" },
    )
    expect(preview.approval_parameters.to_s).not_to include(
      "super-secret-password-99",
      "secret-invite-42",
    )

    create_review =
      approval(
        create_tool.name,
        {
          username: "alice_new",
          email: "alice_new@example.com",
          name: "Alice 猫",
          password: "super-secret-password-99",
        },
        reviewable_by_moderator: false,
      )
    expect(Reviewable.viewable_by(moderator).exists?(id: create_review.id)).to eq(false)
    serialized =
      ReviewableAiToolActionSerializer.new(
        create_review,
        scope: Guardian.new(admin),
        root: false,
      ).as_json
    expect(serialized[:tool_parameters]["password"]).to eq("[FILTERED]")
    create_review.perform(approver, :approve)
    expect(create_review.target.reload.tool_parameters["password"]).to eq("[FILTERED]")
    created = User.find_by!(username: "alice_new")
    expect(created).to be_active
    expect(created).to be_approved

    activate_review =
      approval(
        activation_tool.name,
        { username: inactive_user.username, action: "activate_and_approve" },
        reviewable_by_moderator: true,
      )
    activate_review.perform(moderator, :approve)
    inactive_user.reload
    expect(inactive_user).to be_active
    expect(inactive_user).to be_approved

    deactivate_review =
      approval(
        activation_tool.name,
        { username: inactive_user.username, action: "deactivate" },
        reviewable_by_moderator: true,
      )
    deactivate_review.perform(moderator, :approve)
    expect(inactive_user.reload).not_to be_active
    expect(UserHistory.where(action: UserHistory.actions[:deactivate_user]).last.context).to eq(
      "AI agent user activation",
    )
  end
end
