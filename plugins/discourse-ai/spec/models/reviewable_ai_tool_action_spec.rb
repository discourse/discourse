# frozen_string_literal: true

module ExternalReviewablePlugin
  class ExternalEcho < DiscourseAi::Agents::Tools::Tool
    def self.signature
      { name: name, description: "Echoes an option", parameters: [] }
    end

    def self.name
      "ExternalEcho"
    end

    def self.accepted_options
      [option(:greeting, type: :string)]
    end

    def invoke
      return error_response("no greeting") if options[:greeting] != "hello"

      { status: "success" }
    end
  end
end

RSpec.describe ReviewableAiToolAction do
  fab!(:admin)
  fab!(:ai_agent)
  fab!(:topic)

  let(:bot_user) { Discourse.system_user }

  include_context "with AI bot enabled"

  before { ai_agent.reload }

  def create_tool_action(tool_name: "close_topic", params: nil, post_id: nil, tool_options: {})
    params ||= { topic_id: topic.id, closed: true, reason: "Off-topic" }
    AiToolAction.create!(
      tool_name: tool_name,
      tool_parameters: params,
      tool_options: tool_options,
      ai_agent: ai_agent,
      bot_user_id: bot_user.id,
      post_id: post_id,
    )
  end

  def create_reviewable(tool_action)
    reviewable =
      described_class.needs_review!(
        target: tool_action,
        created_by: bot_user,
        reviewable_by_moderator: true,
        payload: {
          agent_name: "Test Agent",
          reason: "Off-topic",
        },
      )
    reviewable.add_score(
      Discourse.system_user,
      ReviewableScore.types[:needs_approval],
      force_review: true,
    )
    reviewable
  end

  def theme_install_proposal(url)
    source = Fabricate(:private_message_post, user: admin, recipient: bot_user)
    SiteSetting.ai_bot_allowed_groups = Group::AUTO_GROUPS[:logged_in_users].to_s
    reviewable =
      create_reviewable(
        create_tool_action(
          tool_name: "discourse_install_theme",
          post_id: source.id,
          params: {
            remote_url: url,
            confirm_external_code: true,
            confirm_run_migrations: true,
            repository_approval:
              I18n.t(
                "discourse_ai.reviewables.ai_tool_action.mutable_repository_approval",
                repository: url,
                ref: "default branch",
              ),
          },
        ),
      )
    ai_agent.update!(
      tools: ["InstallTheme"],
      allowed_group_ids: [Group::AUTO_GROUPS[:everyone]],
      allow_personal_messages: true,
    )
    reviewable.update!(payload: reviewable.payload.merge("requester_user_id" => admin.id))
    approval_post =
      Fabricate(
        :post,
        topic: source.topic,
        user: bot_user,
        raw: "<div data-ai-tool-approval-reviewable-id='#{reviewable.id}'></div>",
      )
    [reviewable, approval_post]
  end

  it "keeps a running theme install's late result without fetching the theme again" do
    url = "https://example.com/approved-theme.git"
    theme = Fabricate(:theme)
    reviewable, approval_post = theme_install_proposal(url)
    job = Jobs::ExecuteApprovedAiToolAction.new
    RemoteTheme
      .expects(:import_theme)
      .once
      .with do |repository, user, **|
        expect(DB.transaction_open?).to eq(false)
        reviewable.reload.update_column(:updated_at, 2.hours.ago)
        job.execute(reviewable_id: reviewable.id)
        expect(reviewable.reload.payload.dig("tool_execution", "status")).to eq("unknown")
        repository == url && user == admin
      end
      .returns(theme)

    reviewable.perform(admin, :approve, post_id: approval_post.id)

    expect(reviewable.reload).to be_approved
    expect(reviewable.payload.dig("tool_execution", "status")).to eq("pending")

    2.times { job.execute(reviewable_id: reviewable.id) }
    expect(reviewable.reload.payload.fetch("tool_execution")).to include(
      "status" => "succeeded",
      "result" => include("theme" => include("id" => theme.id)),
    )
    expect(reviewable.payload.dig("continuation", "tool_result", "theme", "id")).to eq(theme.id)
  end

  it "recovers a missed theme follow-up without executing the approved mutation again" do
    url = "https://example.com/approved-theme.git"
    theme = Fabricate(:theme)
    reviewable, approval_post = theme_install_proposal(url)
    RemoteTheme.expects(:import_theme).once.returns(theme)
    reviewable.perform(admin, :approve, post_id: approval_post.id)
    job = Jobs::ExecuteApprovedAiToolAction.new
    job.execute(reviewable_id: reviewable.id)
    Jobs::ResumeAiToolApproval.clear
    expect(reviewable.reload.payload.dig("tool_execution", "status")).to eq("succeeded")

    expect_enqueued_with(job: :resume_ai_tool_approval, args: { reviewable_id: reviewable.id }) do
      job.execute({})
    end

    ai_agent.update!(allow_personal_messages: false)
    Jobs::ResumeAiToolApproval.new.execute(reviewable_id: reviewable.id)

    expect_not_enqueued_with(
      job: :resume_ai_tool_approval,
      args: {
        reviewable_id: reviewable.id,
      },
    ) { job.execute({}) }
  end

  it "moves on from a saved follow-up whose model is no longer available" do
    url = "https://example.com/approved-theme.git"
    older, older_post = theme_install_proposal(url)
    newer, newer_post = theme_install_proposal(url)
    SiteSetting.ai_default_llm_model = ""
    ai_agent.update!(default_llm: nil)
    [[older, older_post], [newer, newer_post]].each do |reviewable, approval_post|
      reviewable.perform(admin, :approve, post_id: approval_post.id)
      reviewable.update!(
        payload:
          reviewable.payload.merge(
            "tool_execution" => {
              "status" => "succeeded",
            },
            "visibility_user_id" => admin.id,
          ),
      )
    end

    Jobs::ResumeAiToolApproval.new.execute(reviewable_id: older.id)

    expect(older.reload.payload).to include("continuation_failed_at" => a_kind_of(String))
    newer.update!(payload: newer.payload.merge("llm_model_id" => Fabricate(:llm_model).id))
    newer_post.custom_fields[DiscourseAi::AiBot::POST_AI_AGENT_ID_FIELD] = ai_agent.id
    newer_post.save_custom_fields
    stub_const(Jobs::ExecuteApprovedAiToolAction, :BATCH_SIZE, 1) do
      expect_enqueued_with(job: :resume_ai_tool_approval, args: { reviewable_id: newer.id }) do
        Jobs::ExecuteApprovedAiToolAction.new.execute({})
      end
    end

    reply = "The theme result is ready."
    DiscourseAi::Completions::Llm.with_prepared_responses([reply]) do
      Jobs::ResumeAiToolApproval.new.execute(reviewable_id: newer.id)
    end
    expect(newer_post.reload.raw).to include(reply)
  end

  it "records a pending theme approval failure when its tool configuration changed" do
    reviewable, approval_post = theme_install_proposal("https://example.com/approved-theme.git")
    reviewable.perform(admin, :approve, post_id: approval_post.id)
    ai_agent.update!(tools: [])
    RemoteTheme.expects(:import_theme).never

    Jobs::ExecuteApprovedAiToolAction.new.execute(reviewable_id: reviewable.id)

    expect(reviewable.reload.payload.dig("tool_execution", "result")).to eq(
      "status" => "error",
      "error" => I18n.t("discourse_ai.reviewables.ai_tool_action.tool_configuration_changed"),
    )
  end

  it "does not fetch a theme after the approving administrator loses permission" do
    reviewable, approval_post = theme_install_proposal("https://example.com/approved-theme.git")
    reviewable.perform(admin, :approve, post_id: approval_post.id)
    admin.update!(admin: false, moderator: true)
    RemoteTheme.expects(:import_theme).never

    Jobs::ExecuteApprovedAiToolAction.new.execute(reviewable_id: reviewable.id)

    expect(reviewable.reload.payload.fetch("tool_execution")).to include(
      "status" => "failed",
      "result" => {
        "status" => "error",
        "error" => I18n.t("invalid_access"),
      },
    )
  end

  it "records an interrupted approved theme execution without dispatching it again" do
    action = create_tool_action(tool_name: "discourse_sync_remote_theme", params: {})
    reviewable = create_reviewable(action)
    reviewable.update!(
      status: :approved,
      payload:
        reviewable.payload.merge(
          "tool_execution" => {
            "status" => "running",
            "performer_id" => admin.id,
          },
        ),
      updated_at: 2.hours.ago,
    )

    job = Jobs::ExecuteApprovedAiToolAction.new
    expect_enqueued_with(
      job: :execute_approved_ai_tool_action,
      args: {
        reviewable_id: reviewable.id,
      },
    ) { job.execute({}) }
    job.execute(reviewable_id: reviewable.id)

    expect(reviewable.reload.payload.fetch("tool_execution")).to include(
      "status" => "unknown",
      "result" => {
        "status" => "unknown",
        "error" =>
          I18n.t("discourse_ai.reviewables.ai_tool_action.background_execution_interrupted"),
      },
    )
  end

  it "lets authorized staff open approvals from whispers while excluding them from public results" do
    SiteSetting.whispers_allowed_groups = Group::AUTO_GROUPS[:admins]
    source = Fabricate(:post, post_type: Post.types[:whisper])
    reviewable = create_reviewable(create_tool_action(post_id: source.id))
    approvals = Reviewable.viewable_by(admin, preload: false)

    expect(approvals).to exist(reviewable.id)
    expect(approvals.excluding_private_conversations).not_to exist(reviewable.id)
    expect(Reviewable.viewable_by(Fabricate(:moderator), preload: false)).not_to exist(
      reviewable.id,
    )
  end

  it "checks the current category when a proposed action's source post moves" do
    reviewer = Fabricate(:moderator)
    source = Fabricate(:post)
    restricted_category = Fabricate(:private_category, group: Fabricate(:group))
    destination = Fabricate(:topic, category: restricted_category)
    reviewable = create_reviewable(create_tool_action(post_id: source.id))

    expect(Reviewable.viewable_by(reviewer, preload: false)).to exist(reviewable.id)

    source.update!(topic: destination)

    expect(Reviewable.viewable_by(reviewer, preload: false)).not_to exist(reviewable.id)
  end

  it "keeps older direct-message approvals visible to the recorded requester" do
    SiteSetting.chat_enabled = true
    channel = Fabricate(:direct_message_channel, users: [admin, bot_user])
    source = Fabricate(:chat_message, chat_channel: channel, user: admin)
    reviewable = create_reviewable(create_tool_action)
    reviewable.update!(
      payload:
        reviewable.payload.merge("chat_message_id" => source.id, "visibility_user_id" => admin.id),
    )

    approvals = Reviewable.viewable_by(admin, preload: false)
    expect(approvals).to exist(reviewable.id)
    expect(approvals.excluding_private_conversations).not_to exist(reviewable.id)
    expect(Reviewable.viewable_by(Fabricate(:moderator), preload: false)).not_to exist(
      reviewable.id,
    )

    SiteSetting.discourse_ai_enabled = false
    expect(Reviewable.viewable_by(admin, preload: false)).not_to exist(reviewable.id)

    SiteSetting.discourse_ai_enabled = true
    channel.chatable.direct_message_users.find_by!(user: admin).destroy!
    expect(Reviewable.viewable_by(admin, preload: false)).not_to exist(reviewable.id)
  end

  it "does not let MCP moderation resolve an Agent tool approval" do
    reviewable = create_reviewable(create_tool_action)
    reviewable.update!(payload: reviewable.payload.merge("reviewer_user_id" => admin.id))
    token =
      McpOauthAccessToken.new(
        user: admin,
        scopes: %w[mcp:moderation:write mcp:private-messages:read mcp:private-messages:write],
      )

    expect do
      DiscourseMcp::Tools::PerformReviewableAction.call(
        request_context: DiscourseMcp::RequestContext.new(token),
        arguments: {
          "reviewable_id" => reviewable.id,
          "action_id" => "reject",
          "confirm" => true,
        },
      )
    end.to raise_error(DiscourseMcp::ToolError, I18n.t("mcp.errors.reviewable_action_unavailable"))
    expect(reviewable.reload).to be_pending
  end

  describe "#created_new!" do
    fab!(:private_category_group, :group)
    fab!(:private_category) { Fabricate(:private_category, group: private_category_group) }
    fab!(:private_topic) { Fabricate(:topic, category: private_category) }
    fab!(:private_post) { Fabricate(:post, topic: private_topic) }

    it "scopes the reviewable to the target post's topic and category" do
      tool_action = create_tool_action(post_id: private_post.id)
      reviewable = create_reviewable(tool_action)

      expect(reviewable.topic).to eq(private_topic)
      expect(reviewable.category).to eq(private_category)
    end

    it "leaves topic and category blank when the target action has no post" do
      tool_action = create_tool_action(post_id: nil)
      reviewable = create_reviewable(tool_action)

      expect(reviewable.topic).to be_nil
      expect(reviewable.category).to be_nil
    end
  end

  describe "#build_actions" do
    it "has approve and reject actions when pending" do
      tool_action = create_tool_action
      reviewable = create_reviewable(tool_action)

      actions = Reviewable::Actions.new(reviewable, Guardian.new(admin), {})
      reviewable.build_actions(actions, Guardian.new(admin), {})

      expect(actions.has?(:approve)).to eq(true)
      expect(actions.has?(:reject)).to eq(true)
    end

    it "only offers rejection for a legacy suspension without an account binding" do
      target_user = Fabricate(:user)
      reviewable =
        create_reviewable(
          create_tool_action(
            tool_name: "suspend_user",
            params: {
              username: target_user.username,
              duration_days: 1,
              reason: "Spam",
            },
          ),
        )

      actions = Reviewable::Actions.new(reviewable, admin.guardian, {})
      reviewable.build_actions(actions, admin.guardian, {})

      expect(actions.has?(:approve)).to eq(false)
      expect(actions.has?(:reject)).to eq(true)
      expect { reviewable.perform(admin, :approve) }.to raise_error(Reviewable::InvalidAction)
      expect(reviewable.reload).to be_pending
      expect(reviewable.perform(admin, :reject)).to be_success
      expect(target_user.reload).not_to be_suspended
    end

    it "returns no actions when not pending" do
      tool_action = create_tool_action
      reviewable = create_reviewable(tool_action)
      reviewable.status = Reviewable.statuses[:approved]

      actions = Reviewable::Actions.new(reviewable, Guardian.new(admin), {})
      reviewable.build_actions(actions, Guardian.new(admin), {})

      expect(actions.has?(:approve)).to eq(false)
      expect(actions.has?(:reject)).to eq(false)
    end

    it "returns no actions for a user who cannot see the review queue" do
      tool_action = create_tool_action
      reviewable = create_reviewable(tool_action)
      regular_user = Fabricate(:user)

      actions = Reviewable::Actions.new(reviewable, Guardian.new(regular_user), {})
      reviewable.build_actions(actions, Guardian.new(regular_user), {})

      expect(actions.has?(:approve)).to eq(false)
      expect(actions.has?(:reject)).to eq(false)
    end

    it "returns actions for a category group moderator scoped to the reviewable's category" do
      category = Fabricate(:category)
      post = Fabricate(:post, topic: Fabricate(:topic, category: category))
      tool_action = create_tool_action(post_id: post.id)
      reviewable = create_reviewable(tool_action)

      SiteSetting.enable_category_group_moderation = true
      group = Fabricate(:group)
      Fabricate(:category_moderation_group, category:, group:)
      group_moderator = Fabricate(:user, groups: [group])

      actions = Reviewable::Actions.new(reviewable, Guardian.new(group_moderator), {})
      reviewable.build_actions(actions, Guardian.new(group_moderator), {})

      expect(actions.has?(:approve)).to eq(true)
      expect(actions.has?(:reject)).to eq(true)
    end
  end

  describe "#perform_approve" do
    it "rebuilds an externally registered tool with the options queued with the action" do
      DiscourseAi.register_tools(
        [ExternalReviewablePlugin::ExternalEcho],
        plugin: Plugin::Instance.new,
      )
      tool_action =
        create_tool_action(
          tool_name: "ExternalEcho",
          params: {
          },
          tool_options: {
            greeting: "hello",
          },
        )
      reviewable = create_reviewable(tool_action)

      expect(reviewable.perform(admin, :approve).success?).to eq(true)
    ensure
      DiscoursePluginRegistry._raw_external_ai_tools.reject! do |entry|
        entry[:value] == ExternalReviewablePlugin::ExternalEcho
      end
    end

    it "executes the tool and transitions to approved" do
      tool_action = create_tool_action
      reviewable = create_reviewable(tool_action)

      result = reviewable.perform(admin, :approve)

      expect(result.success?).to eq(true)
      expect(result.transition_to).to eq(:approved)
      expect(topic.reload.closed).to eq(true)
    end

    it "rechecks requester permissions and Agent tool selection when another staff member approves" do
      ai_agent.update!(tools: ["SetTopicPin"], allowed_group_ids: [Group::AUTO_GROUPS[:everyone]])
      requester = Fabricate(:moderator)
      tool_action =
        create_tool_action(
          tool_name: "discourse_set_topic_pin",
          params: {
            topic_id: topic.id,
            mode: "global",
          },
        )
      reviewable = create_reviewable(tool_action)
      reviewable.update!(payload: reviewable.payload.merge("requester_user_id" => requester.id))
      requester.update!(moderator: false)

      expect { reviewable.perform(admin, :approve) }.to raise_error(Discourse::InvalidAccess)
      expect(reviewable.reload).to be_pending
      expect(topic.reload.pinned_at).to be_nil

      requester.update!(moderator: true)
      ai_agent.update!(tools: [])
      expect { reviewable.perform(admin, :approve) }.to raise_error(Discourse::InvalidAccess)
      expect(reviewable.reload).to be_pending

      ai_agent.update!(tools: ["SetTopicPin"])
      expect(reviewable.perform(admin, :approve)).to be_success
      expect(topic.reload).to be_pinned_globally
    end

    it "uses the source conversation when approving a personal message reply" do
      ai_agent.update!(
        tools: ["ReplyPrivateMessage"],
        allowed_group_ids: [Group::AUTO_GROUPS[:everyone]],
      )
      source = Fabricate(:private_message_post, user: admin, recipient: bot_user)
      reply = "A reply approved by the original requester."
      tool_action =
        create_tool_action(
          tool_name: "discourse_reply_private_message",
          post_id: source.id,
          params: {
            topic_id: source.topic_id,
            raw: reply,
            approval_audience_group_ids: [],
            approval_audience_user_ids: source.topic.all_allowed_users.pluck(:id),
          },
        )
      reviewable = create_reviewable(tool_action)
      reviewable.update!(payload: reviewable.payload.merge("requester_user_id" => admin.id))

      other_admin = Fabricate(:admin)
      expect { reviewable.perform(other_admin, :approve) }.to raise_error(Reviewable::InvalidAction)

      ai_agent.update!(allow_personal_messages: false)
      expect { reviewable.perform(admin, :approve) }.to raise_error(Discourse::InvalidAccess)
      expect(reviewable.reload).to be_pending

      ai_agent.update!(allow_personal_messages: true)
      expect(reviewable.perform(admin, :approve).success?).to eq(true)
      expect(source.topic.posts.last).to have_attributes(user_id: admin.id, raw: reply)
    end

    it "executes inline approval from the bot post containing its approval card" do
      source_post = Fabricate(:post, topic: topic)
      tool_action = create_tool_action(post_id: source_post.id)
      reviewable = create_reviewable(tool_action)
      approval_post =
        Fabricate(
          :post,
          topic: topic,
          user: bot_user,
          raw: "<div data-ai-tool-approval-reviewable-id='#{reviewable.id}'></div>",
        )

      result = nil
      expect { result = reviewable.perform(admin, :approve, post_id: approval_post.id) }.to change {
        Jobs::ResumeAiToolApproval.jobs.size
      }.by(1)

      expect(reviewable.reload.payload["continuation"]).to include("post_id" => approval_post.id)
      expect(result.success?).to eq(true)
      expect(result.transition_to).to eq(:approved)
      expect(topic.reload.closed).to eq(true)
    end

    it "creates a category from an approval card authored by the agent's user" do
      agent_user = ai_agent.user
      source_post = Fabricate(:post, topic: topic)
      tool_action =
        create_tool_action(
          tool_name: "create_category",
          params: {
            name: "Bug reports",
            reason: "Collect bug reports",
          },
          post_id: source_post.id,
        )
      reviewable = create_reviewable(tool_action)
      approval_post =
        Fabricate(
          :post,
          topic: topic,
          user: agent_user,
          raw: "<div data-ai-tool-approval-reviewable-id='#{reviewable.id}'></div>",
        )

      reviewable.perform(admin, :approve, post_id: approval_post.id)

      expect(reviewable.reload).to be_approved
      expect(Category.find_by!(name: "Bug reports").user_id).to eq(admin.id)
    end

    it "changes category permissions as the approver" do
      category = Fabricate(:category)
      tool_action =
        create_tool_action(
          tool_name: "set_category_permissions",
          params: {
            category_id: category.id,
            create_reply_see_groups: ["staff"],
            reason: "Staff only",
          },
        )

      result = create_reviewable(tool_action).perform(admin, :approve)

      expect(result.transition_to).to eq(:approved)
      expect(category.reload.read_restricted).to eq(true)
      expect(
        UserHistory.exists?(
          acting_user_id: admin.id,
          action: UserHistory.actions[:change_category_settings],
          category_id: category.id,
        ),
      ).to eq(true)
    end

    it "updates a category from an approval saved under the old function name" do
      category = Fabricate(:category)
      tool_action =
        create_tool_action(
          tool_name: "edit_category",
          params: {
            category_id: category.id,
            name: "New category name",
            reason: "Clarify the name",
          },
        )

      expect(create_reviewable(tool_action).perform(admin, :approve)).to be_success
      expect(category.reload.name).to eq("New category name")
    end

    it "deletes an empty category as the approver" do
      category = Fabricate(:category)
      tool_action =
        create_tool_action(
          tool_name: "delete_category",
          params: {
            category_id: category.id,
            expected_name: category.name,
            reason: "Unused",
          },
        )

      result = create_reviewable(tool_action).perform(admin, :approve)

      expect(result.transition_to).to eq(:approved)
      expect(Category.exists?(category.id)).to eq(false)
      expect(
        UserHistory.exists?(
          acting_user_id: admin.id,
          action: UserHistory.actions[:delete_category],
        ),
      ).to eq(true)
    end

    it "keeps a category that gained topics while its deletion awaited approval" do
      category = Fabricate(:category)
      reviewable =
        create_reviewable(
          create_tool_action(
            tool_name: "delete_category",
            params: {
              category_id: category.id,
              expected_name: category.name,
              reason: "Unused",
            },
          ),
        )
      Fabricate(:topic, category:)

      expect { reviewable.perform(admin, :approve) }.to raise_error(Discourse::InvalidAccess)
      expect(reviewable.reload).to be_pending
      expect(Category.exists?(category.id)).to eq(true)
    end

    it "rejects an approval card copied by an unrelated agent" do
      other_agent_user = Fabricate(:ai_agent).create_user!
      source_post = Fabricate(:post, topic: topic)
      reviewable = create_reviewable(create_tool_action(post_id: source_post.id))
      copied_post =
        Fabricate(
          :post,
          topic: topic,
          user: other_agent_user,
          raw: "<div data-ai-tool-approval-reviewable-id='#{reviewable.id}'></div>",
        )

      expect { reviewable.perform(admin, :approve, post_id: copied_post.id) }.to raise_error(
        Discourse::InvalidAccess,
      )
      expect(reviewable.reload).to be_pending
      expect(topic.reload.closed).to eq(false)
    end

    it "rejects an agent's approval card copied to another topic" do
      agent_user = ai_agent.user
      source_post = Fabricate(:post, topic: topic)
      reviewable = create_reviewable(create_tool_action(post_id: source_post.id))
      copied_post =
        Fabricate(
          :post,
          user: agent_user,
          raw: "<div data-ai-tool-approval-reviewable-id='#{reviewable.id}'></div>",
        )

      expect { reviewable.perform(admin, :approve, post_id: copied_post.id) }.to raise_error(
        Discourse::InvalidAccess,
      )
      expect(reviewable.reload).to be_pending
      expect(topic.reload.closed).to eq(false)
    end

    it "rejects inline approval from a bot post without its approval card", :aggregate_failures do
      source_post = Fabricate(:post, topic: topic)
      tool_action = create_tool_action(post_id: source_post.id)
      reviewable = create_reviewable(tool_action)
      other_post = Fabricate(:post, topic: topic, user: bot_user)

      expect { reviewable.perform(admin, :approve, post_id: other_post.id) }.to raise_error(
        Discourse::InvalidAccess,
      )

      expect(reviewable.reload).to be_pending
      expect(topic.reload.closed).to eq(false)
    end

    it "rejects inline approval when another user copies its approval card", :aggregate_failures do
      source_post = Fabricate(:post, topic: topic)
      tool_action = create_tool_action(post_id: source_post.id)
      reviewable = create_reviewable(tool_action)
      copied_card_post =
        Fabricate(
          :post,
          topic: topic,
          raw: "<div data-ai-tool-approval-reviewable-id='#{reviewable.id}'></div>",
        )

      expect { reviewable.perform(admin, :approve, post_id: copied_card_post.id) }.to raise_error(
        Discourse::InvalidAccess,
      )

      expect(reviewable.reload).to be_pending
      expect(topic.reload.closed).to eq(false)
    end

    it "raises error when target is missing" do
      tool_action = create_tool_action
      reviewable = create_reviewable(tool_action)
      tool_action.destroy!
      reviewable.reload

      expect { reviewable.perform(admin, :approve) }.to raise_error(Reviewable::InvalidAction)
    end

    it "raises error when tool class is not found" do
      tool_action = create_tool_action(tool_name: "nonexistent_tool")
      reviewable = create_reviewable(tool_action)

      expect { reviewable.perform(admin, :approve) }.to raise_error(Discourse::InvalidAccess)
    end

    it "raises and stays pending when the tool returns an error result (e.g. stale target)" do
      source_post = Fabricate(:post, topic: topic)
      tool_action =
        create_tool_action(
          params: {
            topic_id: -999,
            closed: true,
            reason: "test",
          },
          post_id: source_post.id,
        )
      reviewable = create_reviewable(tool_action)
      approval_post =
        Fabricate(
          :post,
          topic: topic,
          user: bot_user,
          raw: "<div data-ai-tool-approval-reviewable-id='#{reviewable.id}'></div>",
        )

      expect {
        expect { reviewable.perform(admin, :approve, post_id: approval_post.id) }.to raise_error(
          Discourse::InvalidAccess,
        )
      }.not_to change { Jobs::ResumeAiToolApproval.jobs.size }
      expect(reviewable.reload).to be_pending
      expect(reviewable.payload["continuation"]).to be_nil
    end

    it "does not run the action with the bot's permissions when the approver cannot take it" do
      SiteSetting.enable_category_group_moderation = true
      category_moderator = Fabricate(:group_user)
      moderated_category = Fabricate(:category)
      Fabricate(
        :category_moderation_group,
        category: moderated_category,
        group: category_moderator.group,
      )
      trigger_post = Fabricate(:post, topic: Fabricate(:topic, category: moderated_category))
      reviewable = create_reviewable(create_tool_action(post_id: trigger_post.id))

      expect { reviewable.perform(category_moderator.user, :approve) }.to raise_error(
        Discourse::InvalidAccess,
      )
      expect(reviewable.reload).to be_pending
      expect(topic.reload.closed).to eq(false)
    end

    it "raises and stays pending when the approver lacks permission at replay time" do
      target_user = Fabricate(:user)
      tool_action =
        create_tool_action(
          tool_name: "suspend_user",
          params: {
            username: target_user.username,
            approval_user_id: target_user.id,
            duration_days: 7,
            reason: "Spam",
          },
        )
      reviewable = create_reviewable(tool_action)
      moderator = Fabricate(:moderator)

      # A plain moderator cannot suspend an admin, so the replayed tool fails.
      target_user.update!(admin: true)

      expect { reviewable.perform(moderator, :approve) }.to raise_error(Discourse::InvalidAccess)
      expect(reviewable.reload).to be_pending
      expect(target_user.reload.suspended?).to eq(false)
    end

    it "raises error when performed_by is a bot account" do
      tool_action = create_tool_action
      reviewable = create_reviewable(tool_action)

      expect { reviewable.perform(bot_user, :approve) }.to raise_error(Discourse::InvalidAccess)
      expect(topic.reload.closed).to eq(false)
    end

    it "records the approving moderator as the actor in staff action history" do
      target_user = Fabricate(:user)
      tool_action =
        create_tool_action(
          tool_name: "suspend_user",
          params: {
            username: target_user.username,
            approval_user_id: target_user.id,
            duration_days: 7,
            reason: "Spam",
          },
        )
      reviewable = create_reviewable(tool_action)

      result = reviewable.perform(admin, :approve)

      expect(result.success?).to eq(true)
      expect(target_user.reload.suspended?).to eq(true)

      suspend_history = UserHistory.where(action: UserHistory.actions[:suspend_user]).last
      expect(suspend_history.acting_user_id).to eq(admin.id)
      expect(suspend_history.target_user_id).to eq(target_user.id)
      expect(suspend_history.reviewable_id).to eq(reviewable.id)
    end

    it "does not execute a staff approval after its tool is removed from the agent" do
      requester = Fabricate(:moderator)
      target_user = Fabricate(:user, suspended_till: 1.week.from_now)
      source = Fabricate(:post, user: requester)
      ai_agent.update!(
        tools: ["UnsuspendUser"],
        allowed_group_ids: [Group::AUTO_GROUPS[:everyone]],
        allow_topic_mentions: true,
      )
      action =
        create_tool_action(
          tool_name: "discourse_unsuspend_user",
          params: {
            username: target_user.username,
            approval_user_id: target_user.id,
            approval_restriction:
              UserModerationActions.restriction_snapshot(target_user, :unsuspend),
          },
          post_id: source.id,
        )
      reviewable = create_reviewable(action)
      reviewable.update!(payload: reviewable.payload.merge("visibility_user_id" => requester.id))
      ai_agent.update!(tools: [])

      expect { reviewable.perform(admin, :approve) }.to raise_error(Discourse::InvalidAccess)
      expect(target_user.reload).to be_suspended
      expect(reviewable.reload).to be_pending

      ai_agent.update!(tools: ["UnsuspendUser"])
      expect(reviewable.perform(admin, :approve)).to be_success
      expect(target_user.reload).not_to be_suspended
    end

    it "attributes a silence_user approval to the approving moderator" do
      target_user = Fabricate(:user)
      tool_action =
        create_tool_action(
          tool_name: "silence_user",
          params: {
            username: target_user.username,
            approval_user_id: target_user.id,
            duration_days: 7,
            reason: "Spam",
          },
        )
      reviewable = create_reviewable(tool_action)

      result = reviewable.perform(admin, :approve)

      expect(result.success?).to eq(true)
      expect(target_user.reload.silenced?).to eq(true)

      silence_history = UserHistory.where(action: UserHistory.actions[:silence_user]).last
      expect(silence_history.acting_user_id).to eq(admin.id)
      expect(silence_history.target_user_id).to eq(target_user.id)
      expect(silence_history.reviewable_id).to eq(reviewable.id)
    end

    it "applies a change_site_setting approval credited to the approving admin" do
      tool_action =
        create_tool_action(
          tool_name: "change_site_setting",
          params: {
            setting_name: "min_post_length",
            value: "42",
            reason: "Testing",
          },
        )
      reviewable = create_reviewable(tool_action)

      result = reviewable.perform(admin, :approve)

      expect(result.success?).to eq(true)
      expect(SiteSetting.min_post_length).to eq(42)

      change_history =
        UserHistory.where(
          action: UserHistory.actions[:change_site_setting],
          subject: "min_post_length",
        ).last
      expect(change_history.acting_user_id).to eq(admin.id)
    end

    it "raises and stays pending when a non-admin moderator approves a change_site_setting action" do
      tool_action =
        create_tool_action(
          tool_name: "change_site_setting",
          params: {
            setting_name: "min_post_length",
            value: "42",
            reason: "Testing",
          },
        )
      reviewable = create_reviewable(tool_action)
      moderator = Fabricate(:moderator)

      expect { reviewable.perform(moderator, :approve) }.to raise_error(Discourse::InvalidAccess)
      expect(reviewable.reload).to be_pending
      expect(SiteSetting.min_post_length).not_to eq(42)
    end
  end

  describe "#perform_reject" do
    it "transitions to rejected without executing the tool" do
      tool_action = create_tool_action
      reviewable = create_reviewable(tool_action)

      result = reviewable.perform(admin, :reject)

      expect(result.success?).to eq(true)
      expect(result.transition_to).to eq(:rejected)
      expect(topic.reload.closed).to eq(false)
    end

    it "accepts inline rejection from the bot post containing its approval card" do
      source_post = Fabricate(:post, topic: topic)
      tool_action = create_tool_action(post_id: source_post.id)
      reviewable = create_reviewable(tool_action)
      approval_post =
        Fabricate(
          :post,
          topic: topic,
          user: bot_user,
          raw: "<div data-ai-tool-approval-reviewable-id='#{reviewable.id}'></div>",
        )

      result = reviewable.perform(admin, :reject, post_id: approval_post.id)

      expect(result.success?).to eq(true)
      expect(result.transition_to).to eq(:rejected)
      expect(topic.reload.closed).to eq(false)
    end

    it "accepts inline rejection from the agent's user" do
      agent_user = ai_agent.user
      source_post = Fabricate(:post, topic: topic)
      reviewable = create_reviewable(create_tool_action(post_id: source_post.id))
      approval_post =
        Fabricate(
          :post,
          topic: topic,
          user: agent_user,
          raw: "<div data-ai-tool-approval-reviewable-id='#{reviewable.id}'></div>",
        )

      expect { reviewable.perform(admin, :reject, post_id: approval_post.id) }.to change {
        Jobs::ResumeAiToolApproval.jobs.size
      }.by(1)

      expect(reviewable.reload).to be_rejected
      expect(topic.reload.closed).to eq(false)
    end

    it "resolves multiple inline reviews independently from the same bot post" do
      source_post = Fabricate(:post, topic: topic)
      first_reviewable = create_reviewable(create_tool_action(post_id: source_post.id))
      second_reviewable = create_reviewable(create_tool_action(post_id: source_post.id))
      approval_post = Fabricate(:post, topic: topic, user: bot_user, raw: <<~RAW)
            <div data-ai-tool-approval-reviewable-id='#{first_reviewable.id}'></div>
            <div data-ai-tool-approval-reviewable-id='#{second_reviewable.id}'></div>
          RAW

      first_result = first_reviewable.perform(admin, :reject, post_id: approval_post.id)

      expect(first_result.success?).to eq(true)
      expect(first_reviewable.reload).to be_rejected
      expect(second_reviewable.reload).to be_pending

      second_result = second_reviewable.perform(admin, :reject, post_id: approval_post.id)

      expect(second_result.success?).to eq(true)
      expect(second_reviewable.reload).to be_rejected
    end

    it "raises error when performed_by is a bot account" do
      tool_action = create_tool_action
      reviewable = create_reviewable(tool_action)

      expect { reviewable.perform(bot_user, :reject) }.to raise_error(Discourse::InvalidAccess)
    end
  end

  describe "#perform" do
    context "when the dsa_reporting_enabled site setting is enabled" do
      before do
        freeze_time
        enable_dsa_reporting
      end

      it "records a statement when an AI tool reviewable closes a topic" do
        post = Fabricate(:post, topic:)
        tool_action =
          create_tool_action(
            tool_name: "close_topic",
            params: {
              topic_id: topic.id,
              closed: true,
              reason: "Moderation",
            },
          )
        reviewable = create_reviewable(tool_action)

        expect { reviewable.perform(admin, :approve) }.to change(DsaStatementOfRecord, :count).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "The topic was closed.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "Yes",
          "content_type" => ["CONTENT_TYPE_TEXT"],
          "content_date" => post.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_visibility" => ["DECISION_VISIBILITY_CONTENT_INTERACTION_RESTRICTED"],
          "automated_decision" => "AUTOMATED_DECISION_PARTIALLY",
        )
      end

      it "creates no statement when an AI tool reviewable reopens a topic" do
        post = Fabricate(:post, topic:)
        topic.update!(closed: true)
        tool_action =
          create_tool_action(
            tool_name: "close_topic",
            params: {
              topic_id: topic.id,
              closed: false,
              reason: "Moderation",
            },
          )
        reviewable = create_reviewable(tool_action)

        expect { expect(reviewable.perform(admin, :approve)).to be_success }.not_to change(
          DsaStatementOfRecord,
          :count,
        )
      end

      it "records a statement when an AI tool reviewable unlists a topic" do
        post = Fabricate(:post, topic:)
        tool_action =
          create_tool_action(
            tool_name: "unlist_topic",
            params: {
              topic_id: topic.id,
              unlisted: true,
              reason: "Moderation",
            },
          )
        reviewable = create_reviewable(tool_action)

        expect { reviewable.perform(admin, :approve) }.to change(DsaStatementOfRecord, :count).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "The topic was unlisted.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "Yes",
          "content_type" => ["CONTENT_TYPE_TEXT"],
          "content_date" => post.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_visibility" => ["DECISION_VISIBILITY_CONTENT_DEMOTED"],
          "automated_decision" => "AUTOMATED_DECISION_PARTIALLY",
        )
      end

      it "creates no statement when an AI tool reviewable lists a topic" do
        post = Fabricate(:post, topic:)
        topic.update!(visible: false)
        tool_action =
          create_tool_action(
            tool_name: "unlist_topic",
            params: {
              topic_id: topic.id,
              unlisted: false,
              reason: "Moderation",
            },
          )
        reviewable = create_reviewable(tool_action)

        expect { expect(reviewable.perform(admin, :approve)).to be_success }.not_to change(
          DsaStatementOfRecord,
          :count,
        )
      end

      it "records a statement when an AI tool reviewable deletes a topic" do
        post = Fabricate(:post, topic:)
        tool_action =
          create_tool_action(
            tool_name: "delete_topic",
            params: {
              topic_id: topic.id,
              deleted: true,
              reason: "Moderation",
            },
          )
        reviewable = create_reviewable(tool_action)

        expect { reviewable.perform(admin, :approve) }.to change(DsaStatementOfRecord, :count).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "The topic was removed.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "Yes",
          "content_type" => ["CONTENT_TYPE_TEXT"],
          "content_date" => post.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_visibility" => ["DECISION_VISIBILITY_CONTENT_REMOVED"],
          "automated_decision" => "AUTOMATED_DECISION_PARTIALLY",
        )
      end

      it "creates no statement when an AI tool reviewable restores a topic" do
        post = Fabricate(:post, topic:)
        topic.trash!(admin)
        tool_action =
          create_tool_action(
            tool_name: "delete_topic",
            params: {
              topic_id: topic.id,
              deleted: false,
              reason: "Moderation",
            },
          )
        reviewable = create_reviewable(tool_action)

        expect { expect(reviewable.perform(admin, :approve)).to be_success }.not_to change(
          DsaStatementOfRecord,
          :count,
        )
      end

      it "records a statement when an AI tool reviewable locks a post" do
        post = Fabricate(:post)
        tool_action =
          create_tool_action(
            tool_name: "lock_post",
            params: {
              post_id: post.id,
              locked: true,
              reason: "Moderation",
            },
          )
        reviewable = create_reviewable(tool_action)

        expect { reviewable.perform(admin, :approve) }.to change(DsaStatementOfRecord, :count).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "The post was locked.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "Yes",
          "content_type" => ["CONTENT_TYPE_TEXT"],
          "content_date" => post.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_visibility" => ["DECISION_VISIBILITY_CONTENT_INTERACTION_RESTRICTED"],
          "automated_decision" => "AUTOMATED_DECISION_PARTIALLY",
        )
      end

      it "creates no statement when an AI tool reviewable unlocks a post" do
        post = Fabricate(:post)
        PostLocker.new(post, admin).lock
        tool_action =
          create_tool_action(
            tool_name: "lock_post",
            params: {
              post_id: post.id,
              locked: false,
              reason: "Moderation",
            },
          )
        reviewable = create_reviewable(tool_action)

        expect { expect(reviewable.perform(admin, :approve)).to be_success }.not_to change(
          DsaStatementOfRecord,
          :count,
        )
      end

      it "records a partly automated flagged post decision when a moderator approves an AI tool reviewable that hides it" do
        flagged = Fabricate(:reviewable_flagged_post)
        tool_action =
          create_tool_action(
            tool_name: "perform_reviewable_action",
            params: {
              reviewable_id: flagged.id,
              action_id: "agree_and_hide",
              reason: "Moderation",
            },
          )
        reviewable = create_reviewable(tool_action)

        expect { reviewable.perform(admin, :approve) }.to change(DsaStatementOfRecord, :count).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: flagged.id)

        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "Access to the flagged post was disabled.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_PARTIALLY",
          "content_type" => ["CONTENT_TYPE_TEXT"],
          "content_date" => flagged.target.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_visibility" => ["DECISION_VISIBILITY_CONTENT_DISABLED"],
        )
      end

      it "records a statement when an AI tool reviewable enables slow mode" do
        post = Fabricate(:post, topic:)
        tool_action =
          create_tool_action(
            tool_name: "set_slow_mode",
            params: {
              topic_id: topic.id,
              slow_mode_seconds: 60,
              reason: "Moderation",
            },
          )
        reviewable = create_reviewable(tool_action)

        expect { reviewable.perform(admin, :approve) }.to change(DsaStatementOfRecord, :count).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" =>
            "The topic was placed in slow mode, limiting how often users can reply.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "Yes",
          "content_type" => ["CONTENT_TYPE_TEXT"],
          "content_date" => post.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_visibility" => ["DECISION_VISIBILITY_CONTENT_INTERACTION_RESTRICTED"],
          "automated_decision" => "AUTOMATED_DECISION_PARTIALLY",
        )
      end

      it "creates no statement when an AI tool reviewable disables slow mode" do
        post = Fabricate(:post, topic:)
        topic.update!(slow_mode_seconds: 60)
        tool_action =
          create_tool_action(
            tool_name: "set_slow_mode",
            params: {
              topic_id: topic.id,
              slow_mode_seconds: 0,
              reason: "Moderation",
            },
          )
        reviewable = create_reviewable(tool_action)

        expect { expect(reviewable.perform(admin, :approve)).to be_success }.not_to change(
          DsaStatementOfRecord,
          :count,
        )
      end

      it "records a statement when an AI tool reviewable edits a post" do
        post = Fabricate(:post)
        tool_action =
          create_tool_action(
            tool_name: "edit_post",
            params: {
              post_id: post.id,
              raw: "Corrected content for this moderated post.",
              edit_reason: "Moderation",
            },
          )
        reviewable = create_reviewable(tool_action)

        expect { reviewable.perform(admin, :approve) }.to change(DsaStatementOfRecord, :count).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "The post was edited.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "Yes",
          "content_type" => ["CONTENT_TYPE_TEXT"],
          "content_date" => post.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_visibility" => ["DECISION_VISIBILITY_OTHER"],
          "decision_visibility_other" => "Content edited",
          "automated_decision" => "AUTOMATED_DECISION_PARTIALLY",
        )
      end

      it "records the suspension for the approved account after a rename" do
        user = Fabricate(:user)
        params = { username: user.username, duration_days: 7, reason: "Moderation" }
        tool = DiscourseAi::Agents::Tools::SuspendUser.new(params, bot_user: bot_user, llm: nil)
        expect(tool.validation_error).to be_nil
        tool_action =
          create_tool_action(tool_name: "suspend_user", params: tool.parameters_for_approval)
        reviewable = create_reviewable(tool_action)
        user.update!(username: "renamed_suspendee")

        expect { reviewable.perform(admin, :approve) }.to change(DsaStatementOfRecord, :count).by(1)
        expect(user.reload).to be_suspended

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "The account was suspended.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "Yes",
          "content_type" => ["CONTENT_TYPE_OTHER"],
          "content_date" => user.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "content_type_other" => "User account",
          "decision_account" => "DECISION_ACCOUNT_SUSPENDED",
          "end_date_account_restriction" => 7.days.from_now.to_date.iso8601,
          "automated_decision" => "AUTOMATED_DECISION_PARTIALLY",
        )
      end

      it "records a statement when an AI tool reviewable silences a user" do
        user = Fabricate(:user)
        tool_action =
          create_tool_action(
            tool_name: "silence_user",
            params: {
              username: user.username,
              approval_user_id: user.id,
              duration_days: 7,
              reason: "Moderation",
            },
          )
        reviewable = create_reviewable(tool_action)

        expect { reviewable.perform(admin, :approve) }.to change(DsaStatementOfRecord, :count).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "The account had its ability to participate restricted.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "Yes",
          "content_type" => ["CONTENT_TYPE_OTHER"],
          "content_date" => user.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "content_type_other" => "User account",
          "decision_provision" => "DECISION_PROVISION_PARTIAL_SUSPENSION",
          "end_date_service_restriction" => 7.days.from_now.to_date.iso8601,
          "automated_decision" => "AUTOMATED_DECISION_PARTIALLY",
        )
      end

      it "creates no statement when an AI tool reviewable moves a topic to a private category" do
        post = Fabricate(:post, topic:)
        category = Fabricate(:private_category, group: Fabricate(:group))
        tool_action =
          create_tool_action(
            tool_name: "change_topic_category",
            params: {
              topic_id: topic.id,
              category_id: category.id,
              reason: "Moderation",
            },
          )
        reviewable = create_reviewable(tool_action)

        expect { expect(reviewable.perform(admin, :approve)).to be_success }.not_to change(
          DsaStatementOfRecord,
          :count,
        )
      end

      it "creates no statement when an AI tool reviewable moves a post to a private topic" do
        Fabricate(:post, topic:)
        post = Fabricate(:post, topic:)
        destination =
          Fabricate(:topic, category: Fabricate(:private_category, group: Fabricate(:group)))
        Fabricate(:post, topic: destination)
        tool_action =
          create_tool_action(
            tool_name: "move_posts",
            params: {
              topic_id: topic.id,
              post_ids: [post.id],
              destination_topic_id: destination.id,
              reason: "Moderation",
            },
          )
        reviewable = create_reviewable(tool_action)

        expect { expect(reviewable.perform(admin, :approve)).to be_success }.not_to change(
          DsaStatementOfRecord,
          :count,
        )
      end

      it "creates no statement when an AI tool reviewable moves a topic to a public category" do
        post = Fabricate(:post, topic:)
        category = Fabricate(:category)
        tool_action =
          create_tool_action(
            tool_name: "change_topic_category",
            params: {
              topic_id: topic.id,
              category_id: category.id,
              reason: "Moderation",
            },
          )
        reviewable = create_reviewable(tool_action)

        expect { expect(reviewable.perform(admin, :approve)).to be_success }.not_to change(
          DsaStatementOfRecord,
          :count,
        )
      end

      it "creates no statement when an AI tool reviewable moves a post to a public topic" do
        Fabricate(:post, topic:)
        post = Fabricate(:post, topic:)
        destination = Fabricate(:topic)
        Fabricate(:post, topic: destination)
        tool_action =
          create_tool_action(
            tool_name: "move_posts",
            params: {
              topic_id: topic.id,
              post_ids: [post.id],
              destination_topic_id: destination.id,
              reason: "Moderation",
            },
          )
        reviewable = create_reviewable(tool_action)

        expect { expect(reviewable.perform(admin, :approve)).to be_success }.not_to change(
          DsaStatementOfRecord,
          :count,
        )
      end

      it "creates no statement when an AI tool reviewable creates a category" do
        tool_action =
          create_tool_action(
            tool_name: "create_category",
            params: {
              name: "Bug reports",
              reason: "Collect reports",
            },
          )
        reviewable = create_reviewable(tool_action)

        expect { expect(reviewable.perform(admin, :approve)).to be_success }.not_to change(
          DsaStatementOfRecord,
          :count,
        )
      end

      it "creates no statement when a moderator rejects an AI tool reviewable" do
        tool_action =
          create_tool_action(
            tool_name: "close_topic",
            params: {
              topic_id: topic.id,
              closed: true,
              reason: "Moderation",
            },
          )
        reviewable = create_reviewable(tool_action)

        expect { expect(reviewable.perform(admin, :reject)).to be_success }.not_to change(
          DsaStatementOfRecord,
          :count,
        )
      end
    end
  end
end
