# frozen_string_literal: true

RSpec.describe "Admin Assistant appearance changes" do
  fab!(:admin) { Fabricate(:admin, refresh_auto_groups: true) }
  fab!(:ai_agent) do
    Fabricate(
      :ai_agent,
      allowed_group_ids: [Group::AUTO_GROUPS[:admins]],
      allow_chat_direct_messages: true,
    ).tap(&:create_user!)
  end

  let(:chat_page) { PageObjects::Pages::Chat.new }
  let(:chat_channel) { PageObjects::Pages::ChatChannel.new }
  let(:channel) { Fabricate(:direct_message_channel, users: [admin, ai_agent.user]) }
  let(:theme) { Theme.foundation_theme }
  let(:context) { DiscourseAi::Agents::BotContext.new(user: admin, messages: []) }
  let(:approve_label) { I18n.t("discourse_ai.ai_bot.chat_tool_approval.approve_label") }

  before do
    enable_current_plugin
    SiteSetting.ai_bot_enabled = true
    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
    theme.set_default!
    sign_in(admin)
  end

  # Posts the approval card the assistant posts when it calls a tool that
  # needs approval.
  def post_approval_card(tool_class, parameters)
    tool = tool_class.new(parameters, bot_user: ai_agent.user, llm: nil, context:)
    expect(tool.validation_error).to be_nil

    action =
      AiToolAction.create!(
        tool_name: tool.name,
        tool_parameters: tool.parameters,
        ai_agent:,
        bot_user_id: ai_agent.user_id,
      )
    source_message = Fabricate(:chat_message, chat_channel: channel, user: admin)
    reviewable =
      ReviewableAiToolAction.needs_review!(
        target: action,
        created_by: ai_agent.user,
        reviewable_by_moderator: true,
        payload: {
          chat_message_id: source_message.id,
        },
      )
    reviewable.add_score(
      Discourse.system_user,
      ReviewableScore.types[:needs_approval],
      force_review: true,
    )
    Fabricate(
      :chat_message,
      chat_channel: channel,
      user: ai_agent.user,
      message: tool.approval_details,
      blocks:
        DiscourseAi::AiBot::ChatToolApproval.pending_blocks(
          reviewable.id,
          info: {
            summary: tool.approval_title,
            changes: tool.approval_changes,
            details: tool.approval_details,
            question: tool.approval_question,
            parameters: tool.approval_parameters,
          },
        ),
    )
  end

  it "clears the Chat confirmation in an open tab after a review queue decision" do
    topic = Fabricate(:topic)
    card =
      post_approval_card(
        DiscourseAi::Agents::Tools::CloseTopic,
        { topic_id: topic.id, closed: true, reason: "Discussion finished." },
      )
    reviewable = ReviewableAiToolAction.sole
    chat_page.visit_channel(channel)
    expect(chat_channel.message_by_id(card.id)).to have_button(approve_label)

    Jobs.run_immediately!
    within_window(open_new_window(:tab)) do
      review_page = PageObjects::Pages::Review.new
      review_page.visit_reviewable(reviewable)
      click_button(I18n.t("discourse_ai.reviewables.ai_tool_action.approve.title"))
    end

    within(chat_channel.message_by_id(card.id)) do
      expect(page).to have_text("Approved by @#{admin.username}")
      expect(page).to have_no_button(approve_label)
    end
  end

  it "shows the theme outcome on the approval after it runs in the background" do
    ai_agent.update!(tools: ["InstallTheme"], allow_personal_messages: true)
    SiteSetting.ai_bot_allowed_groups = Group::AUTO_GROUPS[:logged_in_users].to_s
    source = Fabricate(:private_message_post, user: admin, recipient: ai_agent.user)
    action =
      AiToolAction.create!(
        tool_name: "discourse_install_theme",
        tool_parameters: {
          remote_url: "https://example.com/theme.git",
          confirm_external_code: true,
          confirm_run_migrations: true,
        },
        ai_agent:,
        bot_user_id: ai_agent.user_id,
        post_id: source.id,
      )
    reviewable =
      ReviewableAiToolAction.needs_review!(
        target: action,
        created_by: ai_agent.user,
        reviewable_by_moderator: true,
        payload: {
          requester_user_id: admin.id,
          reviewer_user_id: admin.id,
        },
      )
    Fabricate(
      :post,
      user: ai_agent.user,
      topic: source.topic,
      raw: "<div data-ai-tool-approval-reviewable-id='#{reviewable.id}'></div>",
    )

    PageObjects::Pages::Topic.new.visit_topic(source.topic)
    click_button(I18n.t("js.discourse_ai.ai_tool_approval.approve"))
    expect(page).to have_text("Execution queued")

    within_window(open_new_window(:tab)) do
      review_page = PageObjects::Pages::Review.new
      review_page.visit_reviewable(reviewable)
      expect(page).to have_text("Execution queued")

      reviewable.reload.payload["tool_execution"]["status"] = "running"
      reviewable.save!
      reviewable.update_column(:updated_at, 2.hours.ago)
      Jobs::ExecuteApprovedAiToolAction.new.execute(reviewable_id: reviewable.id)
      click_button("Refresh execution status")
      expect(page).to have_text(
        "Execution outcome is unknown. Check whether the change was applied",
      )

      reviewable.reload.update!(
        payload:
          reviewable.payload.merge(
            "tool_execution" => {
              "status" => "succeeded",
              "performer_id" => admin.id,
              "result" => {
                "theme" => {
                  "name" => "Test theme",
                  "remote_theme_id" => 42,
                },
              },
            },
          ),
      )
      click_button("Refresh execution status")
      expect(page).to have_text("Execution succeeded")
      expect(page).to have_text("Test theme")
    end

    click_button("Refresh execution status")
    expect(page).to have_text("Execution succeeded")
    expect(page).to have_text("Test theme")
  end

  it "saves new palettes to preview, then makes them live, each once approved" do
    generated =
      DiscourseAi::Agents::Tools::GenerateAppearanceChange.new(
        { name: "Acme", brand_color: "#e8590c" },
        bot_user: ai_agent.user,
        llm: nil,
        context:,
      ).invoke
    save_card =
      post_approval_card(
        DiscourseAi::Agents::Tools::SaveAppearanceChange,
        { draft_token: generated[:draft_token] },
      )

    chat_page.visit_channel(channel)
    expect(page).to have_css(".chat-confirmation__title", text: "Save palettes: Acme")
    expect(page).to have_css(".chat-confirmation__change", text: "Links and buttons")
    expect(page).to have_css(".chat-confirmation__after .chat-confirmation__color")
    expect(page.html).not_to include(generated[:draft_token])

    click_button(approve_label)
    expect(page).to have_text("Approved by @#{admin.username}")
    appearance_change = AppearanceChange.last
    expect(appearance_change).to have_attributes(name: "Acme", kind: "palettes", activated_at: nil)
    expect(theme.reload.color_scheme_id).not_to eq(appearance_change.light_color_scheme_id)

    visit(URI(DiscourseAi::Agents::AppearanceAuthoring.preview_url(appearance_change)).request_uri)
    expect(page).to have_css(
      "link.light-scheme[data-scheme-id='#{appearance_change.light_color_scheme_id}']",
      visible: false,
    )

    activate_card =
      post_approval_card(
        DiscourseAi::Agents::Tools::ActivateAppearanceChange,
        { appearance_change_id: appearance_change.id },
      )
    chat_page.visit_channel(channel)

    within(chat_channel.message_by_id(save_card.id)) do
      expect(page).to have_text("Approved by @#{admin.username}")
      expect(page).to have_no_button(approve_label)
    end

    within(chat_channel.message_by_id(activate_card.id)) do
      expect(page).to have_css(".chat-confirmation__title", text: "Make live: Acme")
      expect(page).to have_button(approve_label)

      # Keep the core and plugin CSS already loaded by the chat page. This spec
      # checks which palette stylesheet is served, not the recompilation of
      # every stylesheet that can depend on the default palette.
      Stylesheet::Manager.cache.stubs(:clear)
      click_button(approve_label)
    end
    expect(page).to have_text("Approved by @#{admin.username}", count: 2)
    expect(theme.reload).to have_attributes(
      color_scheme_id: appearance_change.light_color_scheme_id,
      dark_color_scheme_id: appearance_change.dark_color_scheme_id,
    )

    visit("/")
    expect(page).to have_css(
      "link.light-scheme[data-scheme-id='#{appearance_change.light_color_scheme_id}']",
      visible: false,
    )
  end
end
