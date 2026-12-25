# frozen_string_literal: true

require_relative "../support/concord_sidebar"

RSpec.describe "Concord sidebar" do
  include_context "with the Concord sidebar"

  describe "header" do
    let(:header) { find(".concord-channel-header") }

    it "fills the window, opens server menu and search dropdown, and supports keyboard shortcuts" do
      Fabricate(:reviewable)
      visit("/latest")

      widths = page.evaluate_script(<<~JS)
        (() => {
          const rect = (s) => document.querySelector(s).getBoundingClientRect();
          return {
            window: window.innerWidth,
            outlet: rect("#main-outlet-wrapper").width,
            sidebar: rect(".sidebar-wrapper").left,
            server: rect(".concord-channel-header .concord-server-header").right,
            sidebarRight: rect(".sidebar-wrapper").right,
            content: rect("#main-outlet").left,
            channel:
              rect(".concord-channel-header__channel").left +
              parseFloat(getComputedStyle(document.querySelector(".concord-channel-header__channel")).paddingLeft),
          };
        })()
      JS

      expect(widths["outlet"]).to be_within(20).of(widths["window"])
      expect(widths["sidebar"]).to eq(0)
      expect(widths["sidebarRight"]).to be_within(1).of(widths["server"])
      expect(widths["content"]).to be_within(1).of(widths["channel"])

      overflow =
        page.evaluate_script(
          "document.documentElement.scrollWidth - document.documentElement.clientWidth",
        )
      expect(overflow).to eq(0)

      header.find(".concord-channel-header__search").click
      expect(page).to have_css(".concord-search-panel #concord-search-input:focus")
      expect(page.evaluate_script(<<~JS)).to eq(550)
        document.querySelector(".concord-search-panel").getBoundingClientRect().width
      JS
      screenshot("search")

      send_keys(:escape)
      expect(page).to have_no_css(".concord-search-panel")

      expect(header).to have_css(".concord-server-header__review-badge", text: "1")
      expect(page.evaluate_script(<<~JS)).to eq("absolute")
        getComputedStyle(document.querySelector(".concord-server-header__review-badge")).position
      JS
      header.find(".concord-server-header__name").click
      menu = find(".concord-action-menu")
      expect(menu).to have_css("[data-item-id='admin']")
      expect(menu).to have_css("[data-item-id='review'] .concord-action-menu__badge")
      expect(menu).to have_css("[data-item-id='keyboard-shortcuts']")
      screenshot("server-menu")

      menu.find("[data-item-id='about']").click
      expect(page).to have_current_path("/about")

      # Not on the latest page, where / goes to the welcome banner's search.
      visit("/c/#{category.slug}/#{category.id}")
      expect(header).to have_css(".concord-channel-header__name", text: "Lounge")

      find("body").send_keys("/")
      expect(page).to have_css(".concord-search-panel #concord-search-input:focus")
      send_keys(:escape)
      expect(page).to have_no_css(".concord-search-panel")

      find("body").send_keys("p")
      expect(page).to have_css(".concord-user-menu .user-menu")
    end

    it "titles the server menu's pages and labels the admin sidebar back link" do
      SiteSetting.enable_badges = true
      SiteSetting.enable_group_directory = true
      badge = Badge.find(Badge::FirstLike)

      {
        "/about" => "About",
        "/g" => "Groups",
        "/g/#{group.name}" => group.name,
        "/u" => "Users",
        "/badges" => "Badges",
        "/badges/#{badge.id}/#{badge.slug}" => badge.display_name,
        "/review" => "Review",
        "/admin" => "Admin",
      }.each do |path, title|
        visit(path)
        expect(header).to have_css(".concord-channel-header__name", exact_text: title)
        expect(page).to have_no_css(
          ".badges > h1, .show-badge > h1, .group-info-names .group-info-details",
          visible: :visible,
        )
        screenshot("page#{path.tr("/", "-")}")
      end

      expect(sidebar).to have_css(".sidebar-sections__back-to-forum", text: "Back to all channels")
    end

    it "replaces chat's channel bar, searches channel messages, and opens pins" do
      chat_channel.add(admin)
      Fabricate(:chat_message, chat_channel: chat_channel, user: admin, message: "hello there")
      visit("/chat/c/hangout/#{chat_channel.id}")

      expect(page).to have_no_css(".d-header > .wrap", visible: :visible)
      expect(header).to have_css(".concord-channel-header__name", text: "hangout")
      expect(page).to have_css(".c-routes.--channel")
      expect(page).to have_no_css(".c-routes.--channel > .c-navbar-container", visible: :visible)

      gap = page.evaluate_script(<<~JS)
        window.innerHeight - document.querySelector(".chat-channel").getBoundingClientRect().bottom
      JS
      expect(gap).to be_within(2).of(0)
      screenshot("chat")

      header.find(".concord-channel-header__search").click
      text_left, input_text_left = page.evaluate_script(<<~JS)
        (() => {
          const input = document.querySelector(".chat-channel__filter-bar input");
          return [
            document.querySelector(".chat-message-text").getBoundingClientRect().left,
            input.getBoundingClientRect().left + parseFloat(getComputedStyle(input).paddingLeft),
          ];
        })()
      JS
      expect(input_text_left).to be_within(1).of(text_left)
      expect(page).to have_css(".chat-channel__filter-bar input:focus")
      expect(page.evaluate_script(<<~JS)).to eq("solid")
        getComputedStyle(document.querySelector(".chat-channel__filter-bar .filter-input-container")).outlineStyle
      JS
      expect(page).to have_no_css(".concord-search-panel")
      screenshot("chat-search")

      header.find(".concord-channel-header__search").click
      expect(page).to have_no_css(".chat-channel__filter-bar")

      header.find("[data-action-id='pins']").click
      expect(page).to have_current_path(%r{/chat/c/hangout/#{chat_channel.id}/pins})
    end

    it "shows category header, topic header with emoji and composer, and navigates back" do
      category.update!(description: "Sit by the fire")
      topic =
        Fabricate(:post, topic: Fabricate(:topic, category:, title: "Best campfire songs")).topic
      emoji_topic =
        Fabricate(
          :post,
          topic: Fabricate(:topic, category:, title: "Best campfire songs :fire: <b>"),
        ).topic

      visit("/c/#{category.slug}/#{category.id}")
      expect(page).to have_css(".list-controls")
      expect(page).to have_no_css(".list-controls .category-breadcrumb", visible: :visible)
      expect(page).to have_no_css(
        ".list-controls .notifications-tracking-trigger-btn",
        visible: :visible,
      )
      expect(header).to have_css(".concord-channel-header__name", text: "Lounge")
      expect(header).to have_css(".concord-channel-header__description", text: "Sit by the fire")
      expect(page).to have_no_css(".list-controls .edit-category", visible: :visible)
      screenshot("forum")

      header.find("[data-action-id='settings']").click
      expect(page).to have_current_path(%r{/c/#{category.slug}/edit})

      visit(emoji_topic.relative_url)
      name = header.find(".concord-channel-header__name a")
      expect(name).to have_css("img.emoji")
      expect(name).to have_text("Best campfire songs")
      expect(name).to have_text("<b>")
      expect(name).to have_no_css("b")

      visit(topic.relative_url)
      expect(header).to have_css(
        ".concord-channel-header__name a[href='#{topic.relative_url}/1']",
        text: "Best campfire songs",
      )
      expect(header).to have_css(
        ".concord-channel-header__description a[href='#{category.url}']",
        text: "Lounge",
      )
      expect(header).to have_css(
        ".concord-channel-header__back[href='#{category.url}'][title='Back to Lounge']",
      )
      screenshot("topic")
      expect(page).to have_css(
        ".topic-footer-main-buttons + * .notifications-tracking-trigger-btn, #topic-footer-buttons .notifications-tracking-trigger-btn",
      )

      find(".topic-footer-main-buttons .create").click
      expect(page).to have_css("#reply-control.open")
      screenshot("composer")

      header.find(".concord-channel-header__back").click
      expect(page).to have_current_path(%r{/c/#{category.slug}/#{category.id}})
      expect(header).to have_css(".concord-channel-header__name", text: "Lounge")
    end

    it "centres a topic on wide screens and cuts the description short before the title on narrow screens" do
      topic = Fabricate(:topic, category:, title: "Best campfire songs")
      20.times { Fabricate(:post, topic:) }
      long_category = Fabricate(:category, name: "The lounge by the fire where everyone sings")
      long_topic =
        Fabricate(
          :post,
          topic:
            Fabricate(
              :topic,
              category: long_category,
              title: "What are the very best campfire songs to know",
            ),
        ).topic

      resize_window(width: 1920) do
        visit(topic.relative_url)
        expect(page).to have_css(".timeline-container")

        outlet, posts = page.evaluate_script(<<~JS)
          ["#main-outlet", ".container.posts"].map((s) => {
            const r = document.querySelector(s).getBoundingClientRect();
            return { left: r.left, right: r.right };
          })
        JS
        expect(posts["left"] - outlet["left"]).to be > 100
        expect(posts["left"] - outlet["left"]).to be_within(1).of(outlet["right"] - posts["right"])
        screenshot("topic-centred")

        find(".topic-footer-main-buttons .create").click
        expect(page).to have_css("#reply-control.open")
        if page.has_no_css?("#reply-control.hide-preview", wait: 0)
          find("#reply-control .toggle-preview").click
        end
        expect(page).to have_css("#reply-control.hide-preview")
        composer_left =
          page.evaluate_script(
            "document.querySelector('#reply-control').getBoundingClientRect().left",
          )
        expect(composer_left).to be_within(1).of(posts["left"])
        screenshot("topic-centred-composer")
      end

      resize_window(width: 1000) do
        visit(long_topic.relative_url)
        expect(header).to have_css(".concord-channel-header__name")

        title_cut, description_cut = page.evaluate_script(<<~JS)
          [".concord-channel-header__name", ".concord-channel-header__description"].map((s) => {
            const el = document.querySelector(s);
            return el.scrollWidth > el.clientWidth;
          })
        JS
        expect(title_cut).to eq(false)
        expect(description_cut).to eq(true)
      end
    end
  end

  describe "server name logo" do
    fab!(:logo) { Fabricate(:image_upload, width: 400, height: 120) }

    let(:server_header) { find(".concord-channel-header .concord-server-header") }

    before { SiteSetting.logo = logo }

    it "shows the logo at the name's height, falls back without a logo, and hides when turned off" do
      height = <<~JS
        document.querySelector(".concord-channel-header .concord-server-header__logo img").getBoundingClientRect().height
      JS

      visit("/latest")
      expect(server_header).to have_css(
        ".concord-server-header__logo img[alt='#{SiteSetting.title}']",
      )
      expect(server_header).to have_no_css(".concord-server-header__title")
      expect(server_header).to have_css(".concord-server-header__create")
      with_buttons = page.evaluate_script(height)
      screenshot("server-logo")

      visit("/admin")
      expect(server_header).to have_no_css(".concord-server-header__create")
      expect(page.evaluate_script(height)).to be_within(1).of(with_buttons)
      expect(with_buttons).to be < 30

      SiteSetting.logo = nil
      visit("/latest")
      expect(server_header).to have_css(".concord-server-header__title", text: SiteSetting.title)
      expect(server_header).to have_no_css(".concord-server-header__logo")

      SiteSetting.logo = logo
      theme.update_setting(:show_logo, false)
      theme.save!
      visit("/latest")
      expect(server_header).to have_css(".concord-server-header__title", text: SiteSetting.title)
      expect(server_header).to have_no_css(".concord-server-header__logo")
    end
  end

  describe "home link" do
    let(:server_name) { find(".concord-channel-header .concord-server-header__name") }

    it "leads the server menu, goes home, and can be turned off" do
      visit("/c/#{category.slug}/#{category.id}")

      server_name.click
      expect(page).to have_css(
        ".concord-action-menu [data-item-id]:first-child[data-item-id='home']",
      )
      find(".concord-action-menu [data-item-id='home']").click
      expect(page).to have_current_path("/")

      theme.update_setting(:home_link, false)
      theme.save!
      visit("/c/#{category.slug}/#{category.id}")

      server_name.click
      expect(find(".concord-action-menu")).to have_css("[data-item-id='about']")
      expect(page).to have_no_css(".concord-action-menu [data-item-id='home']")
    end
  end

  describe "admin" do
    let(:header) { find(".concord-channel-header") }

    it "trades the channel buttons for a way out" do
      visit("/c/#{category.slug}/#{category.id}")
      expect(header).to have_css(".concord-server-header__dms")
      expect(header).to have_css(".concord-server-header__create")
      expect(header).to have_css("[data-action-id='member-list']")
      expect(header).to have_css(".concord-channel-header__search")
      expect(header).to have_no_css(".concord-channel-header__exit-admin")

      # Through the app, so there's a page to go back to.
      header.find(".concord-server-header__name").click
      find(".concord-action-menu [data-item-id='admin']").click
      expect(header).to have_css(".concord-channel-header__name", exact_text: "Admin")
      expect(header).to have_no_css(".concord-server-header__dms")
      expect(header).to have_no_css(".concord-server-header__create")
      expect(header).to have_no_css("[data-action-id='member-list']")
      expect(header).to have_no_css(".concord-channel-header__search")
      expect(page).to have_no_css(".concord-member-list")
      screenshot("admin-header")

      header.find(".concord-channel-header__exit-admin").click
      expect(page).to have_current_path("/c/#{category.slug}/#{category.id}")
      expect(header).to have_css(".concord-channel-header__search")
    end

    it "exits home when admin was the first page" do
      visit("/admin/users")

      header.find(".concord-channel-header__exit-admin").click
      expect(page).to have_no_current_path(%r{/admin})
      expect(header).to have_no_css(".concord-channel-header__exit-admin")
    end
  end

  describe "language switcher" do
    let(:actions) { find(".concord-channel-header__actions") }

    before do
      SiteSetting.default_locale = "en"
      SiteSetting.content_localization_supported_locales = "es|ja"
      SiteSetting.content_localization_enabled = true
    end

    it "shows core's switcher left of the header buttons when enabled and hides it otherwise" do
      SiteSetting.content_localization_language_switcher = "all"
      visit("/latest")

      switcher = actions.find(".concord-channel-header__language")
      expect(switcher).to have_css(".language-switcher__locale", text: "EN")
      expect(page.evaluate_script(<<~JS)).to eq(true)
        (() => {
          const switcher = document.querySelector(".concord-channel-header__language");
          const search = document.querySelector(".concord-channel-header__search");
          return switcher.getBoundingClientRect().right <= search.getBoundingClientRect().left;
        })()
      JS
      screenshot("language-switcher")

      expect(PageObjects::Components::LanguageSwitcher.new.open).to have_language("ja")

      SiteSetting.content_localization_language_switcher = "anonymous"
      visit("/latest")

      expect(actions).to have_css(".concord-channel-header__search")
      expect(actions).to have_no_css(".concord-channel-header__language")
    end
  end
end
