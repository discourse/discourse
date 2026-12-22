# frozen_string_literal: true

require_relative "../support/concord_sidebar"

RSpec.describe "Concord sidebar" do
  include_context "with the Concord sidebar"

  describe "text channels someone hasn't joined" do
    let(:signed_in_user) { newcomer }

    fab!(:newcomer) { Fabricate(:user, trust_level: TrustLevel[0]) }
    fab!(:porch) { Fabricate(:category_channel, chatable: category, name: "porch") }
    fab!(:secret_category) { Fabricate(:private_category, group:, name: "Secret") }
    fab!(:secret) { Fabricate(:category_channel, chatable: secret_category, name: "secret-plans") }

    before do
      SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
      porch.add(newcomer)
      porch.membership_for(newcomer).update!(following: false)
    end

    it "can post in a channel whose category only lets them reply" do
      container = Fabricate(:category, slug: "chat-channels")
      container.set_permissions(everyone: :readonly)
      container.save!
      backing = Fabricate(:category, name: "lfg", parent_category: container)
      backing.set_permissions(everyone: :create_post)
      backing.save!
      lfg = Fabricate(:category_channel, chatable: backing, name: "lfg")
      visit("/latest")

      channel_link("text-lfg").click
      find(".chat-composer__input").fill_in(with: "anyone up for a game?")
      find(".chat-composer__input").send_keys(:enter)

      expect(page).to have_css(".chat-message-text", text: "anyone up for a game?")
      try_until_success { expect(lfg.chat_messages.last&.message).to eq("anyone up for a game?") }
    end

    it "lists every channel they can see, and joins one when it's opened" do
      visit("/latest")

      expect(channel_link("text-hangout")).to be_present
      expect(channel_link("text-porch")).to be_present
      expect(sidebar).to have_no_css(".sidebar-section-link[data-link-name='text-secret-plans']")
      expect(chat_channel.membership_for(newcomer)).to be_nil

      channel_link("text-hangout").click
      expect(page).to have_css(".chat-channel[data-id='#{chat_channel.id}']")
      expect(page).to have_css(".chat-composer__input")
      try_until_success { expect(chat_channel.membership_for(newcomer)&.following).to eq(true) }

      channel_link("text-porch").click
      expect(page).to have_css(".chat-channel[data-id='#{porch.id}']")
      try_until_success { expect(porch.membership_for(newcomer).reload.following).to eq(true) }
      expect(channel_link("text-hangout")).to be_present
    end
  end

  describe "voice channels" do
    fab!(:camper) { Fabricate(:user, username: "camper", name: "Cam Per") }

    before { Live::ParticipantTracker.add(voice_room.id, camper.id) }

    it "lists who's in the call under the channel, and has no member list" do
      visit("/latest")

      room_link = channel_link("live-room-#{voice_room.id}")
      expect(room_link).to have_no_css(".sidebar-section-link-content-badge")
      participant =
        sidebar.find(
          ".sidebar-section-link.live-sidebar-participant[data-link-name='live-participant-#{voice_room.id}-#{camper.id}']",
        )
      expect(participant).to have_css(".sidebar-section-link-prefix img")
      expect(participant).to have_css(".live-participant-suffix", visible: :all)
      names = page.evaluate_script(<<~JS)
        [...document.querySelectorAll(".sidebar-section-link")].map((link) => link.dataset.linkName)
      JS
      expect(names[names.index("live-room-#{voice_room.id}") + 1]).to eq(
        "live-participant-#{voice_room.id}-#{camper.id}",
      )
      screenshot("voice-participants")

      visit("/live/r/#{voice_room.slug}")
      expect(page).to have_css(".concord-channel-header__name", text: "Campfire")
      expect(page).to have_no_css(".concord-channel-header [data-action-id='member-list']")
      expect(page).to have_no_css(".concord-member-list")
      expect(page).to have_no_css("body.concord-member-list-open")
    end
  end

  describe "AI conversations link" do
    fab!(:llm_model)

    before do
      SiteSetting.discourse_ai_enabled = true
      SiteSetting.ai_bot_enabled = true
      SiteSetting.ai_bot_enabled_llms = llm_model.id.to_s
      AiAgent.ensure_users!
    end

    it "shows the AI conversations beside the DM button, without leaving the page" do
      visit("/latest")

      link = find(".concord-server-header__ai")
      next_to_dms = page.evaluate_script(<<~JS)
        document.querySelector(".sidebar-wrapper .concord-server-header__ai").nextElementSibling.matches(".concord-server-header__dms")
      JS
      expect(next_to_dms).to eq(true)
      sizes = page.evaluate_script(<<~JS)
        ["ai", "dms", "create"].map((name) => {
          const rect = document.querySelector(`.sidebar-wrapper .concord-server-header__${name}`).getBoundingClientRect();
          return [Math.round(rect.width), Math.round(rect.height)];
        })
      JS
      expect(sizes.uniq.size).to eq(1)
      screenshot("ai-conversations-link")

      # A toggle, like the DM button: the list swaps, the page stays.
      link.click
      expect(page).to have_css(".concord-server-header__ai.--active[aria-pressed='true']")
      expect(sidebar).to have_css(".ai-new-question-button")
      expect(page).to have_no_css(".concord-channel--forum")
      expect(page).to have_current_path("/latest")
      screenshot("ai-conversations-active")

      find(".concord-server-header__ai").click
      expect(page).to have_css(".concord-server-header__ai[aria-pressed='false']")
      expect(channel_link("forum-#{category.slug}")).to be_present
      expect(page).to have_current_path("/latest")

      # Its way back does the same.
      find(".concord-server-header__ai").click
      sidebar.find(".sidebar-sections__back-to-forum", text: "Back to all channels").click
      expect(channel_link("forum-#{category.slug}")).to be_present
      expect(page).to have_current_path("/latest")
      expect(page).to have_no_css("body.has-ai-conversations-sidebar")

      # Starting a conversation goes to Discourse AI's page, list and all.
      find(".concord-server-header__ai").click
      sidebar.find(".ai-new-question-button").click
      expect(page).to have_current_path(%r{^/discourse-ai/ai-bot/conversations})
      expect(page).to have_css(".concord-server-header__ai[aria-pressed='true']")
    end

    it "opens the conversations on its own pages" do
      visit("/discourse-ai/ai-bot/conversations")
      expect(page).to have_css(".concord-server-header__ai[aria-pressed='true']")
    end

    it "is never pressed at the same time as the DM button" do
      visit("/latest")
      find(".concord-server-header__dms").click
      expect(page).to have_css(".concord-server-header__dms[aria-pressed='true']")

      find(".concord-server-header__ai").click
      expect(page).to have_css(".concord-server-header__ai[aria-pressed='true']")
      expect(page).to have_css(".concord-server-header__dms[aria-pressed='false']")
      expect(sidebar).to have_css(".sidebar-sections__back-to-forum", text: "Back to all channels")

      # From the conversations, the DM button shows the DMs, laid out as they
      # are from the channels.
      find(".concord-server-header__dms").click
      back = sidebar.find(".concord-dm-header__back", text: "Back to all channels")
      expect(back.evaluate_script("getComputedStyle(this).paddingTop")).to eq("0px")
      expect(page).to have_css(".concord-server-header__dms[aria-pressed='true']")
      expect(page).to have_css(".concord-server-header__ai[aria-pressed='false']")
    end

    it "can be turned off" do
      theme.update_setting(:ai_conversations_link, false)
      theme.save!
      visit("/latest")

      expect(page).to have_css(".concord-server-header__dms")
      expect(page).to have_no_css(".concord-server-header__ai")
    end
  end

  describe "coming back" do
    fab!(:topic) { Fabricate(:topic, category: category) }
    fab!(:post) { Fabricate(:post, topic: topic) }

    def saved_channel
      page.evaluate_script(
        "JSON.parse(localStorage.getItem('discourse_concord-last-channel:#{admin.id}'))",
      )
    end

    it "reopens the last channel on the site's address" do
      visit("/chat/c/#{chat_channel.slug}/#{chat_channel.id}")
      expect(page).to have_css(".chat-channel[data-id='#{chat_channel.id}']")

      visit("/")
      expect(page).to have_current_path(%r{\A/chat/c/[^/]+/#{chat_channel.id}})
      expect(page).to have_css(".chat-channel[data-id='#{chat_channel.id}']")
    end

    it "reopens a topic's channel" do
      visit(topic.relative_url)
      expect(page).to have_css("#topic-title")
      visit("/")

      expect(page).to have_current_path(category.relative_url)
    end

    it "leaves links to other pages alone" do
      visit("/chat/c/#{chat_channel.slug}/#{chat_channel.id}")
      expect(page).to have_css(".chat-channel[data-id='#{chat_channel.id}']")

      visit("/latest")
      expect(page).to have_css(".topic-list")
      expect(page).to have_current_path("/latest")
    end

    it "falls back to the homepage when the channel's gone" do
      visit("/chat/c/#{chat_channel.slug}/#{chat_channel.id}")
      expect(page).to have_css(".chat-channel[data-id='#{chat_channel.id}']")
      expect(saved_channel).to include("type" => "text", "id" => chat_channel.id)
      chat_channel.trash!

      visit("/")
      expect(page).to have_css(".topic-list")
      expect(page).to have_current_path("/")
      expect(saved_channel).to be_nil
    end

    it "falls back to the homepage when a tag channel's gone" do
      tag = Fabricate(:tag, name: "campfire-songs")
      visit("/tag/#{tag.name}")
      expect(page).to have_css(".concord-channel-header")
      expect(saved_channel).to include("type" => "tag", "id" => tag.id)
      tag.destroy!

      visit("/")
      expect(page).to have_css(".topic-list")
      expect(page).to have_current_path("/")
      expect(saved_channel).to be_nil
    end

    it "can be turned off" do
      theme.update_setting(:remember_last_channel, false)
      theme.save!
      visit(category.relative_url)
      expect(page).to have_css(".topic-list")

      visit("/")
      expect(page).to have_css(".topic-list")
      expect(page).to have_current_path("/")
    end
  end

  it "renames a section from its heading menu" do
    theme.update_setting(:sidebar_sections, [{ "name" => "Old", "channels" => [] }].to_json)
    theme.save!

    visit("/latest")

    heading = sidebar.find(".sidebar-section[data-section-name='concord-section-old']")
    heading.find(".sidebar-section-header-wrapper").hover
    trigger = heading.find("[data-sidebar-action-id='sectionMenu']")
    trigger_position = trigger.rect.slice("x", "y")
    trigger.click

    rename = find(".concord-action-menu .btn", text: "Rename section")
    rename.hover
    rename.execute_script("this.focus()")
    expect(trigger.rect.slice("x", "y")).to eq(trigger_position)
    expect(trigger).to match_style(opacity: "1")
    rename.click

    rename_form = PageObjects::Components::FormKit.new(".concord-rename-modal form")
    rename_form.field("name").fill_in("New")
    rename_form.submit

    expect(sidebar).to have_css(".sidebar-section[data-section-name='concord-section-new']")
    expect(theme.reload.settings[:sidebar_sections].value.first["name"]).to eq("New")
  end

  it "centres section carets over the channel icons" do
    theme.update_setting(
      :sidebar_sections,
      [
        { "name" => "Hangouts", "channels" => [{ "type" => "forum", "id" => category.id }] },
      ].to_json,
    )
    theme.save!

    visit("/latest")

    section = "[data-section-name='concord-section-hangouts']"
    expect(sidebar).to have_css("#{section} .sidebar-section-link-prefix")
    screenshot("section")

    centres = page.evaluate_script(<<~JS)
      (() => {
        const centre = (selector) => {
          const rect = document.querySelector(selector).getBoundingClientRect();
          return rect.left + rect.width / 2;
        };
        return [
          centre("#{section} .sidebar-section-header-caret"),
          centre("#{section} .sidebar-section-link-prefix .prefix-icon"),
        ];
      })()
    JS
    expect(centres.first).to be_within(1).of(centres.last)
  end

  describe "direct messages" do
    fab!(:friend) { Fabricate(:user, username: "campmate") }
    fab!(:dm_channel) { Fabricate(:direct_message_channel, users: [admin, friend]) }

    let(:dms_button) { find(".concord-channel-header .concord-server-header__dms") }

    it "swaps the channel list for DMs from beside the server name" do
      Fabricate(:chat_message, chat_channel: dm_channel, user: friend, message: "hi there")
      visit("/latest")

      expect(dms_button).to have_css(".concord-server-header__dms-badge", text: "1")
      dms_button.click

      dms = sidebar.find(".sidebar-section[data-section-name='concord-dms']")
      expect(dms).to have_no_css(".sidebar-section-header")
      expect(dms).to have_css(".sidebar-section-link[data-link-name='dm-#{dm_channel.id}']")
      expect(sidebar).to have_no_css(".sidebar-section-link[data-link-name='text-hangout']")
      screenshot("dms")

      dms.find(".sidebar-section-link[data-link-name='dm-#{dm_channel.id}']").click
      expect(page).to have_current_path(%r{/chat/c/.+/#{dm_channel.id}})
      expect(sidebar).to have_css("[data-section-name='concord-dms']")
      screenshot("dm-channel")

      sidebar.find(".concord-dm-header__new.btn-default", text: "New DM or group chat").click
      expect(page).to have_css(".chat-modal-new-message")
      send_keys(:escape)

      find(".concord-channel-header .concord-server-header__dms").click
      expect(sidebar).to have_css(".sidebar-section-link[data-link-name='text-hangout']")
      expect(sidebar).to have_no_css("[data-section-name='concord-dms']")
      expect(sidebar).to have_no_css(".concord-dm-header")
    end

    it "keeps the DMs showing while a new DM is started from a channel" do
      visit(category.relative_url)
      dms_button.click

      sidebar.find(".concord-dm-header__new").click
      expect(page).to have_css(".chat-modal-new-message")
      expect(sidebar).to have_css(".concord-dm-header")
      expect(sidebar).to have_css("[data-section-name='concord-dms']")
    end

    it "goes back to the channels from the top of the DMs" do
      visit("/latest")
      dms_button.click

      expect(sidebar.find(".concord-dm-header")).to have_css(
        ".concord-dm-header__back + .concord-dm-header__new",
      )
      sidebar.find(".concord-dm-header__back", text: "Back to all channels").click
      expect(sidebar).to have_css(".sidebar-section-link[data-link-name='text-hangout']")
      expect(dms_button["aria-pressed"]).to eq("false")
    end

    it "closes a DM from its menu" do
      visit("/latest")
      dms_button.click

      row = sidebar.find(".sidebar-section-link[data-link-name='dm-#{dm_channel.id}']")
      row.hover
      row.find(".sidebar-section-hover-button").click
      menu = find(".concord-action-menu")
      expect(menu).to have_css("[data-item-id='mark-read']")
      expect(menu).to have_css(".btn", text: "Mute")
      expect(menu).to have_no_css("[data-item-id='move-to-section']")
      screenshot("dm-menu")

      menu.find("[data-item-id='close-dm']").click
      expect(sidebar).to have_no_css(".sidebar-section-link[data-link-name='dm-#{dm_channel.id}']")
      expect(dm_channel.membership_for(admin).reload.following).to eq(false)
    end

    it "follows the page between DMs and the server's channels" do
      visit("/chat/c/-/#{dm_channel.id}")
      expect(sidebar).to have_css(".sidebar-section-link[data-link-name='dm-#{dm_channel.id}']")
      expect(dms_button["aria-pressed"]).to eq("true")

      visit("/c/#{category.slug}/#{category.id}")
      expect(sidebar).to have_css(".sidebar-section-link[data-link-name='text-hangout']")
      expect(sidebar).to have_no_css("[data-section-name='concord-dms']")
    end
  end
end
