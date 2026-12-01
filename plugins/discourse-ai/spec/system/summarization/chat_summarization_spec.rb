# frozen_string_literal: true

RSpec.describe "Summarize a chat channel" do
  fab!(:current_user, :user)
  fab!(:other_user, :user)
  fab!(:group)
  fab!(:channel, :chat_channel)
  fab!(:old_message) do
    Fabricate(:chat_message, chat_channel: channel, user: other_user, message: "Old discussion")
  end
  fab!(:unread_message) do
    Fabricate(
      :chat_message,
      chat_channel: channel,
      user: other_user,
      message: "New deploy decision",
    )
  end

  let(:chat) { PageObjects::Pages::Chat.new }
  let(:chat_drawer) { PageObjects::Pages::ChatDrawer.new }

  before do
    enable_current_plugin
    Jobs.run_immediately!

    group.add(current_user)
    group.add(other_user)

    assign_fake_provider_to(:ai_default_llm_model)
    assign_agent_to(:ai_chat_summarization_agent, [group.id])
    SiteSetting.ai_summarization_enabled = true

    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = group.id.to_s
    sign_in(current_user)
    chat_system_bootstrap(current_user, [channel])
    channel.membership_for(current_user).update!(last_read_message_id: old_message.id)
  end

  it "summarizes since last visit from the channel header, cooks markdown, and lets users switch timeframes" do
    first_summary = "**Since last visit:** New deploy decision"
    second_summary = "**Last 3 hours:** Old discussion and new deploy decision"

    DiscourseAi::Completions::Llm.with_prepared_responses(
      [first_summary, second_summary],
    ) do |spy, _endpoints, prompts|
      chat.visit_channel(channel)

      # Wait for chat's auto-read timer so last_read_message_id advances past unread_message
      try_until_success do
        expect(channel.membership_for(current_user).reload.last_read_message_id).to eq(
          unread_message.id,
        )
      end

      # Old composer dropdown action is removed
      find(".chat-composer-dropdown__trigger-btn").click
      expect(page).to have_no_css(".chat-composer-dropdown__action-btn.channel-summary")

      # Header button opens modal and auto-summarizes since last visit
      find(".c-navbar__ai-summary-btn").click

      expect(page).to have_css(".chat-modal-channel-summary")
      expect(page).to have_css(
        ".chat-modal-channel-summary .generated-summary strong",
        text: "Since last visit:",
      )
      expect(page).to have_css(
        ".chat-modal-channel-summary .generated-summary",
        text: "New deploy decision",
      )
      expect(prompts.first.messages.last[:content]).to include("New deploy decision")
      expect(prompts.first.messages.last[:content]).not_to include("Old discussion")

      # Switching timeframe summarizes the new slice
      find(".chat-modal-channel-summary .summarization-since").click
      find('.select-kit-row[data-value="3"]').click

      expect(page).to have_css(
        ".chat-modal-channel-summary .generated-summary strong",
        text: "Last 3 hours:",
      )
      expect(page).to have_css(
        ".chat-modal-channel-summary .generated-summary",
        text: "Old discussion and new deploy decision",
      )
      expect(spy.completions).to eq(2)

      # Switching back uses cached summary without another LLM call
      find(".chat-modal-channel-summary .summarization-since").click
      find('.select-kit-row[data-value="last_visit"]').click

      expect(page).to have_css(
        ".chat-modal-channel-summary .generated-summary strong",
        text: "Since last visit:",
      )
      expect(spy.completions).to eq(2)
    end
  end

  it "defaults to last 24 hours when already caught up" do
    channel.membership_for(current_user).update!(last_read_message_id: unread_message.id)
    summary = "Caught up 24h recap"

    DiscourseAi::Completions::Llm.with_prepared_responses([summary]) do
      chat.visit_channel(channel)
      find(".c-navbar__ai-summary-btn").click

      expect(page).to have_css(".chat-modal-channel-summary")
      expect(page).to have_css(".chat-modal-channel-summary .generated-summary", text: summary)
      expect(find(".chat-modal-channel-summary .summarization-since .selected-name").text).to eq(
        I18n.t("js.discourse_ai.summarization.chat.since", count: 24),
      )
    end
  end

  it "renders the header button in the chat drawer without collapsing it" do
    summary = "Drawer summary"

    DiscourseAi::Completions::Llm.with_prepared_responses([summary]) do
      visit("/")
      chat_drawer.visit_channel(channel)

      find(".chat-drawer .c-navbar__ai-summary-btn").click

      expect(page).to have_css(".chat-drawer.is-expanded")
      expect(page).to have_css(".chat-modal-channel-summary .generated-summary", text: summary)
    end
  end
end
