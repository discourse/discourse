# frozen_string_literal: true

require_relative "../support/concord_sidebar"

RSpec.describe "Concord sidebar" do
  include_context "with the Concord sidebar"

  let(:form) { PageObjects::Components::FormKit.new(".concord-create-channel-modal form") }

  def open_create_modal
    find(".concord-server-header__create").click
    expect(modal).to be_open
  end

  # TODO (select-kit-replacement-cleanup): Remove the SelectKit branch after rollout.
  def pick_new_section(name)
    selector = ".form-kit__field[data-name='section']"
    if SiteSetting.enable_new_select_controls
      chooser = PageObjects::Components::UiKit::DSelect.at("#{selector} .d-select")
      chooser.search(name)
      chooser.select_by_name(name)
      expect(page).to have_css("#{selector} .d-select[data-value='#{name}']")
    else
      chooser = PageObjects::Components::SelectKit.new("#{selector} .select-kit")
      chooser.expand
      chooser.search(name)
      chooser.select_row_by_value(name)
      expect(page).to have_css("#{selector} .select-kit-header .name", text: name)
    end
  end

  it "replaces the sidebar with channels, renders subcategory boxes, keeps full page chat, and works with header dropdown" do
    visit("/latest")

    expect(page).to have_css(".concord-server-header")
    expect(channel_link("forum-#{category.slug}")).to be_present
    expect(channel_link("text-hangout")).to be_present
    expect(channel_link("live-room-#{voice_room.id}")).to be_present
    expect(sidebar).to have_no_css(".sidebar-section[data-section-name='community']")
    expect(sidebar).to have_no_css(".sidebar-section[data-section-name='categories']")

    top = sidebar.find(".sidebar-section[data-section-name='concord-channels']")
    expect(top).to have_css(".sidebar-section-link", count: 4)
    expect(top.all(".sidebar-section-link-content-text").map(&:text)).to eq(
      %w[Campfire hangout Lounge Uncategorized],
    )

    channel_link("text-hangout").click
    expect(page).to have_current_path(%r{/chat/c/hangout/#{chat_channel.id}})
    expect(page).to have_no_css(".chat-drawer.is-expanded")
    expect(channel_link("forum-#{category.slug}")).to be_present
    expect(sidebar).to have_no_css(".sidebar-section[data-section-name='chat-channels']")

    Fabricate(:category, name: "Annex", parent_category: category)
    category.update!(show_subcategory_list: false, subcategory_list_style: "rows")
    long_category = Fabricate(:category, name: "A really quite remarkably long channel name")

    visit("/c/#{category.slug}/#{category.id}")
    expect(find("#main-outlet")).to have_css(".category-boxes .category-box", text: "Annex")
    expect(channel_link("forum-#{long_category.slug}")).to be_present

    widths = page.evaluate_script(<<~JS)
      [...document.querySelectorAll(".concord-channel")].map((link) => link.getBoundingClientRect().width)
    JS
    expect(widths.uniq.size).to eq(1)

    page.execute_script(
      "localStorage.setItem('discourse_chat_preferred_mode', JSON.stringify('DRAWER_CHAT'))",
    )
    visit("/latest")
    channel_link("text-hangout").click
    expect(page).to have_current_path(%r{/chat/c/hangout/#{chat_channel.id}})
    expect(page).to have_no_css(".chat-drawer.is-expanded")
    expect(page).to have_no_css(".c-navbar__open-drawer-button", visible: :visible)

    visit("/latest")
    sidebar.find(".sidebar-section-link", text: "Lounge").click
    expect(page).to have_current_path(%r{/c/#{category.slug}/#{category.id}})
    expect(find("#main-outlet")).to have_css(".category-boxes .category-box", text: "Annex")

    # Chat's drawer shortcut switches to the drawer just before it navigates.
    visit("/c/#{category.slug}/#{category.id}")
    expect(page).to have_css(".concord-channel-header__name", text: "Lounge")
    find("body").send_keys("-")
    expect(page).to have_current_path(%r{/chat/c/})
    expect(page).to have_no_css(".chat-drawer.is-expanded")

    SiteSetting.navigation_menu = "header dropdown"
    visit("/latest")

    expect(page).to have_css(".concord-server-header")
    expect(channel_link("forum-#{category.slug}")).to be_present
  end

  it "creates forum, text, and voice channels, deletes a text channel, and controls chat settings delete visibility" do
    visit("/latest")
    open_create_modal

    form.field("type").select("forum")
    form.field("name").fill_in("secret-plans")
    form.field("isPrivate").toggle
    pick_group(group)
    screenshot("create-modal")
    submit_modal

    expect(page).to have_current_path(%r{/c/secret-plans/\d+})
    created_forum = Category.find_by(name: "secret-plans")
    expect(created_forum.read_restricted).to eq(true)
    expect(created_forum.category_groups.pluck(:group_id)).to contain_exactly(group.id)
    expect(channel_link("forum-secret-plans")).to be_present

    open_create_modal
    form.field("type").select("text")
    pick_new_section("Gaming")
    screenshot("new-section-picked")
    form.field("name").fill_in("lfg")
    submit_modal

    expect(page).to have_current_path(%r{/chat/c/lfg/\d+})
    created = Chat::Channel.find_by(name: "lfg")
    expect(created.chatable.parent_category.slug).to eq("chat-channels")

    # Posting in the channel only needs Reply, so nobody else can start topics
    # in its category, and the container can only be seen.
    expect(created.chatable.category_groups.pluck(:group_id, :permission_type)).to eq(
      [[Group::AUTO_GROUPS[:everyone], CategoryGroup.permission_types[:create_post]]],
    )
    expect(created.chatable.topic.closed).to eq(true)
    expect(created.chatable.parent_category.category_groups.pluck(:permission_type)).to eq(
      [CategoryGroup.permission_types[:readonly]],
    )

    sections = theme.reload.settings[:sidebar_sections].value
    expect(sections).to eq(
      [{ "name" => "Gaming", "channels" => [{ "type" => "text", "id" => created.id }] }],
    )

    gaming = sidebar.find(".sidebar-section[data-section-name='concord-section-gaming']")
    expect(gaming).to have_css(".sidebar-section-link[data-link-name='text-lfg']")
    expect(sidebar).to have_no_css(
      ".sidebar-section-link[data-link-name='forum-chat-channels/#{created.chatable.slug}']",
    )

    # Deleting it takes the category that only existed to back it.
    link = channel_link("text-lfg")
    link.hover
    link.find(".sidebar-section-hover-button").click
    find(".concord-action-menu .btn", text: "Delete").click
    find(".dialog-footer .btn-danger").click
    expect(page).to have_no_css(".sidebar-section-link[data-link-name='text-lfg']")
    # It moves on to the latest page once everything's deleted.
    expect(page).to have_current_path("/latest")
    expect(Category.exists?(created.chatable_id)).to eq(false)

    open_create_modal
    form.field("type").select("voice")
    form.field("name").fill_in("Late night")
    submit_modal

    expect(sidebar).to have_css(".sidebar-section-link", text: "Late night")
    room = Live::Room.find_by(name: "Late night")
    expect(room.public).to eq(true)
    expect(channel_link("live-room-#{room.id}")).to be_present

    container = Category.find_by!(slug: "chat-channels")
    backing = Fabricate(:category, name: "plans", parent_category: container)
    backed_channel = Fabricate(:category_channel, chatable: backing, name: "plans")
    backed_channel.add(admin)

    visit("/chat/c/#{backed_channel.slug}/#{backed_channel.id}/info/settings")
    expect(page).to have_css(".c-channel-settings .close-btn")
    expect(page).to have_css(".c-channel-settings .delete-btn", visible: :hidden)
    expect(page).to have_no_css(".c-channel-settings .delete-btn")

    # A channel on a category of its own keeps chat's delete.
    visit("/chat/c/#{chat_channel.slug}/#{chat_channel.id}/info/settings")
    expect(page).to have_css(".c-channel-settings .delete-btn")
  end

  it "creates a section from the menu, mutes a text channel, and moves it to an existing section" do
    visit("/latest")

    forum_link = channel_link("forum-#{category.slug}")
    forum_link.hover
    forum_link.find(".sidebar-section-hover-button").click
    find(".concord-action-menu [data-item-id='move-to-section']").click
    find(".concord-action-menu .btn", text: "New section…").click

    name_form = PageObjects::Components::FormKit.new(".concord-rename-modal form")
    name_form.field("name").fill_in("Hangouts")
    name_form.submit

    hangouts = sidebar.find(".sidebar-section[data-section-name='concord-section-hangouts']")
    expect(hangouts).to have_css(".sidebar-section-link[data-link-name='forum-#{category.slug}']")
    expect(theme.reload.settings[:sidebar_sections].value).to eq(
      [{ "name" => "Hangouts", "channels" => [{ "type" => "forum", "id" => category.id }] }],
    )

    link = channel_link("text-hangout")
    link.hover
    link.find(".sidebar-section-hover-button").click
    labels = all(".concord-action-menu .btn").map(&:text)
    expect(labels.first(4)).to eq(["Mark as read", "Rename", "Privacy", "Copy link"])
    expect(labels.last).to eq("Delete")
    expect(labels).not_to include("Hangouts")
    screenshot("channel-menu")
    labels_left = page.evaluate_script(<<~JS)
      [...document.querySelectorAll(".concord-action-menu .btn .d-button-label")].map((l) => Math.round(l.getBoundingClientRect().left))
    JS
    expect(labels_left.uniq.size).to eq(1)
    find(".concord-action-menu .btn", text: "Mute").click

    expect(sidebar).to have_css(".sidebar-section-link--muted[data-link-name='text-hangout']")
    expect(chat_channel.membership_for(admin).reload.muted).to eq(true)

    link = channel_link("text-hangout")
    link.hover
    link.find(".sidebar-section-hover-button").click
    find(".concord-action-menu [data-item-id='move-to-section']").click
    # Beside the channel's menu, which stays open.
    expect(page).to have_css(".concord-action-menu", count: 2)
    screenshot("channel-submenu")
    find(".concord-action-menu .btn", text: "Hangouts").click
    expect(page).to have_no_css(".concord-action-menu")

    hangouts = sidebar.find(".sidebar-section[data-section-name='concord-section-hangouts']")
    expect(hangouts).to have_css(".sidebar-section-link[data-link-name='text-hangout']")
  end

  it "scrolls the current channel into view in the sidebar" do
    campsites = 40.times.map { |i| Fabricate(:category, name: "Campsite #{i.to_s.rjust(2, "0")}") }
    resize_window(height: 600) do
      visit(campsites.last.url)
      expect(page).to have_css(".sidebar-wrapper .sidebar-section-link.active")
      expect(row_in_view?(".sidebar-wrapper")).to eq(true)

      # And when arriving from outside the list.
      page.execute_script(<<~JS)
        document.querySelectorAll(".sidebar-wrapper *").forEach((el) => (el.scrollTop = 0));
      JS
      expect(row_in_view?(".sidebar-wrapper")).to eq(false)
      page.execute_script("Discourse.visit(arguments[0])", campsites[30].url)
      expect(page).to have_css(
        ".sidebar-wrapper .sidebar-section-link.active[data-link-name='forum-#{campsites[30].slug}']",
      )
      try_until_success { expect(row_in_view?(".sidebar-wrapper")).to eq(true) }
    end
  end
end
