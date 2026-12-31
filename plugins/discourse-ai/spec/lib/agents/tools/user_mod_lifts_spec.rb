# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::UnsuspendUser do
  fab!(:admin)
  fab!(:moderator)
  fab!(:approver, :moderator)
  fab!(:regular_user, :user)
  fab!(:ai_agent)

  let(:unsuspend_tool) { DiscourseAi::Agents::Tools::UnsuspendUser }
  let(:unsilence_tool) { DiscourseAi::Agents::Tools::UnsilenceUser }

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

  def approval(tool_name, parameters)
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
      reviewable_by_moderator: true,
    )
  end

  it "enforces staff permissions, private conversations, and schema rules before approval" do
    expect([unsuspend_tool.name, unsilence_tool.name]).to eq(
      %w[discourse_unsuspend_user discourse_unsilence_user],
    )
    expect([unsuspend_tool, unsilence_tool].map(&:mandatory_approval?)).to all(eq(true))
    expect([unsuspend_tool, unsilence_tool].map(&:reviewable_by_moderator?)).to all(eq(true))
    expect(unsuspend_tool.signature.dig(:json_schema, "properties").keys).to contain_exactly(
      "username",
    )
    expect(unsilence_tool.signature.dig(:json_schema, "properties").keys).to contain_exactly(
      "username",
    )

    public_context =
      DiscourseAi::Agents::BotContext.new(user: moderator, topic: Fabricate(:topic), messages: [])
    public_call =
      unsuspend_tool.new(
        { username: regular_user.username },
        bot_user: Discourse.system_user,
        llm: nil,
        context: public_context,
      )

    expect(unsuspend_tool.available_for_context?(public_context)).to eq(false)
    expect(unsuspend_tool.available_for_context?(private_conversation_context(regular_user))).to eq(
      false,
    )
    expect(unsuspend_tool.available_for_context?(private_conversation_context(moderator))).to eq(
      true,
    )

    rejected = [
      public_call,
      tool(unsuspend_tool, regular_user, { username: regular_user.username }),
      tool(unsilence_tool, regular_user, { username: regular_user.username }),
      tool(unsuspend_tool, moderator, { username: "nonexistent_user" }),
      tool(unsilence_tool, moderator, { username: "nonexistent_user" }),
      tool(unsuspend_tool, moderator, { username: admin.username }),
      tool(unsilence_tool, moderator, { username: admin.username }),
      tool(unsuspend_tool, moderator, { username: regular_user.username }),
      tool(unsilence_tool, moderator, { username: regular_user.username }),
    ]
    expect(rejected.map { it.validation_error&.dig(:status) }).to all(eq("error"))

    # Expired restrictions are already inactive and must not queue no-op approvals.
    regular_user.update!(
      suspended_at: 2.days.ago,
      suspended_till: 1.hour.ago,
      silenced_till: 1.hour.ago,
    )
    expect(
      tool(unsuspend_tool, moderator, { username: regular_user.username }).validation_error&.dig(
        :status,
      ),
    ).to eq("error")
    expect(
      tool(unsilence_tool, moderator, { username: regular_user.username }).validation_error&.dig(
        :status,
      ),
    ).to eq("error")

    regular_user.update!(
      suspended_at: 1.hour.ago,
      suspended_till: 2.days.from_now,
      silenced_till: 2.days.from_now,
    )
    moderator.update!(suspended_at: 1.hour.ago, suspended_till: 2.days.from_now)
    expect(
      tool(unsuspend_tool, moderator, { username: regular_user.username }).validation_error,
    ).to be_nil
    expect(
      tool(unsilence_tool, moderator, { username: regular_user.username }).validation_error,
    ).to be_nil
    expect(tool(unsuspend_tool, admin, { username: moderator.username }).validation_error).to be_nil
  end

  it "lifts suspension and silence only after staff approval and attributes the audit log to the approver" do
    regular_user.update!(
      suspended_at: 1.hour.ago,
      suspended_till: 2.days.from_now,
      silenced_till: 2.days.from_now,
    )

    expect(
      tool(unsuspend_tool, moderator, { username: regular_user.username }).invoke[:status],
    ).to eq("error")
    expect(
      tool(unsilence_tool, moderator, { username: regular_user.username }).invoke[:status],
    ).to eq("error")
    expect(regular_user.reload).to be_suspended
    expect(regular_user).to be_silenced

    unsuspend_reviewable = approval(unsuspend_tool.name, { "username" => regular_user.username })
    unsuspend_reviewable.perform(approver, :approve)
    expect(regular_user.reload).not_to be_suspended
    expect(
      UserHistory.where(
        action: UserHistory.actions[:unsuspend_user],
        target_user_id: regular_user.id,
        acting_user_id: approver.id,
        reviewable_id: unsuspend_reviewable.id,
      ).count,
    ).to eq(1)

    repeat_unsuspend = approval(unsuspend_tool.name, { "username" => regular_user.username })
    expect(
      tool(
        unsuspend_tool,
        approver,
        { username: regular_user.username },
        reviewable_id: repeat_unsuspend.id,
      ).invoke[
        :changed
      ],
    ).to eq(false)
    expect(
      UserHistory.where(
        action: UserHistory.actions[:unsuspend_user],
        target_user_id: regular_user.id,
      ).count,
    ).to eq(1)

    unsilence_reviewable = approval(unsilence_tool.name, { "username" => regular_user.username })
    unsilence_reviewable.perform(approver, :approve)
    expect(regular_user.reload).not_to be_silenced
    expect(
      UserHistory.where(
        action: UserHistory.actions[:unsilence_user],
        target_user_id: regular_user.id,
        acting_user_id: approver.id,
        reviewable_id: unsilence_reviewable.id,
      ).count,
    ).to eq(1)

    repeat_unsilence = approval(unsilence_tool.name, { "username" => regular_user.username })
    expect(
      tool(
        unsilence_tool,
        approver,
        { username: regular_user.username },
        reviewable_id: repeat_unsilence.id,
      ).invoke[
        :changed
      ],
    ).to eq(false)
    expect(
      UserHistory.where(
        action: UserHistory.actions[:unsilence_user],
        target_user_id: regular_user.id,
      ).count,
    ).to eq(1)

    # A restriction that expires while approval is pending must be a no-op with no new history.
    regular_user.update!(
      suspended_at: 2.days.ago,
      suspended_till: 1.hour.ago,
      silenced_till: 1.hour.ago,
    )
    expired_unsuspend = approval(unsuspend_tool.name, { "username" => regular_user.username })
    expect(
      tool(
        unsuspend_tool,
        approver,
        { username: regular_user.username },
        reviewable_id: expired_unsuspend.id,
      ).invoke[
        :changed
      ],
    ).to eq(false)
    expired_unsilence = approval(unsilence_tool.name, { "username" => regular_user.username })
    expect(
      tool(
        unsilence_tool,
        approver,
        { username: regular_user.username },
        reviewable_id: expired_unsilence.id,
      ).invoke[
        :changed
      ],
    ).to eq(false)
    expect(
      UserHistory.where(
        action: UserHistory.actions[:unsuspend_user],
        target_user_id: regular_user.id,
      ).count,
    ).to eq(1)
    expect(
      UserHistory.where(
        action: UserHistory.actions[:unsilence_user],
        target_user_id: regular_user.id,
      ).count,
    ).to eq(1)

    # A moderator cannot approve lifting a restriction on another staff member.
    moderator.update!(suspended_at: 1.hour.ago, suspended_till: 2.days.from_now)
    staff_reviewable = approval(unsuspend_tool.name, { "username" => moderator.username })
    expect { staff_reviewable.perform(approver, :approve) }.to raise_error(Discourse::InvalidAccess)
    expect(moderator.reload).to be_suspended
    expect(staff_reviewable.reload).to be_pending

    staff_reviewable.perform(admin, :approve)
    expect(moderator.reload).not_to be_suspended
  end
end
